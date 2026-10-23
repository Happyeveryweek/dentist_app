import 'package:sqflite/sqflite.dart';
import 'replica_database_factory.dart';
import 'structure_report.dart';
import 'sync_table_registry.dart';

Future<StructureReport> diagnoseSqliteStructure({
  required Database db,
  required SyncTableRegistry registry,
  required bool replica,
  required Map<String, String> standaloneDefinitions,
}) async {
  final target =
      replica ? StructureTarget.mysqlReplica : StructureTarget.sqliteStandalone;
  final tables =
      replica
          ? {...registry.byName.keys, ...ReplicaDatabaseFactory.localTables}
          : standaloneDefinitions.keys.toSet();
  final issues = <StructureIssue>[];
  Database? expected;
  try {
    expected = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    if (replica) {
      await ReplicaDatabaseFactory(registry).createSchema(expected);
    } else {
      for (final ddl in standaloneDefinitions.values) {
        await expected.execute(ddl);
      }
      // New standalone tables use the manifest; historical tables retain their own indexes.
      for (final table in registry.tables) {
        if (standaloneDefinitions[table.name] !=
            registry.createTableSql(
              table,
              includeDefaults: true,
              replica: false,
            )) {
          continue;
        }
        for (final index in table.indexes) {
          await expected.execute(
            'CREATE ${index.unique ? 'UNIQUE ' : ''}INDEX '
            '${index.name} ON ${table.name} (${index.columns.join(',')})',
          );
        }
      }
    }
    for (final table in tables) {
      final wanted = await expected.rawQuery('PRAGMA table_info("$table")');
      final actual = await db.rawQuery('PRAGMA table_info("$table")');
      final protocol = ReplicaDatabaseFactory.localTables.contains(table);
      if (actual.isEmpty) {
        issues.add(
          StructureIssue(
            severity: StructureSeverity.unavailable,
            kind: StructureIssueKind.missingTable,
            table: table,
            expected: protocol ? '本地同步协议表存在' : '业务表存在',
            actual: '缺少整张表',
            impact: protocol ? '同步队列或设备状态无法完整读取' : '依赖该表的业务不可用',
            suggestion: replica ? '保留原副本和待上传任务，检查后使用受保护的重建入口' : '保留原库，单独审核补表方案',
          ),
        );
        continue;
      }
      for (final column in wanted) {
        final name = column['name'] as String;
        final found = actual.where((item) => item['name'] == name);
        if (found.isEmpty) {
          issues.add(
            StructureIssue(
              severity: StructureSeverity.unavailable,
              kind: StructureIssueKind.missingColumn,
              table: table,
              field: name,
              expected: '字段存在，类型 ${column['type']}',
              actual: '表存在，但缺少该字段',
              impact: '依赖该字段的查询或写入会失败',
              suggestion: '保留原数据，单独审核字段补齐或副本重建方案',
            ),
          );
          continue;
        }
        final row = found.single;
        final expectedType = (column['type'] as String).toUpperCase();
        final actualType = (row['type'] as String).toUpperCase();
        final pkDiff = row['pk'] != column['pk'];
        final typeDiff = expectedType != actualType;
        final nullDiff =
            column['pk'] == 0 && row['notnull'] != column['notnull'];
        final defaultDiff =
            normalizedStructureDefault(row['dflt_value']) !=
            normalizedStructureDefault(column['dflt_value']);
        if (!pkDiff && !typeDiff && !nullDiff && !defaultDiff) continue;
        final logical = registry.byName[table]?[name]?.logicalType;
        final dateText =
            const {'datetime', 'date', 'time'}.contains(logical) &&
            const {'TEXT', 'DATETIME', 'DATE', 'TIME'}.contains(expectedType) &&
            const {'TEXT', 'DATETIME', 'DATE', 'TIME'}.contains(actualType);
        final compatibleType =
            _affinity(expectedType) == _affinity(actualType) || dateText;
        final severity =
            pkDiff ||
                    (typeDiff && (!compatibleType || replica)) ||
                    (protocol && (nullDiff || defaultDiff)) ||
                    (replica && nullDiff)
                ? StructureSeverity.unavailable
                : nullDiff
                ? StructureSeverity.risk
                : StructureSeverity.difference;
        issues.add(
          StructureIssue(
            severity: severity,
            kind: StructureIssueKind.column,
            table: table,
            field: name,
            expected: _shape(column, includeDefault: defaultDiff),
            actual: _shape(row, includeDefault: defaultDiff),
            impact:
                severity == StructureSeverity.unavailable
                    ? '字段或协议约束不符合要求，相关读写可能失败'
                    : nullDiff
                    ? '允许保存的空值范围不同，需检查历史值与写入规则'
                    : '声明或默认值不同；当前类型转换可兼容，省略字段时仍需核对默认行为',
            suggestion:
                severity == StructureSeverity.difference
                    ? '保留数据，按目标库标准核对，不因本项阻止保存连接配置'
                    : '先只读核对数据和调用路径，再单独审核迁移；不自动改表',
          ),
        );
      }
      for (final column in actual) {
        if (wanted.any((item) => item['name'] == column['name'])) continue;
        final required =
            column['notnull'] == 1 &&
            normalizedStructureDefault(column['dflt_value']) == null &&
            column['pk'] == 0;
        issues.add(
          StructureIssue(
            severity:
                protocol || required
                    ? StructureSeverity.unavailable
                    : StructureSeverity.difference,
            kind: StructureIssueKind.extraColumn,
            table: table,
            field: column['name'] as String,
            expected: '当前目标定义未登记此字段',
            actual: _shape(column),
            impact:
                required
                    ? '额外字段必填且无可用默认值，常规新增可能失败'
                    : protocol
                    ? '本地协议结构不是当前受支持的定义'
                    : '已有字段保留，不自动加入同步协议',
            suggestion: '核实字段用途，保留字段和内容；不自动删除',
          ),
        );
      }
      await _indexes(db, expected, table, issues, strict: replica);
      await _foreignKeys(db, expected, table, issues, strict: protocol);
    }
    return StructureReport(target: target, tables: tables, issues: issues);
  } catch (_) {
    issues.add(
      const StructureIssue(
        severity: StructureSeverity.unknown,
        kind: StructureIssueKind.incomplete,
        table: '检测过程',
        expected: '完整读取目标库元数据',
        actual: '读取失败，检查未完成',
        impact: '无法判断未检查部分是否正常',
        suggestion: '检查文件、访问权限和连接后重新检测；原库未改',
      ),
    );
    return StructureReport(
      target: target,
      tables: tables,
      issues: issues,
      completed: false,
    );
  } finally {
    await expected?.close();
  }
}

