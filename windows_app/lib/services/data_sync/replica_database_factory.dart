import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'sync_protocol.dart';
import 'replica_nullable_migration.dart';
import 'sync_table_registry.dart';

class ReplicaDatabaseFactory {
  ReplicaDatabaseFactory(this.registry);

  static const localTables = [
    'app_local_sync_state',
    'app_local_outbox',
    'app_local_dependencies',
    'app_local_id_map',
    'app_local_id_allocators',
    'app_local_row_state',
    'app_local_blobs',
    'app_local_conflicts',
    'app_local_edit_contexts',
    'app_local_repairs',
  ];

  final SyncTableRegistry registry;

  Future<Database> createEmpty(String path) async {
    final file = File(path);
    if (await file.exists()) {
      throw SyncProtocolException('protocol_error', '拒绝覆盖已存在的缓存文件');
    }
    await file.parent.create(recursive: true);
    return openDatabase(
      path,
      version: 1,
      singleInstance: false,
      onConfigure: _configure,
      onCreate: (db, version) async {
        await createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        throw SyncProtocolException(
          'schema_mismatch',
          '未定义可恢复的缓存升级 $oldVersion -> $newVersion',
        );
      },
      onOpen: _validateOpen,
    );
  }

  Future<Database> openExisting(String path) {
    return openDatabase(
      path,
      version: 1,
      singleInstance: false,
      readOnly: false,
      onConfigure: _configure,
      onCreate: (db, version) async {
        throw SyncProtocolException('protocol_error', '打开缓存时不允许建库');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        throw SyncProtocolException(
          'schema_mismatch',
          '未定义可恢复的缓存升级 $oldVersion -> $newVersion',
        );
      },
      onOpen: _validateOpen,
    );
  }

