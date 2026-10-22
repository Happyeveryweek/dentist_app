import 'package:sqflite/sqflite.dart';

import 'primary_snapshot_reads.dart';
import 'primary_store.dart';
import 'replica_database_factory.dart';
import 'sync_protocol.dart';
import 'sync_table_registry.dart';

/// 替身主库。事务由真实 SQLite 提交或回滚。
/// 它用来在没有隔离 MySQL 时跑通启动会话，不能代替 MySQL 行锁验收。
class SqlitePrimaryStore implements PrimaryStore {
  SqlitePrimaryStore({
    required this.database,
    required this.registry,
    required this.databaseUuid,
  });

  final Database database;
  final SyncTableRegistry registry;
  final String databaseUuid;

  static Future<SqlitePrimaryStore> open({
    required String path,
    required String databaseUuid,
    SyncTableRegistry? registry,
  }) async {
    final tables = registry ?? SyncTableRegistry.instance;
    final file = await _openFile(path, tables);
    await _ensureMeta(file, databaseUuid);
    return SqlitePrimaryStore(
      database: file,
      registry: tables,
      databaseUuid: databaseUuid,
    );
  }

  static Future<Database> _openFile(
      String path, SyncTableRegistry registry) async {
    final factory = ReplicaDatabaseFactory(registry);
    final exists = await databaseExists(path);
    if (!exists) {
      return factory.createEmpty(path);
    }
    return factory.openExisting(path);
  }

  static Future<void> _ensureMeta(
      Database database, String databaseUuid) async {
    await database.execute('''
CREATE TABLE IF NOT EXISTS app_sync_meta (
  singleton_id INTEGER PRIMARY KEY,
  database_uuid TEXT NOT NULL,
  protocol_version INTEGER NOT NULL,
  schema_version INTEGER NOT NULL,
  current_revision INTEGER NOT NULL,
  activated_at TEXT NOT NULL
)''');
    await database.execute('''
CREATE TABLE IF NOT EXISTS app_sync_receipts (
  operation_id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  actor_user_id INTEGER NOT NULL,
  payload_hash TEXT NOT NULL,
  outcome TEXT NOT NULL,
  decision_revision INTEGER NOT NULL,
  result_json TEXT NOT NULL
)''');
    await database.execute('''
CREATE TABLE IF NOT EXISTS app_sync_row_state (
  table_name TEXT NOT NULL,
  record_id INTEGER NOT NULL,
  revision INTEGER NOT NULL,
  is_deleted INTEGER NOT NULL,
  PRIMARY KEY (table_name, record_id)
)''');
    final rows = await database.query('app_sync_meta');
    if (rows.isEmpty) {
      await database.insert('app_sync_meta', {
        'singleton_id': 1,
        'database_uuid': databaseUuid,
        'protocol_version': protocolVersion,
        'schema_version': schemaVersion,
        'current_revision': 1,
        'activated_at': '2026-01-01 00:00:00',
      });
    } else if (rows.single['database_uuid'] != databaseUuid) {
      throw SyncProtocolException('identity_mismatch', '替身主库身份与配置不一致');
    }
  }

  Future<void> ensureActor(int userId) async {
    final existing = await database.query(
      'users',
      where: 'id = ?',
      whereArgs: [userId],
    );
    if (existing.isNotEmpty) return;
    await database.insert('users', {
      'id': userId,
      'username': 'protocol-actor',
      'email': 'actor@example.com',
      'doctor': '会话医生',
      'password': 'pbkdf2_sha256\$1\$aa\$bb',
      'role': 'admin',
      'created_at': '2026-01-01 00:00:00',
      'updated_at': '2026-01-01 00:00:00',
    });
    await database.insert('app_sync_row_state', {
      'table_name': 'users',
      'record_id': userId,
      'revision': 1,
      'is_deleted': 0,
    });
  }

  @override
  Future<T> readCommitted<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    return database.transaction((txn) => action(_SqlitePrimaryTx(txn, this)));
  }

  @override
  Future<T> repeatableRead<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    return readCommitted(action);
  }
}

class _SqlitePrimaryTx implements PrimaryTransaction, PrimarySnapshotReads {
  _SqlitePrimaryTx(this.txn, this.store);

  final Transaction txn;
  final SqlitePrimaryStore store;

  @override
  Future<SyncMeta> lockMeta() async {
    final rows = await txn.query('app_sync_meta', where: 'singleton_id = 1');
    if (rows.length != 1) {
      throw SyncProtocolException('schema_mismatch', '主库 meta 必须恰好一行');
    }
    final row = rows.single;
    if (row['database_uuid'] != store.databaseUuid) {
      throw SyncProtocolException('identity_mismatch', '主库身份不一致');
    }
    return SyncMeta(
      databaseUuid: row['database_uuid'] as String,
      protocolVersion: row['protocol_version'] as int,
      schemaVersion: row['schema_version'] as int,
      currentRevision: row['current_revision'] as int,
    );
  }