String _shape(Map<String, Object?> column, {bool includeDefault = true}) =>
    '${column['type']}，${column['pk'] != 0
        ? '主键顺序 ${column['pk']}'
        : column['notnull'] == 1
        ? '必填'
        : '可空'}'
    '${includeDefault ? '，默认：${displayedStructureDefault(column['dflt_value'])}' : ''}';

String _affinity(String type) {
  if (type.contains('INT')) return 'INTEGER';
  if (['CHAR', 'CLOB', 'TEXT'].any(type.contains)) return 'TEXT';
  if (type.isEmpty || type.contains('BLOB')) return 'BLOB';
  if (['REAL', 'FLOA', 'DOUB'].any(type.contains)) return 'REAL';
  return 'NUMERIC';
}

Future<void> _indexes(
  Database db,
  Database expected,
  String table,
  List<StructureIssue> issues, {
  required bool strict,
}) async {
  final wanted = await expected.rawQuery('PRAGMA index_list("$table")');
  final actual = await db.rawQuery('PRAGMA index_list("$table")');
  for (final index in wanted) {
    final name = (index['name'] as String).replaceAll('"', '""');
    final columns = await expected.rawQuery('PRAGMA index_info("$name")');
    final sequence = columns.map((item) => item['name']).join(',');
    var found = false;
    for (final candidate in actual) {
      if (candidate['unique'] != index['unique'] || candidate['partial'] != 0) {
        continue;
      }
      final candidateName = (candidate['name'] as String).replaceAll('"', '""');
      final parts = await db.rawQuery('PRAGMA index_info("$candidateName")');
      if (parts.map((item) => item['name']).join(',') == sequence) {
        found = true;
        break;
      }
    }
    if (!found) {
      final unique = index['unique'] == 1;
      issues.add(
        StructureIssue(
          severity:
              strict
                  ? StructureSeverity.unavailable
                  : unique
                  ? StructureSeverity.risk
                  : StructureSeverity.difference,
          kind: StructureIssueKind.indexDefinition,
          table: table,
          expected: '${unique ? '完整唯一' : '普通'}索引（$sequence）',
          actual: '没有列顺序和唯一性相同的完整索引（局部索引不等价）',
          impact: unique ? '数据库不能保证对应字段组合唯一' : '查询或同步检索性能可能受影响',
          suggestion: '核对重复数据及现有索引后审核补齐；不在检测时建索引',
        ),
      );
    }
  }
}

Future<void> _foreignKeys(
  Database db,
  Database expected,
  String table,
  List<StructureIssue> issues, {
  required bool strict,
}) async {
  final wanted = await expected.rawQuery('PRAGMA foreign_key_list("$table")');
  final actual = await db.rawQuery('PRAGMA foreign_key_list("$table")');
  final ids = wanted.map((item) => item['id']).toSet();
  for (final id in ids) {
    final group =
        wanted.where((item) => item['id'] == id).toList()
          ..sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
    final matches = actual.map((item) => item['id']).toSet().any((actualId) {
      final rows =
          actual.where((item) => item['id'] == actualId).toList()
            ..sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
      return rows.length == group.length &&
          List.generate(group.length, (i) => i).every(
            (i) => [
              'table',
              'from',
              'to',
              'on_update',
              'on_delete',
            ].every((key) => rows[i][key] == group[i][key]),
          );
    });
    if (!matches) {
      issues.add(
        StructureIssue(
          severity:
              strict ? StructureSeverity.unavailable : StructureSeverity.risk,
          kind: StructureIssueKind.foreignKey,
          table: table,
          expected:
              '外键 ${group.map((row) => row['from']).join(',')} → '
              '${group.first['table']}（${group.map((row) => row['to']).join(',')}），'
              '删除 ${group.first['on_delete']}，更新 ${group.first['on_update']}',
          actual: '未找到相同关联及动作的外键约束',
          impact: '数据库不能保证相同的关联完整性；本项不证明已有孤儿记录',
          suggestion: '单独核对关联数据后审核约束，不自动修改或删除业务行',
        ),
      );
    }
  }
}
