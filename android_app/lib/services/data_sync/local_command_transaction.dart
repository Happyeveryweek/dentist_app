import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'command_applier.dart';
import 'primary_store.dart';
import 'sync_protocol.dart';
import 'sync_table_registry.dart';
import 'sync_authorization.dart';

/// Apply the same business rules locally without creating server receipts or versions.
Future<void> applyLocalAggregate(
  Transaction txn,
  SyncCommand command,
  SyncTableRegistry registry,
  String deviceId,
  Map<String, int> priorIds,
) async {
  final assigned = Map<String, int>.from(priorIds);
  final creates = <String, List<int>>{};
  void collectRef(String ref) {
    final parsed = RowRef.parse(ref);
    assigned.putIfAbsent(ref, () => parsed.id);
  }

  void collectFields(Map<String, Object?> fields) {
    for (final value in fields.values) {
      if (value is Map && value['ref'] is String) {
        collectRef(value['ref'] as String);
      }
    }
  }

  void collect(String ref, MutationKind mutation, Map<String, Object?> fields) {
    collectRef(ref);
    collectFields(fields);
    if (mutation == MutationKind.create) {
      final parsed = RowRef.parse(ref);
      creates.putIfAbsent(parsed.table, () => []).add(parsed.id);
    }
  }

  if (command.commandType != CommandType.initialDataImport) {
    collect(
      command.payload.rootRef,
      command.payload.mutationKind,
      command.payload.fields,
    );
  } else {
    collectRef(command.payload.rootRef);
  }
  for (final member in command.payload.expectedMembers) {
    collectRef(member);
  }
  for (final children in command.payload.children.values) {
    for (final child in children) {
      collect(child.ref, child.mutationKind, child.fields);
    }
  }
  final transaction = _LocalCommandTransaction(txn, registry, creates);
  final actor = await loadActor(transaction, command.actorUserId);
  final root = RowRef.parse(command.payload.rootRef);
  authorizeCommand(
    actor: actor,
    command: command,
    targetRow:
        command.payload.mutationKind == MutationKind.create
            ? null
            : await transaction.readRow(
              root.table,
              assigned[command.payload.rootRef] ?? root.id,
            ),
  );
  await CommandApplier(registry).apply(
    tx: transaction,
    command: command,
    priorIdMap: assigned,
    readBlob: (hash, length) async {
      final rows = await txn.query(
        'app_local_blobs',
        where: 'blob_sha256 = ? AND byte_length = ?',
        whereArgs: [hash, length],
      );
      return rows.isEmpty ? null : rows.single['bytes'] as Uint8List;
    },
  );
}

class _LocalCommandTransaction implements PrimaryTransaction {
  _LocalCommandTransaction(this.txn, this.registry, this.creates);
  final Transaction txn;
  final SyncTableRegistry registry;
  final Map<String, List<int>> creates;

  Map<String, Object?> _read(String table, Map<String, Object?> row) => {
    for (final column in registry.require(table).columns)
      column.name:
          column.isDecimal && row[column.name] is num
              ? (row[column.name] as num).toStringAsFixed(column.scale ?? 2)
              : row[column.name],
  };
  Map<String, Object?> _write(Map<String, Object?> row) => {
    for (final entry in row.entries)
      entry.key:
          entry.value is bool ? (entry.value == true ? 1 : 0) : entry.value,
  };
  @override
  Future<Map<String, Object?>?> readRow(String table, int id) async {
    registry.require(table);
    final rows = await txn.query(table, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _read(table, rows.single);
  }

  @override
  Future<List<Map<String, Object?>>> listRows(String table) async {
    registry.require(table);
    return [for (final row in await txn.query(table)) _read(table, row)];
  }

  @override
  Future<int> insertRow(String table, Map<String, Object?> values) async {
    registry.require(table);
    final ids = creates[table];
    if (ids == null || ids.isEmpty) {
      throw SyncProtocolException('protocol_error', '缺少已持久分配的临时 ID');
    }
    final id = ids.removeAt(0);
    if (table == 'ai_provider_settings') {
      // 建表前的本机草稿没有服务器版本，允许同账号／设备的新建操作接管。
      final drafts = await txn.query(
        table,
        columns: ['id'],
        where: 'account_user_id = ? AND device_id = ?',
        whereArgs: [values['account_user_id'], values['device_id']],
      );
      for (final draft in drafts) {
        final versions = await txn.query(
          'app_local_row_state',
          where: 'table_name = ? AND record_id = ?',
          whereArgs: [table, draft['id']],
        );
        if (versions.isNotEmpty) {
          throw SyncProtocolException(
            'version_conflict',
            'AI 配置已有主库版本，不能按新增覆盖',
          );
        }
      }
      await txn.insert(table, {
        'id': id,
        ..._write(values),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await txn.insert(table, {'id': id, ..._write(values)});
    }
    return id;
  }

  @override
  Future<int> updateRow(String table, int id, Map<String, Object?> values) {
    registry.require(table);
    if (values.isEmpty) return Future.value(1);
    return txn.update(table, _write(values), where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> deleteRow(String table, int id) async {
    registry.require(table);
    await txn.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  Never _serverOnly() => throw StateError('本地聚合不能创建服务器协议元数据');
  @override
  Future<SyncMeta> lockMeta() async => _serverOnly();
  @override
  Future<StoredReceipt?> findReceipt(String operationId) async => _serverOnly();
  @override
  Future<void> insertReceipt({
    required SyncCommand command,
    required SyncReceipt receipt,
  }) async => _serverOnly();
  @override
  Future<int?> readRevision(String table, int id) async => _serverOnly();
  @override
  Future<List<Map<String, Object?>>> listRowStates({
    int? afterRevision,
  }) async => _serverOnly();
  @override
  Future<void> writeRowState({
    required String table,
    required int id,
    required int revision,
    required bool deleted,
  }) async => _serverOnly();
  @override
  Future<void> setCurrentRevision(int revision) async => _serverOnly();

  @override
  Future<void> deleteRowState(String table, int id) async => _serverOnly();
}
