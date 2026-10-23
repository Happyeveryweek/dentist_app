import 'structure_report.dart';
import 'sync_table_registry.dart';

const _protocolColumns = <String, Map<String, String>>{
  'app_sync_meta': {
    'singleton_id': 'tinyint',
    'database_uuid': 'char(32)',
    'protocol_version': 'int',
    'schema_version': 'int',
    'current_revision': 'bigint',
    'activated_at': 'datetime',
  },
  'app_sync_row_state': {
    'table_name': 'varchar(64)',
    'record_id': 'bigint',
    'revision': 'bigint',
    'is_deleted': 'tinyint',
  },
  'app_sync_receipts': {
    'operation_id': 'char(32)',
    'device_id': 'char(32)',
    'actor_user_id': 'int',
    'protocol_version': 'int',
    'payload_hash': 'char(64)',
    'outcome': 'varchar(16)',
    'decision_revision': 'bigint',
    'result_json': 'longtext',
    'decided_at': 'datetime',
  },
  'app_schema_migrations': {
    'migration_id': 'varchar(64)',
    'script_sha256': 'char(64)',
    'applied_at': 'datetime',
    'report_json': 'longtext',
  },
};
const _protocolKeys = {
  'app_sync_meta': ['singleton_id'],
  'app_sync_row_state': ['table_name', 'record_id'],
  'app_sync_receipts': ['operation_id'],
  'app_schema_migrations': ['migration_id'],
};

