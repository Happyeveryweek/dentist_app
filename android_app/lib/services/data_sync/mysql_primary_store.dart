import 'dart:convert';
import 'dart:typed_data';

import 'package:mysql1/mysql1.dart';

import 'primary_snapshot_reads.dart';
import 'primary_store.dart';
import 'replica_row_codec.dart';
import 'sync_protocol.dart';
import 'sync_table_registry.dart';

/// 真实 MySQL 主库事务。未显式指定隔离库时，调用方不得构造连接。
class MysqlPrimaryStore implements PrimaryStore {
  MysqlPrimaryStore({
    required this.connection,
    required this.registry,
    required this.databaseUuid,
    this.expectedDatabase,
  });

  final MySqlConnection connection;
  final SyncTableRegistry registry;
  final String databaseUuid;

  /// 调用方显式要求的当前库。每次事务开始前核对 SELECT DATABASE()。
  final String? expectedDatabase;

  @override
  Future<T> readCommitted<T>(Future<T> Function(PrimaryTransaction tx) action) {
    return _transaction('READ COMMITTED', action);
  }

  @override
  Future<T> repeatableRead<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    return _transaction('REPEATABLE READ', action);
  }

  Future<T> _transaction<T>(
    String isolation,
    Future<T> Function(PrimaryTransaction tx) action,
  ) async {
    await assertExpectedDatabase(connection, expectedDatabase);
    await connection.query('SET TRANSACTION ISOLATION LEVEL $isolation');
    await connection.query('START TRANSACTION');
    try {
      final result = await action(
        _MysqlTransaction(connection, registry, databaseUuid),
      );
      await connection.query('COMMIT');
      return result;
    } catch (error) {
      try {
        await connection.query('ROLLBACK');
      } catch (_) {
        // 断线后 ROLLBACK 也可能失败，必须保留原提交的异常和未知结果。
      }
      throw _translate(error);
    }
  }
}

class _MysqlTransaction implements PrimaryTransaction, PrimarySnapshotReads {
  _MysqlTransaction(this.connection, this.registry, this.databaseUuid);

  final MySqlConnection connection;
  final SyncTableRegistry registry;
  final String databaseUuid;

  @override
  Future<SyncMeta> lockMeta() async {
    final rows = await connection.query(
      'SELECT database_uuid, protocol_version, schema_version, current_revision '
      'FROM app_sync_meta WHERE singleton_id = 1 FOR UPDATE',
    );
    if (rows.length != 1) {
      throw SyncProtocolException('schema_mismatch', 'app_sync_meta 必须恰好一行');
    }
    final row = rows.first;
    final uuid = row['database_uuid'];
    if (uuid != databaseUuid) {
      throw SyncProtocolException('identity_mismatch', '主库身份不一致');
    }
    return SyncMeta(
      databaseUuid: uuid.toString(),
      protocolVersion: _int(row['protocol_version']),
      schemaVersion: _int(row['schema_version']),
      currentRevision: _int(row['current_revision']),
    );
  }

