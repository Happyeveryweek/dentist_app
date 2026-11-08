import 'dart:convert';
import 'dart:typed_data';

import 'command_applier.dart';
import 'primary_store.dart';
import 'sync_authorization.dart';
import 'sync_protocol.dart';

class MysqlCommandExecutor {
  MysqlCommandExecutor({
    required this.store,
    required this.applier,
    required this.databaseUuid,
    this.readBlob = _missingBlob,
    this.priorIdMap = const {},
  });

  final PrimaryStore store;
  final CommandApplier applier;
  final String databaseUuid;
  final BlobLookup readBlob;
  final Map<String, int> priorIdMap;

  Future<SyncReceipt> execute(
    SyncCommand command, {
    PhaseHook? onPhase,
  }) async {
    _requireSameDatabase(command);
    return _withLockRetry(
      () => store.readCommitted(
        (tx) => _executeLocked(tx, command, onPhase),
      ),
    );
  }

  /// 只核对原操作回执，不执行或取消业务命令。
  Future<SyncReceipt?> findReceipt(SyncCommand command) async {
    _requireSameDatabase(command);
    return store.readCommitted((tx) async {
      await _lock(tx, null);
      final existing = await tx.findReceipt(command.operationId);
      if (existing == null) return null;
      _requireSameReceipt(existing, command);
      return _receiptFromStored(existing);
    });
  }

  Future<SyncReceipt> fence(
    SyncCommand command, {
    required int auditActorId,
    PhaseHook? onPhase,
  }) async {
    _requireSameDatabase(command);
    return _withLockRetry(
      () => store.readCommitted(
        (tx) => _fenceLocked(tx, command, auditActorId, onPhase),
      ),
    );
  }

  Future<SyncReceipt> _executeLocked(
    PrimaryTransaction tx,
    SyncCommand command,
    PhaseHook? onPhase,
  ) async {
    final meta = await _lock(tx, onPhase);
    final existing = await tx.findReceipt(command.operationId);
    if (existing != null) {
      _requireSameReceipt(existing, command);
      return _receiptFromStored(existing);
    }
    final actor = await loadActor(tx, command.actorUserId);
    Map<String, Object?>? target;
    if (command.payload.rootRef.startsWith('server:')) {
      final ref = RowRef.parse(command.payload.rootRef);
      target = await tx.readRow(ref.table, ref.id);
    }
    authorizeCommand(actor: actor, command: command, targetRow: target);
    await _checkExpectedVersions(tx, command);
    final applied = await applier.apply(
      tx: tx,
      command: command,
      readBlob: readBlob,
      priorIdMap: priorIdMap,
    );
    if (onPhase != null) await onPhase('after_apply');
    final revision = meta.currentRevision + 1;
    if (revision <= meta.currentRevision) {
      throw SyncProtocolException('protocol_error', '版本号溢出');
    }
    for (final change in applied.changes) {
      await tx.writeRowState(
        table: change.table,
        id: change.id,
        revision: revision,
        deleted: change.deleted,
      );
    }
    await tx.setCurrentRevision(revision);
    final receipt = SyncReceipt.committed(
      operationId: command.operationId,
      deviceId: command.deviceId,
      actorUserId: command.actorUserId,
      payloadHash: command.payloadHash,
      decisionRevision: revision,
      idMap: applied.idMap,
      changedRows: [
        for (final change in applied.changes)
          ChangedRow(
            tableName: change.table,
            recordId: change.id,
            revision: revision,
            isDeleted: change.deleted,
          ),
      ],
      returnValues: applied.returnValues,
    );
    if (onPhase != null) await onPhase('before_receipt');
    await tx.insertReceipt(command: command, receipt: receipt);
    return receipt;
  }

  Future<SyncReceipt> _fenceLocked(
    PrimaryTransaction tx,
    SyncCommand command,
    int auditActorId,
    PhaseHook? onPhase,
  ) async {
    final meta = await _lock(tx, onPhase);
    final actor = await loadActor(tx, auditActorId);
    final sameUser = auditActorId == command.actorUserId;
    if (!sameUser && !actor.isAdmin) {
      throw SyncProtocolException('permission_denied', '不能终结其他用户的操作');
    }
    final existing = await tx.findReceipt(command.operationId);
    if (existing != null) {
      _requireSameReceipt(existing, command);
      return _receiptFromStored(existing);
    }
    final receipt = SyncReceipt.cancelled(
      operationId: command.operationId,
      deviceId: command.deviceId,
      actorUserId: command.actorUserId,
      payloadHash: command.payloadHash,
      decisionRevision: meta.currentRevision,
    );
    await tx.insertReceipt(command: command, receipt: receipt);
    return receipt;
  }

  Future<SyncMeta> _lock(PrimaryTransaction tx, PhaseHook? onPhase) async {
    final meta = await tx.lockMeta();
    if (meta.databaseUuid != databaseUuid) {
      throw SyncProtocolException('identity_mismatch', '数据库身份不一致');
    }
    if (meta.protocolVersion != protocolVersion ||
        meta.schemaVersion != schemaVersion) {
      throw SyncProtocolException('schema_mismatch', '主库协议或结构版本不符');
    }
    if (meta.currentRevision < 0) {
      throw SyncProtocolException('protocol_error', '版本号无效');
    }
    if (onPhase != null) await onPhase('after_lock');
    return meta;
  }

