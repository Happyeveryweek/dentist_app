import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'sync_structure_inspector.dart';
import 'sync_table_registry.dart';
import 'sync_protocol.dart';
import 'target_backup_service.dart';
import '../../features/settings/helpers/table_definitions_adapter.dart';

class StandaloneStructurePlan {
  StandaloneStructurePlan(this.path, this.statements, this.manual);
  final String path;
  final List<String> statements, manual;
}

class StandaloneStructureRepair {
  Future<StandaloneStructurePlan> preview(String path) async {
    if (!await File(path).exists()) throw StateError('独立 SQLite 文件不存在');
    final db = await openDatabase(path, readOnly: true, singleInstance: false);
    final statements = <String>[];
    final manual = <String>[];
    try {
      if ((await db.rawQuery("SELECT name FROM sqlite_master WHERE name LIKE 'app_local_%' AND type='table'")).isNotEmpty) {
        throw StateError('所选文件是 MySQL 专属副本，禁止作为独立库补表');
      }
      final definitions = SyncStructureInspector(SyncTableRegistry.instance).standaloneDefinitions();
      for (final entry in definitions.entries) {
        final columns = await db.rawQuery('PRAGMA table_info("${entry.key}")');
        if (columns.isEmpty) {
          statements.add(entry.value);
          final registered = SyncTableRegistry.instance.tables.where((t) => t.name == entry.key).toList();
          if (!TableDefinitionsAdapter.getAllSystemTableNames().contains(entry.key) && registered.isNotEmpty) {
            for (final index in registered.single.indexes) {
              statements.add('CREATE ${index.unique ? 'UNIQUE ' : ''}INDEX ${index.name} ON ${entry.key} (${index.columns.join(',')})');
            }
          }
          continue;
        }
        final expected = await openDatabase(inMemoryDatabasePath, singleInstance: false);
        try {
          await expected.execute(entry.value);
          for (final column in await expected.rawQuery('PRAGMA table_info("${entry.key}")')) {
            if (columns.any((c) => c['name'] == column['name'])) continue;
            final name = column['name'] as String;
            final defaultValue = column['dflt_value'];
            final defaultText = defaultValue?.toString();
            final unsafeDefault = defaultText != null &&
                (defaultText.contains('(') || defaultText.toUpperCase().contains('CURRENT_'));
            final foreign = await expected.rawQuery('PRAGMA foreign_key_list("${entry.key}")');
            var uniqueColumn = false;
            for (final index in await expected.rawQuery('PRAGMA index_list("${entry.key}")')) {
              if (index['unique'] != 1) continue;
              final parts = await expected.rawQuery('PRAGMA index_info("${index['name']}")');
              if (parts.any((r) => r['name'] == name)) uniqueColumn = true;
            }
            if (uniqueColumn || foreign.any((r) => r['from'] == name) || column['pk'] != 0 || (column['notnull'] == 1 && defaultValue == null) || unsafeDefault) {
              manual.add('${entry.key}.$name 无法无损自动新增，需要单独迁移');
              continue;
            }
            // Only nullable columns or literal defaults are added to populated tables.
            statements.add('ALTER TABLE "${entry.key}" ADD COLUMN "$name" ${column['type']}'
                '${column['notnull'] == 1 ? ' NOT NULL' : ''}'
                '${defaultValue == null ? '' : ' DEFAULT $defaultValue'}');
          }
        } finally { await expected.close(); }
      }
    } finally { await db.close(); }
    return StandaloneStructurePlan(path, statements, manual);
  }

  Future<String> apply(StandaloneStructurePlan approved, String protectionPath) async {
    if (approved.statements.isEmpty) throw StateError('没有可自动补齐的项目');
    final current = await preview(approved.path);
    if (canonicalJson(current.statements) != canonicalJson(approved.statements)) {
      throw StateError('结构已变化，请重新预览');
    }
    await TargetBackupService.snapshotStandalone(approved.path, protectionPath);
    final db = await openDatabase(approved.path, singleInstance: false);
    try {
      await db.execute('PRAGMA foreign_keys = ON');
      await db.transaction((txn) async {
        for (final sql in approved.statements) { await txn.execute(sql); }
      });
    } finally { await db.close(); }
    return protectionPath;
  }
}