  @override
  Future<StoredReceipt?> findReceipt(String operationId) async {
    final rows = await txn.query(
      'app_sync_receipts',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return StoredReceipt(
      operationId: row['operation_id'] as String,
      deviceId: row['device_id'] as String,
      actorUserId: row['actor_user_id'] as int,
      payloadHash: row['payload_hash'] as String,
      outcome: row['outcome'] as String,
      decisionRevision: row['decision_revision'] as int,
      resultJson: row['result_json'] as String,
    );
  }

  @override
  Future<void> insertReceipt({
    required SyncCommand command,
    required SyncReceipt receipt,
  }) async {
    await txn.insert('app_sync_receipts', {
      'operation_id': command.operationId,
      'device_id': command.deviceId,
      'actor_user_id': command.actorUserId,
      'payload_hash': command.payloadHash,
      'outcome': receipt.outcome,
      'decision_revision': receipt.decisionRevision,
      'result_json': receipt.resultText,
    });
  }

  @override
  Future<Map<String, Object?>?> readRow(String table, int id) async {
    store.registry.require(table);
    final rows = await txn.query(table, where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return _replicaRow(table, rows.single);
  }

  @override
  Future<int?> readRevision(String table, int id) async {
    final rows = await txn.query(
      'app_sync_row_state',
      columns: ['revision'],
      where: 'table_name = ? AND record_id = ?',
      whereArgs: [table, id],
    );
    if (rows.isEmpty) return null;
    return rows.single['revision'] as int;
  }

  @override
  Future<List<Map<String, Object?>>> listRowsWithout(
    String table,
    Set<String> excluded,
  ) async {
    final defined = store.registry.require(table);
    final columns = [
      for (final column in defined.columns)
        excluded.contains(column.name) ? 'NULL AS ${column.name}' : column.name,
    ];
    final rows = await txn.rawQuery('SELECT ${columns.join(', ')} FROM $table');
    return [for (final row in rows) _replicaRow(table, row)];
  }

  @override
  Future<int> sumBlobBytes(String table, String column) async {
    final defined = store.registry.require(table);
    if (defined[column] == null) throw ArgumentError(column);
    final rows = await txn.rawQuery(
      'SELECT COALESCE(SUM(LENGTH($column)), 0) AS n FROM $table',
    );
    return (rows.first['n'] as num).toInt();
  }

  @override
  Future<List<Map<String, Object?>>> listRows(String table) async {
    store.registry.require(table);
    final rows = await txn.query(table);
    return [for (final row in rows) _replicaRow(table, row)];
  }

  Map<String, Object?> _replicaRow(String table, Map<String, Object?> row) => {
        for (final column in store.registry.require(table).columns)
          column.name: column.isDecimal && row[column.name] is num
              ? (row[column.name] as num).toStringAsFixed(column.scale ?? 2)
              : row[column.name],
      };

  @override
  Future<List<Map<String, Object?>>> listRowStates({int? afterRevision}) async {
    final rows = afterRevision == null
        ? await txn.query('app_sync_row_state')
        : await txn.query(
            'app_sync_row_state',
            where: 'revision > ?',
            whereArgs: [afterRevision],
          );
    return [for (final row in rows) Map<String, Object?>.from(row)];
  }

  @override
  Future<int> insertRow(String table, Map<String, Object?> values) async {
    store.registry.require(table);
    // Match MySQL AUTO_INCREMENT: deleting the largest row must not reuse its
    // identity, which may still be referenced by a durable receipt or tombstone.
    if (values.containsKey('id')) return txn.insert(table, values);
    final rows = await txn.rawQuery(
      'SELECT MAX(id) AS highest FROM ('
      'SELECT id FROM `$table` UNION ALL '
      'SELECT record_id AS id FROM app_sync_row_state WHERE table_name = ?)',
      [table],
    );
    final highest = rows.single['highest'];
    final id = highest is int ? highest + 1 : 1;
    await txn.insert(table, {'id': id, ...values});
    return id;
  }

  @override
  Future<int> updateRow(
      String table, int id, Map<String, Object?> values) async {
    store.registry.require(table);
    if (values.isEmpty) return 1;
    return txn.update(table, values, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> deleteRow(String table, int id) async {
    store.registry.require(table);
    await txn.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> writeRowState({
    required String table,
    required int id,
    required int revision,
    required bool deleted,
  }) async {
    await txn.insert(
        'app_sync_row_state',
        {
          'table_name': table,
          'record_id': id,
          'revision': revision,
          'is_deleted': deleted ? 1 : 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> deleteRowState(String table, int id) async {
    final deleted = await txn.delete('app_sync_row_state',
        where: 'table_name = ? AND record_id = ?', whereArgs: [table, id]);
    if (deleted != 1) {
      throw SyncProtocolException('version_conflict', '待删除的版本索引已变化。');
    }
  }

  @override
  Future<void> setCurrentRevision(int revision) async {
    final updated = await txn.update(
      'app_sync_meta',
      {'current_revision': revision},
      where: 'singleton_id = 1',
    );
    if (updated != 1) {
      throw SyncProtocolException('protocol_error', '没有更新主库版本');
    }
  }
}