  @override
  Future<StoredReceipt?> findReceipt(String operationId) async {
    final rows = await connection.query(
      'SELECT operation_id, device_id, actor_user_id, payload_hash, outcome, '
      'decision_revision, result_json FROM app_sync_receipts '
      'WHERE operation_id = ?',
      [operationId],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return StoredReceipt(
      operationId: row['operation_id'].toString(),
      deviceId: row['device_id'].toString(),
      actorUserId: _int(row['actor_user_id']),
      payloadHash: row['payload_hash'].toString(),
      outcome: row['outcome'].toString(),
      decisionRevision: _int(row['decision_revision']),
      resultJson: row['result_json'].toString(),
    );
  }

  @override
  Future<void> insertReceipt({
    required SyncCommand command,
    required SyncReceipt receipt,
  }) async {
    await connection.query(
      'INSERT INTO app_sync_receipts ('
      'operation_id, device_id, actor_user_id, protocol_version, payload_hash, '
      'outcome, decision_revision, result_json, decided_at'
      ') VALUES (?, ?, ?, ?, ?, ?, ?, ?, UTC_TIMESTAMP())',
      [
        command.operationId,
        command.deviceId,
        command.actorUserId,
        command.protocolVersion,
        command.payloadHash,
        receipt.outcome,
        receipt.decisionRevision,
        receipt.resultText,
      ],
    );
  }

  @override
  Future<Map<String, Object?>?> readRow(String table, int id) async {
    final defined = registry.require(table);
    final columns = _selectColumns(defined);
    // mysql1 的二进制读取器不支持历史 LONGTEXT 的 LONG_BLOB 类型。
    // 表名已由 registry 校验，id 为整数；普通查询保留完整文本和图片。
    final rows = await connection.query(
      'SELECT $columns FROM $table WHERE id = $id',
    );
    if (rows.isEmpty) return null;
    return _normalize(defined, rows.first);
  }

  @override
  Future<int?> readRevision(String table, int id) async {
    final rows = await connection.query(
      'SELECT revision FROM app_sync_row_state '
      'WHERE table_name = ? AND record_id = ?',
      [table, id],
    );
    if (rows.isEmpty) return null;
    return _int(rows.first['revision']);
  }

  @override
  Future<List<Map<String, Object?>>> listRowStates({int? afterRevision}) async {
    final rows =
        afterRevision == null
            ? await connection.query(
              'SELECT table_name, record_id, revision, is_deleted FROM app_sync_row_state',
            )
            : await connection.query(
              'SELECT table_name, record_id, revision, is_deleted '
              'FROM app_sync_row_state WHERE revision > ?',
              [afterRevision],
            );
    return [
      for (final row in rows)
        {
          'table_name': row['table_name'].toString(),
          'record_id': _int(row['record_id']),
          'revision': _int(row['revision']),
          'is_deleted': _int(row['is_deleted']),
        },
    ];
  }

  @override
  Future<List<Map<String, Object?>>> listRowsWithout(
    String table,
    Set<String> excluded,
  ) async {
    final defined = registry.require(table);
    final columns = [
      for (final column in defined.columns)
        excluded.contains(column.name)
            ? 'NULL AS `${column.name}`'
            : _selectColumns(
              SyncTable(
                name: defined.name,
                replicationOrder: defined.replicationOrder,
                columns: [column],
                foreignKeys: const [],
                indexes: const [],
              ),
            ),
    ].join(', ');
    final rows = await connection.query('SELECT $columns FROM $table');
    return [for (final row in rows) _normalize(defined, row)];
  }

  @override
  Future<int> sumBlobBytes(String table, String column) async {
    final defined = registry.require(table);
    if (defined[column] == null) throw ArgumentError(column);
    final rows = await connection.query(
      'SELECT COALESCE(SUM(LENGTH(`$column`)), 0) AS n FROM $table',
    );
    final value = rows.first['n'];
    return value is num ? value.toInt() : int.parse('$value');
  }

  @override
  Future<List<Map<String, Object?>>> listRows(String table) async {
    final defined = registry.require(table);
    final columns = _selectColumns(defined);
    final rows = await connection.query('SELECT $columns FROM $table');
    return [for (final row in rows) _normalize(defined, row)];
  }

  String _selectColumns(SyncTable table) => table.columns
      .map(
        (column) =>
            // mysql1 0.20.0 parses NEWDECIMAL as double in both packet readers.
            // Cast at the server to preserve the original decimal digits and NULL.
            const {'text', 'json'}.contains(column.logicalType)
                ? 'CAST(`${column.name}` AS CHAR CHARACTER SET utf8mb4) AS `${column.name}`'
                : (column.isDecimal ||
                    const {
                      'date',
                      'time',
                      'datetime',
                    }.contains(column.logicalType))
                ? 'CAST(`${column.name}` AS CHAR) AS `${column.name}`'
                : '`${column.name}`',
      )
      .join(', ');

  @override
  Future<int> insertRow(String table, Map<String, Object?> values) async {
    final defined = registry.require(table);
    final names = <String>[];
    final args = <Object?>[];
    for (final entry in values.entries) {
      final column = defined[entry.key];
      if (column == null || column.primaryKey) {
        throw SyncProtocolException('validation', '$table.${entry.key} 不能写入');
      }
      names.add(entry.key);
      args.add(entry.value);
    }
    final placeholders = List.filled(names.length, '?').join(', ');
    final result = await connection.query(
      'INSERT INTO $table (${names.join(', ')}) VALUES ($placeholders)',
      args,
    );
    final id = result.insertId;
    if (id == null || id <= 0) {
      throw SyncProtocolException('protocol_error', 'MySQL 没有返回正式 ID');
    }
    return id;
  }

  @override
  Future<int> updateRow(
    String table,
    int id,
    Map<String, Object?> values,
  ) async {
    final defined = registry.require(table);
    if (values.isEmpty) return 1;
    final assignments = <String>[];
    final args = <Object?>[];
    for (final entry in values.entries) {
      if (defined[entry.key] == null) {
        throw SyncProtocolException('validation', '$table.${entry.key} 不是白名单列');
      }
      assignments.add('${entry.key} = ?');
      args.add(entry.value);
    }
    args.add(id);
    final result = await connection.query(
      'UPDATE $table SET ${assignments.join(', ')} WHERE id = ?',
      args,
    );
    return result.affectedRows ?? 0;
  }

  @override
  Future<void> deleteRow(String table, int id) async {
    registry.require(table);
    await connection.query('DELETE FROM $table WHERE id = ?', [id]);
  }

  @override
  Future<void> writeRowState({
    required String table,
    required int id,
    required int revision,
    required bool deleted,
  }) async {
    final updated = await connection.query(
      'UPDATE app_sync_row_state SET revision = ?, is_deleted = ? '
      'WHERE table_name = ? AND record_id = ?',
      [revision, deleted ? 1 : 0, table, id],
    );
    if ((updated.affectedRows ?? 0) == 0) {
      await connection.query(
        'INSERT INTO app_sync_row_state '
        '(table_name, record_id, revision, is_deleted) VALUES (?, ?, ?, ?)',
        [table, id, revision, deleted ? 1 : 0],
      );
    }
  }

  @override
  Future<void> deleteRowState(String table, int id) async {
    final result = await connection.query(
      'DELETE FROM app_sync_row_state WHERE table_name = ? AND record_id = ?',
      [table, id],
    );
    if ((result.affectedRows ?? 0) != 1) {
      throw SyncProtocolException('version_conflict', '待删除的版本索引已变化。');
    }
  }

  @override
  Future<void> setCurrentRevision(int revision) async {
    final result = await connection.query(
      'UPDATE app_sync_meta SET current_revision = ? WHERE singleton_id = 1',
      [revision],
    );
    if ((result.affectedRows ?? 0) != 1) {
      throw SyncProtocolException('protocol_error', '没有更新主库版本');
    }
  }

  Map<String, Object?> _normalize(SyncTable table, ResultRow row) {
    final values = <String, Object?>{};
    for (final column in table.columns) {
      values[column.name] = _value(column, row[column.name]);
    }
    return values;
  }

  Object? _value(SyncColumn column, Object? raw) {
    if (raw == null) return null;
    if (column.isBlob) {
      if (raw is Blob) return Uint8List.fromList(raw.toBytes());
      if (raw is Uint8List) return raw;
      throw SyncProtocolException('schema_mismatch', '${column.name} 不是二进制');
    }
    if (raw is DateTime) return formatDriverDateTime(raw);
    if (raw is Blob) {
      final bytes = Uint8List.fromList(raw.toBytes());
      return utf8Strict(bytes, column.name);
    }
    return raw;
  }
}

String utf8Strict(Uint8List bytes, String column) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw SyncProtocolException('schema_mismatch', '$column 无法按 UTF-8 无损解释');
  }
}

Future<void> assertExpectedDatabase(
  MySqlConnection connection,
  String? expectedDatabase,
) async {
  if (expectedDatabase == null || expectedDatabase.isEmpty) return;
  final rows = await connection.query('SELECT DATABASE() AS current_database');
  final current = rows.isEmpty ? null : rows.first['current_database'];
  if (current?.toString() != expectedDatabase) {
    throw SyncProtocolException(
      'identity_mismatch',
      '当前库不是显式指定的 $expectedDatabase，已停止',
    );
  }
}

int _int(Object? raw) {
  if (raw is int) return raw;
  if (raw is BigInt) return raw.toInt();
  throw SyncProtocolException('protocol_error', '整数字段无法解析');
}

Object _translate(Object error) {
  if (error is MySqlException &&
      (error.errorNumber == 1205 || error.errorNumber == 1213)) {
    return SyncProtocolException('lock_timeout', '锁等待或死锁，将重试同一命令');
  }
  return error;
}
