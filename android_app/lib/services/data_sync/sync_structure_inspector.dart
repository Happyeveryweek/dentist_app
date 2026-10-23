import 'package:sqflite/sqflite.dart';

import '../../models/schemas/table_schema.dart';
import 'sqlite_structure_diagnostics.dart';
import 'structure_report.dart';
import 'sync_table_registry.dart';

/// Metadata reads only. Neither diagnostics nor connection tests perform DDL.
class SyncStructureInspector {
  SyncStructureInspector(this.registry);
  final SyncTableRegistry registry;

  Map<String, String> standaloneDefinitions() {
    final result = {
      for (final table in registry.replicationOrder)
        table.name: registry.createTableSql(
          table,
          includeDefaults: true,
          replica: false,
        ),
    };
    // Android has no Windows structure-log table; retain its own standalone definitions.
    for (final name in registry.byName.keys) {
      if (const {
        'clinical_text_templates',
        'ai_provider_settings',
      }.contains(name)) {
        continue;
      }
      result[name] =
          TableSchemaFactory.getSchema(
            name,
            DatabaseType.sqlite,
          ).createTableSql;
    }
    return result;
  }

  Future<StructureReport> diagnoseSqlite(Database db, {bool replica = false}) =>
      diagnoseSqliteStructure(
        db: db,
        registry: registry,
        replica: replica,
        standaloneDefinitions: replica ? const {} : standaloneDefinitions(),
      );

  Future<List<String>> inspectSqlite(
    Database db, {
    bool replica = false,
  }) async =>
      (await diagnoseSqlite(
        db,
        replica: replica,
      )).issues.map((item) => item.description).toList();

  Future<List<String>> inspectStandalone(Database db) => inspectSqlite(db);
}