StructureReport diagnoseMysqlMetadata({
  required SyncTableRegistry registry,
  required List<Map<String, Object?>> columns,
  required List<Map<String, Object?>> indexes,
  required List<Map<String, Object?>> foreignKeys,
  bool protocol = true,
}) {
  final tables = {
    ...registry.byName.keys,
    if (protocol) ..._protocolColumns.keys
  };
  final issues = <StructureIssue>[];
  for (final table in tables) {
    final definition = registry.byName[table];
    final protocolShape = _protocolColumns[table];
    final isProtocol = protocolShape != null;
    final actual = columns.where((row) => row['TABLE_NAME'] == table).toList();
    if (actual.isEmpty) {
      issues.add(StructureIssue(
        severity: StructureSeverity.unavailable,
        kind: StructureIssueKind.missingTable,
        table: table,
        expected: isProtocol ? '主库协议表存在' : '业务表存在',
        actual: '缺少整张表',
        impact: '依赖该表的业务或同步不可用',
        suggestion: '核实连接目标，单独审核补表或协议迁移，不在检测时执行 DDL',
      ));
      continue;
    }
    final expectedTypes = protocolShape ??
        {
          for (final column in registry.require(table).columns)
            column.name: column.mysqlType
        };
    final groups = <String, List<Map<String, Object?>>>{};
    for (final row in indexes.where((row) => row['TABLE_NAME'] == table)) {
      groups.putIfAbsent(row['INDEX_NAME'] as String, () => []).add(row);
    }
    for (final rows in groups.values) {
      rows.sort((a, b) =>
          (a['SEQ_IN_INDEX'] as int).compareTo(b['SEQ_IN_INDEX'] as int));
    }
    final wantedPk = _protocolKeys[table] ??
        registry
            .require(table)
            .columns
            .where((column) => column.primaryKey)
            .map((column) => column.name)
            .toList();
    final actualPk = groups['PRIMARY'] ?? [];
    if (actualPk.map((row) => row['COLUMN_NAME']).join(',') !=
            wantedPk.join(',') ||
        actualPk.any((row) => row['SUB_PART'] != null)) {
      issues.add(StructureIssue(
        severity: StructureSeverity.unavailable,
        kind: StructureIssueKind.indexDefinition,
        table: table,
        expected: '完整主键（${wantedPk.join(',')}）',
        actual:
            '主键（${actualPk.map((row) => row['COLUMN_NAME']).join(',')}）与要求不同',
        impact: '记录身份或协议索引不能按要求定位',
        suggestion: '保留数据并单独审核主键迁移，不自动修改',
      ));
    }
    for (final entry in expectedTypes.entries) {
      final found = actual.where((row) => row['COLUMN_NAME'] == entry.key);
      if (found.isEmpty) {
        issues.add(StructureIssue(
          severity: StructureSeverity.unavailable,
          kind: StructureIssueKind.missingColumn,
          table: table,
          field: entry.key,
          expected: '字段存在，类型 ${entry.value}',
          actual: '表存在，但缺少该字段',
          impact: '依赖该字段的业务或同步读写不可用',
          suggestion: '单独审核补列，不伪造字段或跳过该表数据',
        ));
        continue;
      }
      final row = found.single;
      final column =
          isProtocol ? null : registry.require(table).require(entry.key);
      final expectedType = _type(entry.value);
      final actualType = _type(row['COLUMN_TYPE'] as String);
      final expectedNullable = column?.nullable ?? false;
      final actualNullable = row['IS_NULLABLE'] == 'YES';
      final expectedDefault = isProtocol ? null : column?.defaultSql;
      final typeDiff = expectedType != actualType;
      final nullDiff = expectedNullable != actualNullable;
      final defaultDiff = normalizedStructureDefault(expectedDefault) !=
          normalizedStructureDefault(row['COLUMN_DEFAULT'],
              sqlExpression: false);
      if (!typeDiff && !nullDiff && !defaultDiff) continue;
      var severity = StructureSeverity.difference;
      if (typeDiff) {
        severity = _typeSeverity(expectedType, actualType, column?.logicalType);
      }
      if (nullDiff && severity == StructureSeverity.difference) {
        severity = StructureSeverity.risk;
      }
      if (isProtocol) severity = StructureSeverity.unavailable;
      issues.add(StructureIssue(
        severity: severity,
        kind: StructureIssueKind.column,
        table: table,
        field: entry.key,
        expected: '$expectedType，${expectedNullable ? '可空' : '必填'}'
            '${defaultDiff ? '，默认：${displayedStructureDefault(expectedDefault)}' : ''}',
        actual: '$actualType，${actualNullable ? '可空' : '必填'}'
            '${defaultDiff ? '，默认：${displayedStructureDefault(row['COLUMN_DEFAULT'])}' : ''}',
        impact: severity == StructureSeverity.unavailable
            ? '类型或协议约束不兼容，依赖该字段的操作可能失败'
            : severity == StructureSeverity.risk
                ? '主库约束或可接受值范围不同；需预检历史值和实际写入格式'
                : '字段声明或默认行为不同，显式赋值路径需保持原有格式',
        suggestion: '先核对数据与写入入口，再审核迁移；本项不作为保存连接配置的前置检查',
      ));
    }
    for (final row in actual) {
      final name = row['COLUMN_NAME'] as String;
      if (expectedTypes.containsKey(name)) continue;
      final generated = (row['EXTRA'] as String? ?? '').toUpperCase();
      final required = row['IS_NULLABLE'] == 'NO' &&
          row['COLUMN_DEFAULT'] == null &&
          !generated.contains('AUTO_INCREMENT') &&
          !generated.contains('GENERATED');
      issues.add(StructureIssue(
        severity: isProtocol || required
            ? StructureSeverity.unavailable
            : StructureSeverity.difference,
        kind: StructureIssueKind.extraColumn,
        table: table,
        field: name,
        expected: '当前目标定义未登记此字段',
        actual:
            '${row['COLUMN_TYPE']}，${row['IS_NULLABLE'] == 'YES' ? '可空' : '必填'}',
        impact: required
            ? '额外必填列无默认值，常规新增可能失败'
            : isProtocol
                ? '主库协议包含非预期字段'
                : '原字段保留，不自动加入复制字段',
        suggestion: '核实用途并保留原内容，不自动删列',
      ));
    }
    if (definition != null) {
      for (final index in definition.indexes) {
        _index(issues, groups, table, index.columns, index.unique,
            strict: false);
      }
      for (final fk in definition.foreignKeys) {
        final constraints = <String, List<Map<String, Object?>>>{};
        for (final row
            in foreignKeys.where((row) => row['TABLE_NAME'] == table)) {
          constraints
              .putIfAbsent(row['CONSTRAINT_NAME'] as String, () => [])
              .add(row);
        }
        final found = constraints.values.any((rows) {
          rows.sort((a, b) => (a['ORDINAL_POSITION'] as int)
              .compareTo(b['ORDINAL_POSITION'] as int));
          return rows.length == fk.columns.length &&
              List.generate(rows.length, (i) => i).every((i) =>
                  rows[i]['COLUMN_NAME'] == fk.columns[i] &&
                  rows[i]['REFERENCED_TABLE_NAME'] == fk.refTable &&
                  rows[i]['REFERENCED_COLUMN_NAME'] == fk.refColumns[i]);
        });
        if (!found) {
          issues.add(StructureIssue(
            severity: StructureSeverity.risk,
            kind: StructureIssueKind.foreignKey,
            table: table,
            expected:
                '外键 ${fk.columns.join(',')} → ${fk.refTable}（${fk.refColumns.join(',')}）',
            actual: '缺少同一约束下的完整关联',
            impact: '主库不能保证协议要求的关联；不代表已存在孤儿行',
            suggestion: '单独预检关联数据，再审核外键迁移',
          ));
        }
      }
    }
    if (isProtocol && table == 'app_sync_row_state') {
      _index(issues, groups, table, ['revision'], false, strict: true);
    }
    if (isProtocol && table == 'app_sync_receipts') {
      _index(issues, groups, table, ['device_id', 'decision_revision'], false,
          strict: true);
    }
  }
  return StructureReport(
      target: StructureTarget.mysqlPrimary, tables: tables, issues: issues);
}

