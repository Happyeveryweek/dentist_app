import 'sync_protocol.dart';

class SyncMeta {
  SyncMeta({
    required this.databaseUuid,
    required this.protocolVersion,
    required this.schemaVersion,
    required this.currentRevision,
  });

  final String databaseUuid;
  final int protocolVersion;
  final int schemaVersion;
  final int currentRevision;
}

class StoredReceipt {
  StoredReceipt({
    required this.operationId,
    required this.deviceId,
    required this.actorUserId,
    required this.payloadHash,
    required this.outcome,
    required this.decisionRevision,
    required this.resultJson,
  });

  final String operationId;
  final String deviceId;
  final int actorUserId;
  final String payloadHash;
  final String outcome;
  final int decisionRevision;
  final String resultJson;
}

class RowChange {
  RowChange({
    required this.table,
    required this.id,
    required this.deleted,
  });

  final String table;
  final int id;
  final bool deleted;
}

class ApplyResult {
  ApplyResult({
    required this.changes,
    required this.idMap,
    this.returnValues = const {},
  });

  final List<RowChange> changes;
  final List<IdMapping> idMap;
  final Map<String, Object?> returnValues;
}

abstract class PrimaryTransaction {
  Future<SyncMeta> lockMeta();

  Future<StoredReceipt?> findReceipt(String operationId);

  Future<void> insertReceipt({
    required SyncCommand command,
    required SyncReceipt receipt,
  });

  Future<Map<String, Object?>?> readRow(String table, int id);

  Future<int?> readRevision(String table, int id);

  Future<List<Map<String, Object?>>> listRows(String table);

  Future<List<Map<String, Object?>>> listRowStates({int? afterRevision});

  Future<int> insertRow(String table, Map<String, Object?> values);

  Future<int> updateRow(String table, int id, Map<String, Object?> values);

  Future<void> deleteRow(String table, int id);

  Future<void> deleteRowState(String table, int id);

  Future<void> writeRowState({
    required String table,
    required int id,
    required int revision,
    required bool deleted,
  });

  Future<void> setCurrentRevision(int revision);
}

abstract class PrimaryStore {
  Future<T> readCommitted<T>(Future<T> Function(PrimaryTransaction tx) action);

  Future<T> repeatableRead<T>(Future<T> Function(PrimaryTransaction tx) action);
}

typedef PhaseHook = Future<void> Function(String phase);
