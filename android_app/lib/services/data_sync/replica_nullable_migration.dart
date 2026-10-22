import 'package:sqflite/sqflite.dart';

import 'sync_table_registry.dart';

/// Rebuilds replica tables whose column nullability is stricter than the
/// manifest's replica DDL (e.g. `material_images.image_data` became NULLABLE so
/// originals can be fetched on demand). SQLite cannot ALTER a NOT NULL
/// constraint, so the table is copied into a fresh one; all rows, indexes and
/// triggers are preserved. Idempotent; runs on every open of a replica.
Future<List<String>> migrateReplicaNullableColumns(
  Database db,
  SyncTableRegistry registry,
) async {
  final migrated = <String>[];
  for (final table in registry.tables) {
    if (!table.columns.any((c) => c.replicaNullable && !c.nullable)) continue;
    final exists = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table.name],
    );
    if (exists.isEmpty) continue;
    final info = await db.rawQuery('PRAGMA table_info("${table.name}")');
    final strict = info.any((row) {
      final column = table[row['name'] as String];
      return column != null &&
          !column.primaryKey &&
          column.replicaNullable &&
          row['notnull'] != 0;
    });
    if (!strict) continue;
    final present = {for (final row in info) row['name'] as String};
    final columns =
        table.columns.map((c) => c.name).where(present.contains).join(', ');
    final extras = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE tbl_name = ? "
      "AND type IN ('index', 'trigger') AND sql IS NOT NULL",
      [table.name],
    );
    final temp = '__nullable_${table.name}';
    final ddl = registry
        .createTableSql(table)
        .replaceFirst('CREATE TABLE ${table.name} (', 'CREATE TABLE $temp (');
    final fk = await db.rawQuery('PRAGMA foreign_keys');
    final fkOn = fk.isNotEmpty && fk.first.values.first == 1;
    if (fkOn) await db.execute('PRAGMA foreign_keys = OFF');
    try {
      await db.transaction((txn) async {
        await txn.execute('DROP TABLE IF EXISTS $temp');
        await txn.execute(ddl);
        await txn.execute(
          'INSERT INTO $temp ($columns) SELECT $columns FROM ${table.name}',
        );
        await txn.execute('DROP TABLE ${table.name}');
        await txn.execute('ALTER TABLE $temp RENAME TO ${table.name}');
        for (final row in extras) {
          await txn.execute(row['sql'] as String);
        }
      });
    } finally {
      if (fkOn) await db.execute('PRAGMA foreign_keys = ON');
    }
    migrated.add(table.name);
  }
  return migrated;
}
