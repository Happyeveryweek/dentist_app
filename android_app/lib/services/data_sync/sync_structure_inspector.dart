import 'package:sqflite/sqflite.dart';
import 'sync_table_registry.dart';

/// This service issues metadata reads only. Differences never trigger DDL.
class SyncStructureInspector {
  SyncStructureInspector(this.registry);
  final SyncTableRegistry registry;

  Future<List<String>> inspectSqlite(
    Database db, {
    bool replica = false,
  }) async {
    final issues = <String>[];
    final tables =
        (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table'",
        )).map((r) => r['name']).toSet();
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
            (!column.primaryKey &&
                (row['notnull'] == 0) !=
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
      final foreign = await db.rawQuery(
        'PRAGMA foreign_key_list("${table.name}")',
      );
      for (final expected in table.foreignKeys) {
        if (!expected.columns.asMap().entries.every(
          (e) => foreign.any(
            (r) =>
                r['table'] == expected.refTable &&
                r['from'] == e.value &&
                r['to'] == expected.refColumns[e.key],
          ),
        )) {
          issues.add('${table.name} 外键不同 ${expected.columns.join(",")}');
        }
      }
    }
    if (replica) {
      for (final name in const [
        'app_local_sync_state',
        'app_local_outbox',
        'app_local_dependencies',
        'app_local_id_map',
        'app_local_blobs',
        'app_local_row_state',
        'app_local_edit_contexts',
        'app_local_conflicts',
        'app_local_repairs',
      ]) {
        if (!tables.contains(name)) issues.add('缺少协议表 $name');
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
}
