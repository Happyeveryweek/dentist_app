import 'package:mysql1/mysql1.dart';
import 'package:sqflite/sqflite.dart';
import 'sync_table_registry.dart';
import 'replica_database_factory.dart';
import '../../models/schemas/table_schema.dart';
import '../../features/settings/helpers/table_definitions_adapter.dart';

/// This service issues metadata reads only. Differences never trigger DDL.
class SyncStructureInspector {
  SyncStructureInspector(this.registry);
  final SyncTableRegistry registry;

  Future<List<String>> inspectStandalone(Database db) async {
    final definitions = standaloneDefinitions();
    final issues = <String>[];
    for (final entry in definitions.entries) {
      final columns = await db.rawQuery('PRAGMA table_info("${entry.key}")');
      if (columns.isEmpty) { issues.add('缺少表 ${entry.key}'); continue; }
      final expected = await openDatabase(inMemoryDatabasePath, singleInstance: false);
      try {
        await expected.execute(entry.value);
        final registered = registry.tables.where((t) => t.name == entry.key).toList();
        if (!TableDefinitionsAdapter.getAllSystemTableNames().contains(entry.key) && registered.isNotEmpty) {
          for (final index in registered.single.indexes) {
            await expected.execute('CREATE ${index.unique ? 'UNIQUE ' : ''}INDEX ${index.name} ON ${entry.key} (${index.columns.join(',')})');
          }
        }
        for (final column in await expected.rawQuery('PRAGMA table_info("${entry.key}")')) {
          final rows = columns.where((r) => r['name'] == column['name']).toList();
          if (rows.isEmpty) { issues.add('${entry.key}.${column['name']} 缺少列'); continue; }
          final actual = rows.single;
          if (['type','notnull','pk'].any((key) => actual[key] != column[key]) ||
              _default(actual['dflt_value']) != _default(column['dflt_value'])) {
            issues.add('${entry.key}.${column['name']} 类型、约束或默认值不同');
          }
        }
        await _inspectIndexes(db, expected, entry.key, issues);
        final foreign = await db.rawQuery('PRAGMA foreign_key_list("${entry.key}")');
        for (final row in await expected.rawQuery('PRAGMA foreign_key_list("${entry.key}")')) {
          if (!foreign.any((r) => ['table','from','to','on_update','on_delete'].every((key) => r[key] == row[key]))) issues.add('${entry.key} 外键不同');
        }
      } finally { await expected.close(); }
    }
    return issues;
  }

  Map<String, String> standaloneDefinitions() {
    final result = {for (final table in registry.replicationOrder) table.name: registry.createTableSql(table, includeDefaults: true, replica: false)};
    // Independent mode retains its existing column types, defaults and helper tables.
    for (final name in TableDefinitionsAdapter.getAllSystemTableNames()) {
      result[name] = TableSchemaFactory.getSchema(name, DatabaseType.sqlite).createTableSql;
    }
    return result;
  }