  Future<void> _checkExpectedVersions(
    PrimaryTransaction tx,
    SyncCommand command,
  ) async {
    final payload = command.payload;
    if (payload.mutationKind != MutationKind.create &&
        (payload.rootRef.isEmpty ||
            !payload.expectedRows.containsKey(payload.rootRef))) {
      throw SyncProtocolException('validation', '缺少根行编辑基准，不能改用当前最新版本');
    }
    for (final children in payload.children.values) {
      for (final child in children) {
        if (child.mutationKind != MutationKind.create &&
            !payload.expectedRows.containsKey(child.ref)) {
          throw SyncProtocolException('validation', '缺少子行编辑基准');
        }
      }
    }
    for (final entry in command.payload.expectedRows.entries) {
      final ref = RowRef.parse(entry.key);
      final id = ref.server ? ref.id : priorIdMap[entry.key];
      if (id == null) {
        throw SyncProtocolException('dependency_blocked', '基准行引用尚未映射');
      }
      final expected = await _resolveExpected(tx, entry.value, ref.table, id);
      final current = await tx.readRevision(ref.table, id);
      if (expected == 0) {
        if (current != null) {
          throw SyncProtocolException('version_conflict', '新行基准已被占用');
        }
        continue;
      }
      if (current != expected) {
        throw SyncProtocolException('version_conflict', '行版本与编辑基准不一致');
      }
    }
  }

  Future<int> _resolveExpected(
    PrimaryTransaction tx,
    ExpectedVersion version,
    String table,
    int id,
  ) async {
    final revision = version.revision;
    if (revision != null) return revision;
    final operationId = version.operationId;
    if (operationId == null) {
      throw SyncProtocolException('protocol_error', '缺少基准版本');
    }
    final receipt = await tx.findReceipt(operationId);
    if (receipt == null || receipt.outcome != 'committed') {
      throw SyncProtocolException('dependency_blocked', '前序操作尚无提交回执');
    }
    final decoded = jsonDecode(receipt.resultJson);
    if (decoded is! Map || decoded['changed_rows'] is! List) {
      throw SyncProtocolException('protocol_error', '前序回执无法解析');
    }
    for (final row in decoded['changed_rows'] as List) {
      if (row is Map && row['table_name'] == table && row['record_id'] == id) {
        final value = row['revision'];
        if (value is int) return value;
      }
    }
    throw SyncProtocolException('dependency_blocked', '前序回执没有该行版本');
  }

  void _requireSameDatabase(SyncCommand command) {
    if (command.databaseUuid != databaseUuid || command.protocolVersion != 1) {
      throw SyncProtocolException('identity_mismatch', '命令不属于当前主库');
    }
  }

  void _requireSameReceipt(StoredReceipt existing, SyncCommand command) {
    if (existing.deviceId != command.deviceId ||
        existing.actorUserId != command.actorUserId ||
        existing.payloadHash != command.payloadHash) {
      throw SyncProtocolException('protocol_error', '同一操作编号的内容或身份不一致');
    }
    if (!receiptOutcomes.contains(existing.outcome)) {
      throw SyncProtocolException('protocol_error', '回执结果非法');
    }
  }

  SyncReceipt _receiptFromStored(StoredReceipt stored) {
    final decoded = jsonDecode(stored.resultJson);
    if (decoded is! Map) {
      throw SyncProtocolException('protocol_error', '回执正文无效');
    }
    if (stored.outcome == 'cancelled') {
      return SyncReceipt.cancelled(
        operationId: stored.operationId,
        deviceId: stored.deviceId,
        actorUserId: stored.actorUserId,
        payloadHash: stored.payloadHash,
        decisionRevision: stored.decisionRevision,
      );
    }
    final idMap = <IdMapping>[];
    final rawMap = decoded['id_map'];
    if (rawMap is List) {
      for (final item in rawMap) {
        if (item is Map &&
            item['local_ref'] is String &&
            item['server_id'] is int) {
          idMap.add(
            IdMapping(
              localRef: item['local_ref'] as String,
              serverId: item['server_id'] as int,
            ),
          );
        }
      }
    }
    final changed = <ChangedRow>[];
    final rawChanged = decoded['changed_rows'];
    if (rawChanged is List) {
      for (final item in rawChanged) {
        if (item is! Map) continue;
        changed.add(
          ChangedRow(
            tableName: item['table_name'] as String,
            recordId: item['record_id'] as int,
            revision: item['revision'] as int,
            isDeleted: item['is_deleted'] == 1,
          ),
        );
      }
    }
    final returns = decoded['return_values'];
    return SyncReceipt.committed(
      operationId: stored.operationId,
      deviceId: stored.deviceId,
      actorUserId: stored.actorUserId,
      payloadHash: stored.payloadHash,
      decisionRevision: stored.decisionRevision,
      idMap: idMap,
      changedRows: changed,
      returnValues: returns is Map<String, Object?>
          ? returns
          : <String, Object?>{
              if (returns is Map)
                for (final entry in returns.entries)
                  '${entry.key}': entry.value,
            },
    );
  }

  Future<T> _withLockRetry<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on SyncProtocolException catch (error) {
      if (error.code != 'lock_timeout') rethrow;
      return action();
    }
  }
}

Future<Uint8List?> _missingBlob(String sha256, int length) async {
  throw SyncProtocolException('validation', '没有可用的二进制仓库');
}
