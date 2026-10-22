import 'dart:async';

import 'primary_store.dart';
import 'sync_protocol.dart';

/// 确定性事务夹具，用来测试执行器的锁、回执和回滚。
/// 它不是 MySQL，不能当作隔离集成通过的证据。
class MemoryPrimaryStore implements PrimaryStore {
  MemoryPrimaryStore({required this.databaseUuid});

  final String databaseUuid;
  int protocol = protocolVersion;
  int schema = schemaVersion;
  int currentRevision = 1;
  final Map<String, Map<int, Map<String, Object?>>> rows = {};
  final Map<String, Map<int, _Revision>> _revisions = {};
  final Map<String, StoredReceipt> receipts = {};
  final Map<String, int> sequences = {};
  Future<void> _queue = Future<void>.value();

  void putRow(
    String table,
    int id,
    Map<String, Object?> values, {
    int revision = 1,
  }) {
    rows.putIfAbsent(table, () => {})[id] = Map<String, Object?>.from(values)
      ..['id'] = id;
    _revisions.putIfAbsent(table, () => {})[id] = _Revision(revision, false);
    final sequence = sequences[table] ?? 0;
    if (id > sequence) sequences[table] = id;
  }

  @override
  Future<T> readCommitted<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    return _serialized(() async {
      final tx = _MemoryTransaction(this, _snapshot());
      try {
        final result = await action(tx);
        _commit(tx.draft);
        return result;
      } catch (error) {
        rethrow;
      }
    });
  }

  @override
  Future<T> repeatableRead<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    return _serialized(() async {
      final tx = _MemoryTransaction(this, _snapshot(), readOnly: true);
      return action(tx);
    });
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final done = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        done.complete(await action());
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    });
    return done.future;
  }

  _Snapshot _snapshot() => _Snapshot(
        currentRevision: currentRevision,
        rows: {
          for (final entry in rows.entries)
            entry.key: {
              for (final row in entry.value.entries)
                row.key: Map<String, Object?>.from(row.value),
            },
        },
        revisions: {
          for (final entry in _revisions.entries)
            entry.key: Map<int, _Revision>.from(entry.value),
        },
        receipts: Map<String, StoredReceipt>.from(receipts),
        sequences: Map<String, int>.from(sequences),
      );

  void _commit(_Snapshot draft) {
    currentRevision = draft.currentRevision;
    rows
      ..clear()
      ..addAll(draft.rows);
    _revisions
      ..clear()
      ..addAll(draft.revisions);
    receipts
      ..clear()
      ..addAll(draft.receipts);
    sequences
      ..clear()
      ..addAll(draft.sequences);
  }
}

class _Revision {
  _Revision(this.revision, this.deleted);

  final int revision;
  final bool deleted;
}

class _Snapshot {
  _Snapshot({
    required this.currentRevision,
    required this.rows,
    required this.revisions,
    required this.receipts,
    required this.sequences,
  });

  int currentRevision;
  final Map<String, Map<int, Map<String, Object?>>> rows;
  final Map<String, Map<int, _Revision>> revisions;
  final Map<String, StoredReceipt> receipts;
  final Map<String, int> sequences;
}

class _MemoryTransaction implements PrimaryTransaction {
  _MemoryTransaction(this.store, this.draft, {this.readOnly = false});

  final MemoryPrimaryStore store;
  final _Snapshot draft;
  final bool readOnly;

  @override
  Future<SyncMeta> lockMeta() async {
    return SyncMeta(
      databaseUuid: store.databaseUuid,
      protocolVersion: store.protocol,
      schemaVersion: store.schema,
      currentRevision: draft.currentRevision,
    );
  }

  @override
  Future<StoredReceipt?> findReceipt(String operationId) async {
    return draft.receipts[operationId];
  }

  @override
  Future<void> insertReceipt({
    required SyncCommand command,
    required SyncReceipt receipt,
  }) async {
    _write();
    if (draft.receipts.containsKey(command.operationId)) {
      throw SyncProtocolException('protocol_error', '回执已存在');
    }
    draft.receipts[command.operationId] = StoredReceipt(
      operationId: command.operationId,
      deviceId: command.deviceId,
      actorUserId: command.actorUserId,
      payloadHash: command.payloadHash,
      outcome: receipt.outcome,
      decisionRevision: receipt.decisionRevision,
      resultJson: receipt.resultText,
    );
  }

  @override
  Future<Map<String, Object?>?> readRow(String table, int id) async {
    final state = draft.revisions[table]?[id];
    if (state != null && state.deleted) return null;
    final row = draft.rows[table]?[id];
    if (row == null) return null;
    return Map<String, Object?>.from(row);
  }

  @override
  Future<int?> readRevision(String table, int id) async {
    return draft.revisions[table]?[id]?.revision;
  }

  @override
  Future<List<Map<String, Object?>>> listRowStates({int? afterRevision}) async {
    final result = <Map<String, Object?>>[];
    for (final table in draft.revisions.entries) {
      for (final row in table.value.entries) {
        if (afterRevision != null && row.value.revision <= afterRevision) {
          continue;
        }
        result.add({
          'table_name': table.key,
          'record_id': row.key,
          'revision': row.value.revision,
          'is_deleted': row.value.deleted ? 1 : 0,
        });
      }
    }
    return result;
  }

  @override
  Future<List<Map<String, Object?>>> listRows(String table) async {
    final tableRows = draft.rows[table] ?? {};
    return [
      for (final entry in tableRows.entries)
        if (draft.revisions[table]?[entry.key]?.deleted != true)
          Map<String, Object?>.from(entry.value),
    ];
  }

  @override
  Future<int> insertRow(String table, Map<String, Object?> values) async {
    _write();
    final next = (draft.sequences[table] ?? 0) + 1;
    draft.sequences[table] = next;
    draft.rows.putIfAbsent(table, () => {})[next] = {
      ...values,
      'id': next,
    };
    return next;
  }

  @override
  Future<int> updateRow(
    String table,
    int id,
    Map<String, Object?> values,
  ) async {
    _write();
    final row = draft.rows[table]?[id];
    if (row == null || draft.revisions[table]?[id]?.deleted == true) return 0;
    row.addAll(values);
    row['id'] = id;
    return 1;
  }

  @override
  Future<void> deleteRow(String table, int id) async {
    _write();
    draft.rows[table]?.remove(id);
    draft.revisions.putIfAbsent(table, () => {})[id] = _Revision(
      draft.revisions[table]?[id]?.revision ?? 0,
      true,
    );
  }

  @override
  Future<void> writeRowState({
    required String table,
    required int id,
    required int revision,
    required bool deleted,
  }) async {
    _write();
    draft.revisions.putIfAbsent(table, () => {})[id] =
        _Revision(revision, deleted);
  }

  @override
  Future<void> deleteRowState(String table, int id) async {
    _write();
    if (draft.revisions[table]?.remove(id) == null) {
      throw SyncProtocolException('version_conflict', '待删除的版本索引已变化。');
    }
  }

  @override
  Future<void> setCurrentRevision(int revision) async {
    _write();
    draft.currentRevision = revision;
  }

  void _write() {
    if (readOnly) {
      throw SyncProtocolException('protocol_error', '只读快照不能写入');
    }
  }
}