  Future<List<String>> inspectSqlite(Database db,
      {bool replica = false}) async {
    final issues = <String>[];
    final tables =
        (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'"))
            .map((r) => r['name'])
            .toSet();
    for (final table in registry.tables) {
      if (!tables.contains(table.name)) {
        issues.add('缺少表 ${table.name}');
        continue;
      }
      final columns = await db.rawQuery('PRAGMA table_info("${table.name}")');
      for (final column in table.columns) {
        final actual = columns.where((r) => r['name'] == column.name).toList();
        if (actual.isEmpty) {
          issues.add('${table.name}.${column.name} 缺少列');
          continue;
        }
        final row = actual.single;
        if ((row['type'] as String).toUpperCase() !=
                column.sqliteType.toUpperCase() ||
            (row['pk'] != 0) != column.primaryKey ||
            (!column.primaryKey && (row['notnull'] == 0) !=
                    (replica ? column.replicaNullable : column.nullable))) {
          issues.add('${table.name}.${column.name} 类型或约束不同');
        }
        // Replica DDL intentionally has no defaults: all fields arrive explicitly.
        if (!replica &&
            _default(row['dflt_value']) != _default(column.defaultSql)) {
          issues.add('${table.name}.${column.name} 默认值不同');
        }
      }
      for (final row in columns) {
        if (!table.columns.any((c) => c.name == row['name'])) {
          issues.add('${table.name}.${row['name']} 附加列');
        }
      }
      final indexes = await db.rawQuery('PRAGMA index_list("${table.name}")');
      for (final expected in table.indexes) {
        var found = false;
        for (final index in indexes) {
          final name = (index['name'] as String).replaceAll('"', '""');
          final parts = await db.rawQuery('PRAGMA index_info("$name")');
          if (parts.map((r) => r['name']).join(',') ==
                  expected.columns.join(',') &&
              (index['unique'] == 1) == expected.unique) {
            found = true;
          }
        }
        if (!found) {
          issues.add('${table.name} 缺少索引语义 ${expected.columns.join(",")}');
        }
      }
      final foreign =
          await db.rawQuery('PRAGMA foreign_key_list("${table.name}")');
      for (final expected in table.foreignKeys) {
        if (!expected.columns.asMap().entries.every((e) => foreign.any((r) =>
            r['table'] == expected.refTable &&
            r['from'] == e.value &&
            r['to'] == expected.refColumns[e.key]))) {
          issues.add('${table.name} 外键不同 ${expected.columns.join(",")}');
        }
      }
    }
    if (replica) {
      final expected = await openDatabase(inMemoryDatabasePath, singleInstance: false);
      try {
        await ReplicaDatabaseFactory(registry).createSchema(expected);
        final local = await expected.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'app_local_%'");
        for (final table in local) {
          final name = table['name'] as String;
          if (!tables.contains(name)) { issues.add('缺少协议表 $name'); continue; }
          final shape = await expected.rawQuery('PRAGMA table_info("$name")');
          final actual = await db.rawQuery('PRAGMA table_info("$name")');
          for (final column in shape) {
            final found = actual.where((r) => r['name'] == column['name']).toList();
            if (found.isEmpty) { issues.add('$name.${column['name']} 缺少协议列'); continue; }
            final row = found.single;
            if (['type','notnull','pk'].any((key) => row[key] != column[key]) ||
                _default(row['dflt_value']) != _default(column['dflt_value'])) {
              issues.add('$name.${column['name']} 协议类型、约束或默认值不同');
            }
          }
          for (final row in actual) {
            if (!shape.any((c) => c['name'] == row['name'])) issues.add('$name.${row['name']} 附加协议列');
          }
          await _inspectIndexes(db, expected, name, issues);
        }
      } finally { await expected.close(); }
    }
    return issues;
  }

  Future<void> _inspectIndexes(Database actual, Database expected, String table,
      List<String> issues) async {
    final wanted = await expected.rawQuery('PRAGMA index_list("$table")');
    final existing = await actual.rawQuery('PRAGMA index_list("$table")');
    for (final index in wanted) {
      final parts = await expected.rawQuery('PRAGMA index_info("${index['name']}")');
      var found = false;
      for (final candidate in existing) {
        final name = (candidate['name'] as String).replaceAll('"', '""');
        final columns = await actual.rawQuery('PRAGMA index_info("$name")');
        if (candidate['unique'] == index['unique'] && columns.map((r) => r['name']).join(',') == parts.map((r) => r['name']).join(',')) found = true;
      }
      if (!found) issues.add('$table 缺少索引 ${parts.map((r) => r['name']).join(',')}');
    }
  }

  Future<List<String>> inspectMysql(MySqlConnection db,
      {bool protocol = true, String? expectedUuid}) async {
    final issues = <String>[];
    final columns = await db.query(
        'SELECT TABLE_NAME,COLUMN_NAME,COLUMN_TYPE,IS_NULLABLE,COLUMN_DEFAULT,COLUMN_KEY FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()');
    final indexes = await db.query(
        'SELECT TABLE_NAME,INDEX_NAME,NON_UNIQUE,SEQ_IN_INDEX,COLUMN_NAME FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE() ORDER BY TABLE_NAME,INDEX_NAME,SEQ_IN_INDEX');
    final foreign = await db.query(
        'SELECT TABLE_NAME,COLUMN_NAME,REFERENCED_TABLE_NAME,REFERENCED_COLUMN_NAME FROM information_schema.KEY_COLUMN_USAGE WHERE TABLE_SCHEMA = DATABASE() AND REFERENCED_TABLE_NAME IS NOT NULL');
    for (final table in registry.tables) {
      final actual =
          columns.where((r) => r['TABLE_NAME'] == table.name).toList();
      if (actual.isEmpty) {
        issues.add('缺少表 ${table.name}');
        continue;
      }
      for (final column in table.columns) {
        final found =
            actual.where((r) => r['COLUMN_NAME'] == column.name).toList();
        if (found.isEmpty) {
          issues.add('${table.name}.${column.name} 缺少列');
          continue;
        }
        final row = found.single;
        if (_type(row['COLUMN_TYPE']) != _type(column.mysqlType) ||
            (row['IS_NULLABLE'] == 'YES') != column.nullable ||
            (row['COLUMN_KEY'] == 'PRI') != column.primaryKey ||
            _default(row['COLUMN_DEFAULT']) != _default(column.defaultSql)) {
          issues.add('${table.name}.${column.name} 类型、约束或默认值不同');
        }
      }
      for (final row in actual) {
        if (!table.columns.any((c) => c.name == row['COLUMN_NAME'])) {
          issues.add('${table.name}.${row['COLUMN_NAME']} 附加列');
        }
      }
      final groups = <String, List<ResultRow>>{};
      for (final row in indexes.where((r) => r['TABLE_NAME'] == table.name)) {
        groups.putIfAbsent(row['INDEX_NAME'] as String, () => []).add(row);
      }
      for (final expected in table.indexes) {
        if (!groups.values.any((g) =>
            g.map((r) => r['COLUMN_NAME']).join(',') ==
                expected.columns.join(',') &&
            (g.first['NON_UNIQUE'] == 0) == expected.unique)) {
          issues.add('${table.name} 缺少索引语义 ${expected.columns.join(",")}');
        }
      }
      for (final expected in table.foreignKeys) {
        if (!expected.columns.asMap().entries.every((e) => foreign.any((r) =>
            r['TABLE_NAME'] == table.name &&
            r['COLUMN_NAME'] == e.value &&
            r['REFERENCED_TABLE_NAME'] == expected.refTable &&
            r['REFERENCED_COLUMN_NAME'] == expected.refColumns[e.key]))) {
          issues.add('${table.name} 外键不同');
        }
      }
    }
    if (protocol) {
      const shapes = <String, Map<String, String>>{
        'app_sync_meta': {
          'singleton_id': 'tinyint',
          'database_uuid': 'char(32)',
          'protocol_version': 'int',
          'schema_version': 'int',
          'current_revision': 'bigint',
          'activated_at': 'datetime'
        },
        'app_sync_row_state': {
          'table_name': 'varchar(64)',
          'record_id': 'bigint',
          'revision': 'bigint',
          'is_deleted': 'tinyint'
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
          'decided_at': 'datetime'
        },
        'app_schema_migrations': {
          'migration_id': 'varchar(64)',
          'script_sha256': 'char(64)',
          'applied_at': 'datetime',
          'report_json': 'longtext'
        },
      };
      const primaryKeys = <String, Set<String>>{
        'app_sync_meta': {'singleton_id'},
        'app_sync_row_state': {'table_name', 'record_id'},
        'app_sync_receipts': {'operation_id'},
        'app_schema_migrations': {'migration_id'},
      };
      for (final table in shapes.entries) {
        final actual =
            columns.where((r) => r['TABLE_NAME'] == table.key).toList();
        for (final expected in table.value.entries) {
          final found =
              actual.where((r) => r['COLUMN_NAME'] == expected.key).toList();
          if (found.length != 1) {
            issues.add('${table.key}.${expected.key} 缺少协议列');
            continue;
          }
          final row = found.single;
          if (_type(row['COLUMN_TYPE']) != expected.value ||
              row['IS_NULLABLE'] != 'NO' ||
              row['COLUMN_DEFAULT'] != null ||
              (row['COLUMN_KEY'] == 'PRI') !=
                  (primaryKeys[table.key]?.contains(expected.key) == true)) {
            issues.add('${table.key}.${expected.key} 协议类型或约束不符');
          }
        }
        for (final row in actual) {
          if (!table.value.containsKey(row['COLUMN_NAME'])) {
            issues.add('${table.key}.${row['COLUMN_NAME']} 附加协议列');
          }
        }
      }
    }
    if (protocol) {
      // Index semantics from the approved v1 migration DDL.
      for (final entry in const <String, List<String>>{
        'app_sync_row_state': ['revision'],
        'app_sync_receipts': ['device_id', 'decision_revision'],
      }.entries) {
        final groups = <String, List<ResultRow>>{};
        for (final row in indexes.where((r) => r['TABLE_NAME'] == entry.key)) {
          groups.putIfAbsent(row['INDEX_NAME'] as String, () => []).add(row);
        }
        if (!groups.values.any((rows) => rows.first['NON_UNIQUE'] == 1 && rows.map((r) => r['COLUMN_NAME']).join(',') == entry.value.join(','))) {
          issues.add('${entry.key} 缺少协议索引 ${entry.value.join(',')}');
        }
      }
      for (final table in const [
        'app_sync_meta',
        'app_sync_row_state',
        'app_sync_receipts',
        'app_schema_migrations'
      ]) {
        if (!columns.any((r) => r['TABLE_NAME'] == table)) {
          issues.add('缺少协议表 $table');
        }
      }
      if (const ['database_uuid','protocol_version','schema_version','singleton_id'].every((name) => columns.any((r) => r['TABLE_NAME'] == 'app_sync_meta' && r['COLUMN_NAME'] == name))) {
        final rows = await db.query(
            'SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id = 1');
        if (rows.length != 1 ||
            rows.single['protocol_version'] != 1 ||
            rows.single['schema_version'] != 1 ||
            (expectedUuid != null && rows.single['database_uuid'] != expectedUuid)) {
          issues.add('协议元数据版本或已配置主库身份不符');
        }
      }
    }
    return issues;
  }

  String _default(Object? value) =>
      value
          ?.toString()
          .toLowerCase()
          .replaceAll("'", '')
          .replaceAll('()', '')
          .replaceAll('(', '')
          .replaceAll(')', '') ??
      '';
  String _type(Object? value) =>
      value.toString().toLowerCase().replaceAll(RegExp(r'(?<=int)\(\d+\)'), '');
}