  /// 只读打开旧库。文件不存在时直接失败，不创建空库。
  Future<Database> openPreflightReadOnly(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw SyncProtocolException('protocol_error', '预检目标不存在，已停止且未创建文件');
    }
    return openDatabase(
      path,
      readOnly: true,
      singleInstance: false,
    );
  }

  Future<void> _configure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> createSchema(Database db) async {
    for (final table in registry.replicationOrder) {
      await db.execute(registry.createTableSql(table));
      for (final index in table.indexes) {
        final unique = index.unique ? 'UNIQUE ' : '';
        await db.execute(
          'CREATE ${unique}INDEX ${index.name} ON ${table.name} '
          '(${index.columns.join(', ')})',
        );
      }
    }
    await db.execute('''
CREATE TABLE app_local_sync_state (
  database_uuid TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  protocol_version INTEGER NOT NULL,
  schema_version INTEGER NOT NULL,
  last_pulled_revision INTEGER NOT NULL DEFAULT 0,
  snapshot_complete INTEGER NOT NULL DEFAULT 0,
  last_success_at TEXT NULL,
  generation INTEGER NOT NULL DEFAULT 0
)''');
    await db.execute('''
CREATE TABLE app_local_outbox (
  local_seq INTEGER PRIMARY KEY AUTOINCREMENT,
  operation_id TEXT UNIQUE NOT NULL,
  database_uuid TEXT NOT NULL,
  device_id TEXT NOT NULL,
  actor_user_id INTEGER NOT NULL,
  protocol_version INTEGER NOT NULL,
  command_type TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  payload_hash TEXT NOT NULL,
  edit_context_id TEXT NOT NULL,
  status TEXT NOT NULL,
  local_applied INTEGER NOT NULL DEFAULT 0,
  attempt_count INTEGER NOT NULL DEFAULT 0,
  receipt_json TEXT NULL,
  error_code TEXT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''');
    await db.execute(
      'CREATE INDEX idx_outbox_status_seq ON app_local_outbox (status, local_seq)',
    );
    await db.execute('''
CREATE TABLE app_local_dependencies (
  operation_id TEXT NOT NULL,
  depends_on_operation_id TEXT NOT NULL,
  PRIMARY KEY (operation_id, depends_on_operation_id)
)''');
    await db.execute(
      'CREATE INDEX idx_dependencies_parent ON app_local_dependencies (depends_on_operation_id)',
    );
    await db.execute('''
CREATE TABLE app_local_id_map (
  table_name TEXT NOT NULL,
  temporary_id INTEGER NOT NULL,
  server_id INTEGER NOT NULL,
  create_operation_id TEXT NOT NULL,
  PRIMARY KEY (table_name, temporary_id),
  UNIQUE (table_name, server_id)
)''');
    await db.execute('''
CREATE TABLE app_local_id_allocators (
  table_name TEXT PRIMARY KEY,
  next_temporary_id INTEGER NOT NULL
)''');
    await db.execute('''
CREATE TABLE app_local_row_state (
  table_name TEXT NOT NULL,
  record_id INTEGER NOT NULL,
  revision INTEGER NOT NULL,
  is_deleted INTEGER NOT NULL,
  PRIMARY KEY (table_name, record_id)
)''');
    await db.execute('''
CREATE TABLE app_local_blobs (
  blob_sha256 TEXT PRIMARY KEY,
  byte_length INTEGER NOT NULL,
  bytes BLOB NOT NULL
)''');
    await db.execute('''
CREATE TABLE app_local_conflicts (
  operation_id TEXT PRIMARY KEY,
  error_code TEXT NOT NULL,
  base_json TEXT NOT NULL,
  local_json TEXT NOT NULL,
  remote_json TEXT NOT NULL,
  detected_at TEXT NOT NULL,
  resolution TEXT NULL
)''');
    await db.execute('''
CREATE TABLE app_local_edit_contexts (
  context_id TEXT PRIMARY KEY,
  database_uuid TEXT NOT NULL,
  actor_user_id INTEGER NOT NULL,
  generation INTEGER NOT NULL,
  root_ref TEXT NOT NULL,
  base_rows_json TEXT NOT NULL,
  base_versions_json TEXT NOT NULL,
  base_members_json TEXT NOT NULL,
  draft_json TEXT NOT NULL,
  created_at TEXT NOT NULL
)''');
    await db.execute('''
CREATE TABLE app_local_repairs (
  repair_id TEXT PRIMARY KEY,
  database_uuid TEXT NOT NULL,
  actor_user_id INTEGER NOT NULL,
  phase TEXT NOT NULL,
  action TEXT NOT NULL,
  frozen_operations_json TEXT NOT NULL,
  drafts_json TEXT NOT NULL,
  replacement_map_json TEXT NOT NULL,
  snapshot_revision INTEGER NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)''');
  }

  Future<void> _ensureAiProviderSettings(Database db) async {
    const name = 'ai_provider_settings';
    final table = registry.byName[name];
    if (table == null) return;
    final existing = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [name],
    );
    if (existing.isNotEmpty) return;
    await db.execute(registry.createTableSql(table));
    for (final index in table.indexes) {
      final unique = index.unique ? 'UNIQUE ' : '';
      await db.execute(
        'CREATE ${unique}INDEX IF NOT EXISTS ${index.name} ON ${table.name} '
        '(${index.columns.join(', ')})',
      );
    }
  }

  Future<void> _validateOpen(Database db) async {
    await migrateReplicaNullableColumns(db, registry);
    await _ensureAiProviderSettings(db);
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final names = {for (final row in rows) row['name'] as String};
    for (final table in registry.tables) {
      if (!names.contains(table.name)) {
        throw SyncProtocolException('schema_mismatch', '缓存缺少表 ${table.name}');
      }
    }
    for (final name in localTables) {
      if (!names.contains(name)) {
        throw SyncProtocolException('schema_mismatch', '缓存缺少本地表 $name');
      }
    }
    final users = await db.rawQuery('SELECT COUNT(*) AS count FROM users');
    final patients =
        await db.rawQuery('SELECT COUNT(*) AS count FROM patients');
    if (Sqflite.firstIntValue(users) == null ||
        Sqflite.firstIntValue(patients) == null) {
      throw SyncProtocolException('schema_mismatch', '缓存计数失败');
    }
  }
}

String mysqlCachePath({
  required String dataDirectory,
  required String databaseUuid,
}) {
  validateHexId(databaseUuid, 'database_uuid');
  return '$dataDirectory/mysql_cache/$databaseUuid/cache_v1.sqlite';
}
