import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'sync_protocol.dart';
import 'sync_table_registry.dart';

class LocalOutboxStore {
  LocalOutboxStore(this.database, this.registry);

  final Database database;
  final SyncTableRegistry registry;

  Future<int> allocateTemporaryId(String table) {
    return database.transaction((txn) async {
      final rows = await txn.query(
        'app_local_id_allocators',
        where: 'table_name = ?',
        whereArgs: [table],
      );
      final next = rows.isEmpty ? -1 : rows.single['next_temporary_id'] as int;
      if (next >= 0) {
        throw SyncProtocolException('protocol_error', '临时 ID 分配器已损坏');
      }
      if (rows.isEmpty) {
        await txn.insert('app_local_id_allocators', {
          'table_name': table,
          'next_temporary_id': next - 1,
        });
      } else {
        await txn.update(
          'app_local_id_allocators',
          {'next_temporary_id': next - 1},
          where: 'table_name = ?',
          whereArgs: [table],
        );
      }
      return next;
    });
  }

  Future<void> saveBlob(Uint8List bytes) async {
    final hash = sha256Hex(bytes);
    await database.insert(
        'app_local_blobs',
        {
          'blob_sha256': hash,
          'byte_length': bytes.length,
          'bytes': bytes,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore);
    final stored = await database.query(
      'app_local_blobs',
      where: 'blob_sha256 = ?',
      whereArgs: [hash],
    );
    final length = stored.single['byte_length'];
    if (length != bytes.length) {
      throw SyncProtocolException('validation', '二进制长度与已保存内容不一致');
    }
  }

  Future<void> remapTemporaryId({
    required String table,
    required int temporaryId,
    required int serverId,
    required String operationId,
    Transaction? txn,
  }) async {
    if (temporaryId >= 0 || serverId <= 0) {
      throw SyncProtocolException('protocol_error', 'ID 映射方向错误');
    }
    if (txn != null) {
      await _remap(txn, table, temporaryId, serverId, operationId);
      return;
    }
    await database.transaction((txn) async {
      await _remap(txn, table, temporaryId, serverId, operationId);
    });
  }

  Future<void> _remap(
    Transaction txn,
    String table,
    int temporaryId,
    int serverId,
    String operationId,
  ) async {
    await txn.execute('PRAGMA defer_foreign_keys = ON');
    final existing = await txn.query(
      table,
      where: 'id = ?',
      whereArgs: [serverId],
    );
    if (existing.isNotEmpty) {
      throw SyncProtocolException('version_conflict', '正式 ID 在缓存中已有其他行');
    }
    for (final candidate in registry.tables) {
      for (final column in candidate.columns) {
        final reference = column.references;
        if (reference == null || !reference.startsWith('$table.')) continue;
        await txn.update(
          candidate.name,
          {column.name: serverId},
          where: '${column.name} = ?',
          whereArgs: [temporaryId],
        );
      }
    }
    final updated = await txn.update(
      table,
      {'id': serverId},
      where: 'id = ?',
      whereArgs: [temporaryId],
    );
    if (updated != 1) {
      throw SyncProtocolException('protocol_error', '临时主键不存在，映射已停止');
    }
    await txn.update(
      'app_local_row_state',
      {'record_id': serverId},
      where: 'table_name = ? AND record_id = ?',
      whereArgs: [table, temporaryId],
    );
    final violations = await txn.rawQuery('PRAGMA foreign_key_check');
    if (violations.isNotEmpty) {
      throw SyncProtocolException('protocol_error', '映射后外键检查失败');
    }
    await txn.insert('app_local_id_map', {
      'table_name': table,
      'temporary_id': temporaryId,
      'server_id': serverId,
      'create_operation_id': operationId,
    });
  }

  Future<void> saveEditContext(Map<String, Object?> values) async {
    await database.insert('app_local_edit_contexts', values);
  }

  Future<void> insertOutbox(Map<String, Object?> values) async {
    final status = values['status'];
    if (status is! String || !outboxStatuses.contains(status)) {
      throw SyncProtocolException('protocol_error', '队列状态非法');
    }
    await database.insert('app_local_outbox', values);
  }

  Future<Map<String, Object?>?> unfinishedRepair() async {
    final rows = await database.query(
      'app_local_repairs',
      where: "phase != 'completed'",
    );
    if (rows.length > 1) {
      throw SyncProtocolException('protocol_error', '存在多个未完成恢复会话');
    }
    if (rows.isEmpty) return null;
    return rows.single;
  }

  Future<void> saveRepair(Map<String, Object?> values) async {
    final phase = values['phase'];
    final action = values['action'];
    if (phase is! String || !repairPhases.contains(phase)) {
      throw SyncProtocolException('protocol_error', '恢复阶段非法');
    }
    if (action is! String || !repairActions.contains(action)) {
      throw SyncProtocolException('protocol_error', '恢复动作非法');
    }
    final current = await unfinishedRepair();
    if (current != null && current['repair_id'] != values['repair_id']) {
      throw SyncProtocolException('protocol_error', '已有未完成恢复会话');
    }
    await database.insert(
      'app_local_repairs',
      values,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

Future<void> backupSqliteConsistently(
    Database database, String destination) async {
  if (destination.contains("'") || destination.contains('\u0000')) {
    throw SyncProtocolException('protocol_error', '备份路径不能包含引号');
  }
  final escaped = destination.replaceAll("'", "''");
  await database.execute("VACUUM INTO '$escaped'");
}

String encodeJson(Object? value) => jsonEncode(value);