void _index(
    List<StructureIssue> issues,
    Map<String, List<Map<String, Object?>>> groups,
    String table,
    List<String> columns,
    bool unique,
    {required bool strict}) {
  final found = groups.values.any((rows) =>
      rows.every((row) => row['SUB_PART'] == null) &&
      rows.map((row) => row['COLUMN_NAME']).join(',') == columns.join(',') &&
      (rows.first['NON_UNIQUE'] == 0) == unique);
  if (found) return;
  issues.add(StructureIssue(
    severity: strict
        ? StructureSeverity.unavailable
        : unique
            ? StructureSeverity.risk
            : StructureSeverity.difference,
    kind: StructureIssueKind.indexDefinition,
    table: table,
    expected: '${unique ? '完整唯一' : '普通'}索引（${columns.join(',')}）',
    actual: '无相同列顺序／唯一性的完整索引，前缀索引不等价',
    impact: unique ? '主库无法保证唯一性，重复数据可能影响副本初始化' : '缺少预期检索能力，可能影响同步或查询性能',
    suggestion: '预检数据后单独审核补索引，检测时不修改结构',
  ));
}

String _type(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'(?<=int)\(\d+\)'), '');

bool _text(String type) =>
    RegExp(r'^(?:varchar|char|text|tinytext|mediumtext|longtext)(?:\(|$)')
        .hasMatch(type);
bool _binary(String type) =>
    RegExp(r'^(?:blob|tinyblob|mediumblob|longblob|binary|varbinary)(?:\(|$)')
        .hasMatch(type);
bool _integer(String type) =>
    RegExp(r'^(?:tinyint|smallint|mediumint|int|bigint)(?: |$)').hasMatch(type);

StructureSeverity _typeSeverity(
    String expected, String actual, String? logical) {
  if (_text(expected) && _text(actual)) {
    int? capacity(String type) {
      final size = RegExp(r'^(?:var)?char\((\d+)\)$').firstMatch(type);
      if (size != null) {
        return int.parse(
            type.substring(type.indexOf('(') + 1, type.length - 1));
      }
      return const {
        'tinytext': 255,
        'text': 65535,
        'mediumtext': 16777215,
        'longtext': 4294967295
      }[type];
    }

    final a = capacity(actual), e = capacity(expected);
    if (a != null && e != null && a < e) return StructureSeverity.risk;
    // A text column cannot enforce a logical date/JSON contract.
    if (const {'date', 'time', 'datetime', 'json'}.contains(logical)) {
      return StructureSeverity.risk;
    }
    return StructureSeverity.difference;
  }
  if (expected == 'json' && _text(actual)) return StructureSeverity.risk;
  if (const {'date', 'time', 'datetime'}.contains(expected) && _text(actual)) {
    return StructureSeverity.risk;
  }
  if (_text(expected) && const {'date', 'time', 'datetime'}.contains(actual)) {
    return StructureSeverity.risk;
  }
  if (_integer(expected) && _integer(actual)) return StructureSeverity.risk;
  if (_binary(expected) && _binary(actual)) return StructureSeverity.risk;
  if (RegExp(r'^(decimal|float|double)').hasMatch(expected) &&
      RegExp(r'^(decimal|float|double)').hasMatch(actual)) {
    return StructureSeverity.risk;
  }
  return StructureSeverity.unavailable;
}
