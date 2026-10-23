import 'dart:collection';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql1/mysql1.dart';
import 'package:dentist_app_windows/services/data_sync/mysql_structure_diagnostics.dart';
import 'package:dentist_app_windows/services/data_sync/structure_report.dart';
import 'package:dentist_app_windows/services/data_sync/sync_structure_inspector.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';

class _DeniedConnection implements MySqlConnection {
  @override
  Future<Results> query(String sql, [List<Object?>? values]) async {
    throw StateError('private-connection-detail');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MetadataRow implements ResultRow {
  _MetadataRow(this.fields);
  @override
  final Map<String, dynamic> fields;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MetadataResults extends IterableBase<ResultRow> implements Results {
  _MetadataResults(this.rows);
  final List<Map<String, Object?>> rows;
  @override
  Iterator<ResultRow> get iterator =>
      rows.map((row) => _MetadataRow(Map<String, dynamic>.from(row))).iterator;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MetadataConnection implements MySqlConnection {
  _MetadataConnection(this.columns, this.indexes, this.foreign);
  final List<Map<String, Object?>> columns, indexes, foreign;
  @override
  Future<Results> query(String sql, [List<Object?>? values]) async {
    if (sql.contains('information_schema.COLUMNS')) {
      return _MetadataResults(columns);
    }
    if (sql.contains('information_schema.STATISTICS')) {
      return _MetadataResults(indexes);
    }
    if (sql.contains('information_schema.KEY_COLUMN_USAGE')) {
      return _MetadataResults(foreign);
    }
    throw StateError('诊断发出了非预期查询');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final registry = SyncTableRegistry.instance;
  late List<Map<String, Object?>> columns;
  late List<Map<String, Object?>> indexes;
  late List<Map<String, Object?>> foreign;
  setUp(() {
    columns = [
      for (final table in registry.tables)
        for (final column in table.columns)
          {
            'TABLE_NAME': table.name,
            'COLUMN_NAME': column.name,
            'COLUMN_TYPE': column.mysqlType,
            'IS_NULLABLE': column.nullable ? 'YES' : 'NO',
            'COLUMN_DEFAULT': column.defaultSql,
            'EXTRA': '',
          },
    ];
    indexes = [
      for (final table in registry.tables) ...[
        {
          'TABLE_NAME': table.name,
          'INDEX_NAME': 'PRIMARY',
          'NON_UNIQUE': 0,
          'SEQ_IN_INDEX': 1,
          'COLUMN_NAME': 'id',
          'SUB_PART': null
        },
        for (final index in table.indexes)
          for (var i = 0; i < index.columns.length; i++)
            {
              'TABLE_NAME': table.name,
              'INDEX_NAME': index.name,
              'NON_UNIQUE': index.unique ? 0 : 1,
              'SEQ_IN_INDEX': i + 1,
              'COLUMN_NAME': index.columns[i],
              'SUB_PART': null,
            },
      ],
    ];
    foreign = [
      for (final table in registry.tables)
        for (var j = 0; j < table.foreignKeys.length; j++)
          for (var i = 0; i < table.foreignKeys[j].columns.length; i++)
            {
              'TABLE_NAME': table.name,
              'CONSTRAINT_NAME': 'fk_$j',
              'ORDINAL_POSITION': i + 1,
              'COLUMN_NAME': table.foreignKeys[j].columns[i],
              'REFERENCED_TABLE_NAME': table.foreignKeys[j].refTable,
              'REFERENCED_COLUMN_NAME': table.foreignKeys[j].refColumns[i],
            },
    ];
  });
  StructureReport report() => diagnoseMysqlMetadata(
      registry: registry,
      columns: columns,
      indexes: indexes,
      foreignKeys: foreign,
      protocol: false);
  Map<String, Object?> column(String table, String field) =>
      columns.singleWhere(
          (row) => row['TABLE_NAME'] == table && row['COLUMN_NAME'] == field);

  test('与实际 manifest 一致的元数据不产生误报', () {
    expect(report().issues, isEmpty);
  });
  test('整数显示宽度不删除整数类型名，真正类型变化仍报告', () {
    column('patients', 'id')['COLUMN_TYPE'] = 'int';
    expect(report().issues, isEmpty);
    column('patients', 'id')['COLUMN_TYPE'] = 'longblob';
    expect(report().issues.single.severity, StructureSeverity.unavailable);
  });
  test('真实驱动的 Blob 元数据严格解码，非法字节显示检查未完成', () async {
    final first = columns.first;
    first['COLUMN_TYPE'] = Blob.fromString(first['COLUMN_TYPE'] as String);
    final connection = _MetadataConnection(columns, indexes, foreign);
    final inspector = SyncStructureInspector(registry);
    final valid = await inspector.diagnoseMysql(connection, protocol: false);
    expect(valid.completed, isTrue);
    expect(valid.issues, isEmpty);
    first['COLUMN_TYPE'] = Blob.fromBytes([0xff]);
    expect(
        (await inspector.diagnoseMysql(connection, protocol: false)).completed,
        isFalse);
  });
  test('用户历史 LONGTEXT 文本、日期约束及缺唯一索引分级准确', () {
    column('users', 'username')['COLUMN_TYPE'] = 'longtext';
    column('users', 'created_at')['COLUMN_TYPE'] = 'longtext';
    indexes.removeWhere((row) =>
        row['TABLE_NAME'] == 'users' && row['INDEX_NAME'] != 'PRIMARY');
    final result = report();
    expect(
        result.issues.singleWhere((item) => item.field == 'username').severity,
        StructureSeverity.difference);
    expect(
        result.issues
            .singleWhere((item) => item.field == 'created_at')
            .severity,
        StructureSeverity.risk);
    expect(
        result.issues.where((item) =>
            item.table == 'users' &&
            item.kind == StructureIssueKind.indexDefinition),
        hasLength(2));
    expect(result.hasUnavailable, isFalse);
  });
  test('完整唯一索引名称可以不同，前缀唯一索引不等价', () {
    for (final row in indexes.where((row) =>
        row['TABLE_NAME'] == 'users' && row['INDEX_NAME'] == 'idx_username')) {
      row['INDEX_NAME'] = 'renamed_username';
    }
    expect(report().issues, isEmpty);
    for (final row
        in indexes.where((row) => row['INDEX_NAME'] == 'renamed_username')) {
      row['SUB_PART'] = 10;
    }
    expect(report().issues.single.kind, StructureIssueKind.indexDefinition);
    expect(report().issues.single.severity, StructureSeverity.risk);
  });
  test('复合索引字段顺序不能互换', () {
    final group = indexes
        .where((row) =>
            row['TABLE_NAME'] == 'ai_provider_settings' &&
            row['INDEX_NAME'] != 'PRIMARY')
        .toList();
    final name = group.first['INDEX_NAME'];
    final rows = group.where((row) => row['INDEX_NAME'] == name).toList();
    expect(rows.length, greaterThan(1));
    final first = rows.first['COLUMN_NAME'];
    rows.first['COLUMN_NAME'] = rows.last['COLUMN_NAME'];
    rows.last['COLUMN_NAME'] = first;
    expect(
        report().issues.any((item) =>
            item.table == 'ai_provider_settings' &&
            item.kind == StructureIssueKind.indexDefinition),
        isTrue);
  });
  test('缺列、二进制类型不兼容和额外必填列标为不可用', () {
    columns.removeWhere((row) =>
        row['TABLE_NAME'] == 'patients' && row['COLUMN_NAME'] == 'phone');
    column('patients', 'name')['COLUMN_TYPE'] = 'longblob';
    columns.add({
      'TABLE_NAME': 'patients',
      'COLUMN_NAME': 'extra_required',
      'COLUMN_TYPE': 'text',
      'IS_NULLABLE': 'NO',
      'COLUMN_DEFAULT': null,
      'EXTRA': ''
    });
    final result = report();
    expect(
        result.issues.where((item) => item.table == 'patients'), hasLength(3));
    expect(
        result.issues
            .every((item) => item.severity == StructureSeverity.unavailable),
        isTrue);
    expect(result.missingTables, 0);
  });
  test('默认值差异不冒充缺字段，缺表按表计数', () {
    column('financial_items', 'quantity')['COLUMN_DEFAULT'] = '1';
    columns.removeWhere((row) => row['TABLE_NAME'] == 'materials');
    final result = report();
    expect(result.missingTables, 1);
    expect(
        result.issues.singleWhere((item) => item.field == 'quantity').severity,
        StructureSeverity.difference);
  });
  test('元数据读取失败返回未完成，且不泄露连接错误原文', () async {
    final result = await SyncStructureInspector(registry)
        .diagnoseMysql(_DeniedConnection());
    expect(result.completed, isFalse);
    expect(result.summary, contains('检查未完成'));
    expect(result.matchingTables, 0);
    expect(result.issues.map((item) => item.description).join(),
        isNot(contains('private-connection-detail')));
  });
}
