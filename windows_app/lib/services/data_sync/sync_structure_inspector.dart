import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:mysql1/mysql1.dart';
import 'mysql_structure_diagnostics.dart';
import 'sync_protocol.dart';
import '../../features/settings/helpers/table_definitions_adapter.dart';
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
        table.name: registry.createTableSql(table,
            includeDefaults: true, replica: false),
    };
    for (final name in TableDefinitionsAdapter.getAllSystemTableNames()) {
      result[name] = TableSchemaFactory.getSchema(name, DatabaseType.sqlite)
          .createTableSql;
    }
    return result;
  }

  Future<StructureReport> diagnoseSqlite(Database db, {bool replica = false}) =>
      diagnoseSqliteStructure(
          db: db,
          registry: registry,
          replica: replica,
          standaloneDefinitions: replica ? const {} : standaloneDefinitions());

  Future<List<String>> inspectSqlite(Database db,
          {bool replica = false}) async =>
      (await diagnoseSqlite(db, replica: replica))
          .issues
          .map((item) => item.description)
          .toList();

  Future<List<String>> inspectStandalone(Database db) => inspectSqlite(db);

  Future<StructureReport> diagnoseMysql(MySqlConnection db,
      {bool protocol = true, String? expectedUuid}) async {
    StructureReport? report;
    try {
      final columns = await db.query(
          'SELECT TABLE_NAME,COLUMN_NAME,COLUMN_TYPE,IS_NULLABLE,COLUMN_DEFAULT,EXTRA '
          'FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE()');
      final indexes = await db.query(
          'SELECT TABLE_NAME,INDEX_NAME,NON_UNIQUE,SEQ_IN_INDEX,COLUMN_NAME,SUB_PART '
          'FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=DATABASE()');
      final foreign = await db.query(
          'SELECT TABLE_NAME,CONSTRAINT_NAME,ORDINAL_POSITION,COLUMN_NAME,'
          'REFERENCED_TABLE_NAME,REFERENCED_COLUMN_NAME '
          'FROM information_schema.KEY_COLUMN_USAGE '
          'WHERE TABLE_SCHEMA=DATABASE() AND REFERENCED_TABLE_NAME IS NOT NULL');
      final metadata = _metadataRows(columns);
      report = diagnoseMysqlMetadata(
        registry: registry,
        columns: metadata,
        indexes: _metadataRows(indexes),
        foreignKeys: _metadataRows(foreign),
        protocol: protocol,
      );
      if (protocol &&
          const {
            'database_uuid',
            'protocol_version',
            'schema_version',
            'singleton_id'
          }.every((name) => metadata.any((row) =>
              row['TABLE_NAME'] == 'app_sync_meta' &&
              row['COLUMN_NAME'] == name))) {
        final rows = await db.query(
            'SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id=1');
        final uuid = rows.length == 1 ? rows.single['database_uuid'] : null;
        if (rows.length != 1 ||
            uuid is! String ||
            !RegExp(r'^[a-f0-9]{32}$').hasMatch(uuid) ||
            rows.single['protocol_version'] != protocolVersion ||
            rows.single['schema_version'] != schemaVersion ||
            (expectedUuid != null && uuid != expectedUuid)) {
          report.issues.add(const StructureIssue(
            severity: StructureSeverity.unavailable,
            kind: StructureIssueKind.identity,
            table: 'app_sync_meta',
            expected: '唯一且匹配当前配置的主库身份、受支持的协议及结构版本',
            actual: '主库身份或版本未匹配，或协议身份行缺失',
            impact: '不能安全绑定该库的同步会话',
            suggestion: '检查所选主库和协议初始化记录，不自动重建版本或设备身份',
          ));
        }
      }
      return report;
    } catch (_) {
      return StructureReport(
        target: StructureTarget.mysqlPrimary,
        tables: report?.tables ?? {...registry.byName.keys},
        issues: [
          ...?report?.issues,
          const StructureIssue(
            severity: StructureSeverity.unknown,
            kind: StructureIssueKind.incomplete,
            table: '检测过程',
            expected: '完整读取主库元数据及协议身份',
            actual: '连接、权限或元数据读取失败，检查未完成',
            impact: '不能判断主库结构是否正常',
            suggestion: '检查目标、连接和元数据权限后重试；没有修改主库',
          ),
        ],
        completed: false,
      );
    }
  }

  Future<List<String>> inspectMysql(MySqlConnection db,
          {bool protocol = true, String? expectedUuid}) async =>
      (await diagnoseMysql(db, protocol: protocol, expectedUuid: expectedUuid))
          .issues
          .map((item) => item.description)
          .toList();

  // information_schema.COLUMNS.COLUMN_TYPE and COLUMN_DEFAULT can be Blob.
  // Decode metadata strictly; Blob.toString() silently replaces malformed UTF-8.
  List<Map<String, Object?>> _metadataRows(Results rows) => [
        for (final row in rows)
          {
            for (final entry in row.fields.entries)
              entry.key: switch (entry.value) {
                final Blob blob => utf8.decode(blob.toBytes()),
                final value => value,
              },
          },
      ];
}
