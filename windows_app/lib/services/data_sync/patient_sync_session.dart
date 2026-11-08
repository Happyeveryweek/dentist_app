import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../../utils/datetime_formatter.dart';

import 'package:sqflite/sqflite.dart';

import 'command_applier.dart';
import 'replica_row_codec.dart';
import 'local_outbox_store.dart';
import 'mysql_command_executor.dart';
import 'mysql_primary_store.dart';
import 'mysql_replica_initializer.dart';
import 'primary_snapshot_reads.dart';
import 'primary_store.dart';
import 'reconnecting_primary_store.dart';
import 'sqlite_primary_store.dart';
import 'sync_protocol.dart';
import 'sync_authorization.dart';
import 'snapshot_budget_settings.dart';
import 'sync_runtime.dart';
import 'sync_table_registry.dart';
import 'local_command_transaction.dart';

part 'aggregate_sync_session.dart';
part 'online_write_policy.dart';
part 'sync_maintenance_session.dart';
part 'sync_conflict_resolution.dart';
part 'sync_missing_rows.dart';

/// 已绑定缓存上的患者读写会话。
/// 回执只记录终态，不推进 last_pulled_revision。游标只在增量收敛时更新。
class PatientSyncSession implements SyncSession {
  /// 启动只准备数据副本，操作人由应用登录绑定；此值不能用于业务写入。
  static const unboundActorUserId = 0;

  PatientSyncSession({
    required this.store,
    required this.cache,
    required this.databaseUuid,
    required this.deviceId,
    required this.actorUserId,
    required this.registry,
    required this.reconnectSeconds,
    this.offline = false,
  });

  final PrimaryStore store;
  final Database cache;
  @override
  final String databaseUuid;
  final String deviceId;
  int actorUserId;
  final SyncTableRegistry registry;
  int reconnectSeconds;
  bool _authenticationMismatch = false;
  void changeReconnectInterval(int seconds) {
    if (!reconnectIntervalSeconds.contains(seconds)) {
      throw SyncProtocolException('validation', '非法重连周期');
    }
    reconnectSeconds = seconds;
    final coordinator = SyncRuntime.instance.coordinator;
    coordinator.reconnectSeconds = seconds;
    if (offline) {
      coordinator.reconnectProbe = probe;
      coordinator.setReconnectInterval(seconds, persistedKnown: true);
    }
    _notifyStateChanged();
  }

  final Map<String, int> priorIds = <String, int>{};
  final Map<int, int> baselines = <int, int>{};
  late final MysqlCommandExecutor executor = MysqlCommandExecutor(
    store: store,
    applier: CommandApplier(registry),
    databaseUuid: databaseUuid,
    priorIdMap: priorIds,
    readBlob: _readStoredBlob,
  );

  Future<Uint8List?> _readStoredBlob(String hash, int length) async {
    final rows = await cache.query('app_local_blobs',
        where: 'blob_sha256 = ? AND byte_length = ?',
        whereArgs: [hash, length]);
    return rows.isEmpty ? null : rows.single['bytes'] as Uint8List;
  }

  bool offline;
  int? _emergencyActorUserId;
  int _emergencyPendingCount = 0;
  bool _replicaRefreshPending = false;
  final Set<String> _confirmedPendingOperations = {};
  bool get emergencyOfflineEnabled =>
      !_closed && _emergencyActorUserId == actorUserId && _authenticated;
  int get emergencyPendingCount => _emergencyPendingCount;
  bool get replicaRefreshPending => _replicaRefreshPending;
  Future<void> checkEmergencyAvailable() => _checkEmergencyAvailable();
  Future<void> enableEmergencyOffline() => _enableEmergencyOffline();
  void disableEmergencyOffline() => _disableEmergencyOffline();
  void revokeWriteAuthentication() => _revokeWriteAuthentication();
  bool _closed = false;
  bool _authenticated = false;
  Future<void>? _probePending;
  bool snapshotComplete = false;
  bool repairPending = false;
  String? blockedMessage;

  /// 冲突搁置中的本机任务条数（不阻止其他同步和写入）；顶部红色横幅据此提示。
  int openConflicts = 0;
  String? degradedNotice;
  void Function(int from, int to)? onPatientIdRemapped;
  void Function(int from, int to)? onAppointmentIdRemapped;
  void Function()? onStateChanged;
  final Set<void Function()> _stateListeners = {};
  void addStateListener(void Function() listener) =>
      _stateListeners.add(listener);
  void removeStateListener(void Function() listener) =>
      _stateListeners.remove(listener);
  void _notifyStateChanged() {
    onStateChanged?.call();
    for (final listener in List<void Function()>.from(_stateListeners)) {
      listener();
    }
  }

  bool get readyForRead => snapshotComplete;
  bool get authenticatedForMaintenance =>
      _authenticated && !_authenticationMismatch;

  Future<ReplicaInitializationResult> initializeReplica(
          {required bool confirmed}) =>
      const MysqlReplicaInitializer().initialize(this, confirmed: confirmed);

  Future<void> downloadPrimarySnapshot() =>
      SyncRuntime.instance.enqueue(() async {
        if (!authenticatedForMaintenance) {
          throw SyncProtocolException('permission_denied', '请先登录当前主库账号');
        }
        await restoreLocalState();
        if (repairPending) {
          throw SyncProtocolException('not_ready', '请先完成未结束的同步恢复');
        }
        try {
          await _checkPrimaryConnection();
          await _publishSnapshot(replaceSettledReplica: true);
        } catch (error) {
          if (isSyncConnectionFailure(error)) {
            markOffline('下载时主库连接不可用，原本地副本已保留');
          }
          rethrow;
        }
        offline = false;
        degradedNotice = null;
        blockedMessage = null;
        SyncRuntime.instance.coordinator.stopReconnect();
        _notifyStateChanged();
      });

  Future<void> publishInitialSnapshot({String? repairId}) =>
      _publishSnapshot(repairId: repairId);

  /// 设置页主动核对主库索引和业务 ID，不向主库提交业务写入。
  Future<void> inspectMissingRows() => _inspectMissingRows();

  /// 主库未建表，或既无配置行也无版本登记时，保留本机密文。
  Future<Set<String>> _snapshotTablesKeptLocal() async {
    const name = 'ai_provider_settings';
    if (!registry.byName.containsKey(name)) return {};
    try {
      final keepLocal = await store.readCommitted((tx) async {
        final rows = await tx.listRows(name);
        if (rows.isNotEmpty) return false;
        final states = await tx.listRowStates();
        return !states.any((state) => state['table_name'] == name);
      });
      if (keepLocal) return {name};
      return {};
    } catch (error) {
      if (isMissingTableError(error, name)) return {name};
      rethrow;
    }
  }

  Future<void> _publishSnapshot({
    String? repairId,
    bool replaceSettledReplica = false,
  }) async {
    if (snapshotComplete && repairId == null && !replaceSettledReplica) return;
    if (repairId != null) {
      final repairs = await cache.query('app_local_repairs',
          where: 'repair_id = ? AND phase = ?',
          whereArgs: [repairId, 'refreshing']);
      if (!repairPending || repairs.length != 1) {
        throw SyncProtocolException('not_ready', '没有可恢复的已终结批次');
      }
    }
    final pending = await cache.query(
      'app_local_outbox',
      where: activeOutboxWhere,
      limit: 1,
    );
    if (pending.isNotEmpty) {
      throw SyncProtocolException(
        'not_ready',
        '本地有待回传或冲突任务，请先同步处理，不能重新下载覆盖',
      );
    }
    final keptLocal = await _snapshotTablesKeptLocal();
    final budget = SnapshotBudgetSettings.currentBytes;
    var originalBytes = 0;
    final bundle = await store.repeatableRead((tx) async {
      final meta = await tx.lockMeta();
      if (meta.databaseUuid != databaseUuid ||
          meta.protocolVersion != protocolVersion ||
          meta.schemaVersion != schemaVersion) {
        throw SyncProtocolException('schema_mismatch', '主库协议身份不符，不能发布缓存');
      }
      final states = await tx.listRowStates();
      final tables = <String, List<Map<String, Object?>>>{};
      for (final table in registry.replicationOrder) {
        if (keptLocal.contains(table.name)) continue;
        if (table.name == _imageTable) {
          // 原图不随快照传输，先只取缩略图等字段；原图总量单独统计。
          tables[table.name] =
              await tx.listRowsExcluding(table.name, const {'image_data'});
          originalBytes = await tx.blobBytes(table.name, 'image_data');
        } else {
          tables[table.name] = await tx.listRows(table.name);
        }
      }
      return (
        revision: meta.currentRevision,
        tables: tables,
        states: states,
      );
    });
    final revisionOf = <String, int>{};
    final deleted = <Map<String, Object?>>[];
    final missing = <MissingSyncRow>[];
    final present = {
      for (final entry in bundle.tables.entries)
        for (final row in entry.value) '${entry.key}:${row['id']}'
    };
    for (final state in bundle.states) {
      final table = state['table_name'];
      final id = state['record_id'];
      final revision = state['revision'];
      if (table is! String || id is! int || revision is! int) {
        throw SyncProtocolException('schema_mismatch', '行版本字段无效');
      }
      revisionOf['$table:$id'] = revision;
      registry.require(table);
      if (state['is_deleted'] == 0 &&
          !keptLocal.contains(table) &&
          !present.contains('$table:$id')) {
        missing.add(MissingSyncRow.fromState(state));
      }
      if (state['is_deleted'] == 1) deleted.add(state);
    }
    for (final table in registry.replicationOrder) {
      if (keptLocal.contains(table.name)) continue;
      for (final row in bundle.tables[table.name] ?? const []) {
        final id = row['id'];
        if (id is! int || !revisionOf.containsKey('${table.name}:$id')) {
          throw SyncProtocolException('schema_mismatch',
              '${table.name} 业务行 ID=$id 存在，但同步版本索引缺失，无法完成快照；请由管理员补齐该记录的版本登记后重试',
              details: {'table': table.name, 'record_id': id});
        }
      }
    }
    final codec = ReplicaRowCodec(registry);
    final encodedTables = <String, List<EncodedReplicaRow>>{};
    var collectedBytes = 0;
    for (final table in registry.replicationOrder) {
      if (keptLocal.contains(table.name)) continue;
      final encodedRows = <EncodedReplicaRow>[];
      for (final row in bundle.tables[table.name] ?? const []) {
        final encoded = codec.encode(tableName: table.name, driverRow: row);
        collectedBytes += encoded.byteLength;
        if (collectedBytes > budget) {
          throw SyncProtocolException(
            'not_ready',
            '本次快照（不含原图）超过数据预算 ${SnapshotBudgetSettings.current.label}，已保留未发布缓存',
          );
        }
        encodedRows.add(encoded);
      }
      encodedTables[table.name] = encodedRows;
    }
    await cache.transaction((txn) async {
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      final preservedState = <Map<String, Object?>>[];
      for (final name in keptLocal) {
        preservedState.addAll(
          await txn.query(
            'app_local_row_state',
            where: 'table_name = ?',
            whereArgs: [name],
          ),
        );
      }
      for (final table in registry.replicationOrder) {
        if (keptLocal.contains(table.name)) continue;
        await txn.delete(table.name);
      }
      await txn.delete('app_local_row_state');
      for (final row in missing) {
        await txn.insert('app_local_row_state', row.state,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final state in preservedState) {
        await txn.insert('app_local_row_state', state);
      }
      for (final table in registry.replicationOrder) {
        for (final encoded in encodedTables[table.name] ?? const []) {
          final id = encoded.values['id'] as int;
          await txn.insert(table.name, _sqliteRow(encoded.values));
          await txn.insert('app_local_row_state', {
            'table_name': table.name,
            'record_id': id,
            'revision': revisionOf['${table.name}:$id'],
            'is_deleted': 0,
          });
        }
      }
      for (final state in deleted) {
        if (keptLocal.contains(state['table_name'])) continue;
        await txn.insert(
            'app_local_row_state',
            {
              'table_name': state['table_name'],
              'record_id': state['record_id'],
              'revision': state['revision'],
              'is_deleted': 1,
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (repairId != null) {
        final repair = (await txn.query('app_local_repairs',
                where: 'repair_id = ?', whereArgs: [repairId]))
            .single;
        await txn.update(
            'app_local_repairs',
            {
              'phase':
                  repair['action'] == 'discard' ? 'completed' : 'rebuilding',
              'snapshot_revision': bundle.revision,
              'updated_at': _stamp,
            },
            where: 'repair_id = ?',
            whereArgs: [repairId]);
        if (repair['action'] == 'discard') {
          await txn.update('app_local_conflicts', {'resolution': 'discarded'},
              where: 'resolution IS NULL');
        }
      }
      await txn.insert(
          'app_local_sync_state',
          {
            'database_uuid': databaseUuid,
            'device_id': deviceId,
            'protocol_version': protocolVersion,
            'schema_version': schemaVersion,
            'last_pulled_revision': bundle.revision,
            'snapshot_complete': 1,
            'last_success_at': null,
            'generation': 1,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
    snapshotComplete = true;
    lastSnapshotIncludedOriginals = originalBytes > 0 &&
        !keptLocal.contains(_imageTable) &&
        collectedBytes + originalBytes <= budget;
    if (lastSnapshotIncludedOriginals) await backfillOriginals();
  }

  /// 最近一次完整快照是否在预算内（原图已随快照写入缓存）。
  bool lastSnapshotIncludedOriginals = false;

  static const _imageTable = 'material_images';

  /// 原图按需取回：缓存里原图为 NULL（完整快照超出预算时只下了缩略图）时，
  /// 在线则从主库读取并写回同一列；离线或主库读取失败返回 null，由界面提示「原图需联网查看」。
  Future<Uint8List?> fetchOriginalImage(int id) async {
    final local = await cache.query(_imageTable,
        columns: ['image_data'], where: 'id = ?', whereArgs: [id]);
    final cached = local.isEmpty ? null : local.first['image_data'];
    if (cached is Uint8List && cached.isNotEmpty) return cached;
    if (cached is List<int> && cached.isNotEmpty) {
      return Uint8List.fromList(cached);
    }
    if (id <= 0 || offline) return null;
    try {
      final row =
          await store.readCommitted((tx) => tx.readRow(_imageTable, id));
      final data = row?['image_data'];
      if (data is! List<int> || data.isEmpty) return null;
      final bytes = data is Uint8List ? data : Uint8List.fromList(data);
      await cache.update(_imageTable, {'image_data': bytes},
          where: 'id = ? AND image_data IS NULL', whereArgs: [id]);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// 把缓存中缺失的原图分批写回（每批一个短事务，内存只占一批），
  /// 用于完整快照总量在预算内的情况。中途失败不影响快照，剩余原图改为按需取回。
  Future<int> backfillOriginals({int batchSize = 8}) async {
    var filled = 0;
    var after = 0;
    while (true) {
      final ids = [
        for (final row in await cache.rawQuery(
            'SELECT id FROM $_imageTable WHERE image_data IS NULL AND id > ? '
            'ORDER BY id LIMIT ?',
            [after, batchSize]))
          row['id'] as int,
      ];
      if (ids.isEmpty) return filled;
      after = ids.last;
      final List<Map<String, Object?>?> rows;
      try {
        rows = await store.readCommitted((tx) async => [
              for (final id in ids) await tx.readRow(_imageTable, id),
            ]);
      } catch (_) {
        return filled;
      }
      await cache.transaction((txn) async {
        for (final row in rows) {
          final data = row?['image_data'];
          if (row == null || data is! List<int> || data.isEmpty) continue;
          filled += await txn.update(
              _imageTable,
              {
                'image_data':
                    data is Uint8List ? data : Uint8List.fromList(data)
              },
              where: 'id = ? AND image_data IS NULL',
              whereArgs: [row['id']]);
        }
      });
    }
  }

  Future<void> restoreLocalState() async {
    if (blockedMessage == legacyMissingRowMessage) {
      blockedMessage = null;
    }
    openConflicts = await openConflictCount();
    final rows = await cache.query('app_local_sync_state');
    if (rows.isEmpty) {
      snapshotComplete = false;
      return;
    }
    final row = rows.single;
    if (row['database_uuid'] != databaseUuid ||
        row['device_id'] != deviceId ||
        row['protocol_version'] != protocolVersion ||
        row['schema_version'] != schemaVersion) {
      throw SyncProtocolException('identity_mismatch', '缓存身份与配置不一致');
    }
    snapshotComplete = row['snapshot_complete'] == 1;
    final maps = await cache.query('app_local_id_map');
    for (final item in maps) {
      final table = item['table_name'];
      final temporary = item['temporary_id'];
      final serverId = item['server_id'];
      if (table is! String || temporary is! int || serverId is! int) continue;
      priorIds['local:$deviceId:$table:$temporary'] = serverId;
    }
    final repairs = await cache.query(
      'app_local_repairs',
      where: "phase != 'completed'",
    );
    repairPending = repairs.isNotEmpty;
    // 未确认的在线请求不能在启动时先应用到副本业务表。
    await cache.update('app_local_outbox',
        {'status': 'rejected', 'error_code': 'not_dispatched'},
        where: "status = 'prepared' AND local_applied = 0");
    await _refreshEmergencyCount();
    _replicaRefreshPending = _replicaRefreshPending ||
        await _hasUnappliedReceipt() ||
        await _hasUnconvergedReceipt();
  }

  Future<int> cursor() async {
    final rows = await cache.query('app_local_sync_state');
    if (rows.isEmpty) return 0;
    final value = rows.single['last_pulled_revision'];
    if (value is! int) {
      throw SyncProtocolException('schema_mismatch', '拉取游标不是整数');
    }
    return value;
  }

  Future<int> createPatient(Map<String, Object?> fields) {
    return SyncRuntime.instance.enqueue(() => _createPatientNow(fields));
  }

  /// 新患者和本次预约在同一条 patient.save 中提交。
  Future<int> createPatientWithAppointments(
    Map<String, Object?> fields,
    List<Map<String, Object?>> appointments,
  ) {
    return SyncRuntime.instance.enqueue(
      () => _createPatientNow(fields, appointments: appointments),
    );
  }

  Future<int> _createPatientNow(
    Map<String, Object?> fields, {
    List<Map<String, Object?>> appointments = const [],
  }) async {
    final stageOffline = await _prepareWrite();
    if (stageOffline) {
      return _offlineMutation(
        mutation: MutationKind.create,
        fields: fields,
        patientId: null,
        expectedRevision: null,
        appointments: appointments,
      );
    }
    final localId = await _allocateId();
    final children = await _appointmentChildren(localId, appointments);
    late final int committed;
    try {
      committed = await _commitOnline(
        mutation: MutationKind.create,
        fields: fields,
        patientId: localId,
        expectedRevision: null,
        children: children,
      );
    } on SyncProtocolException {
      rethrow;
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      throw _unknownCommit(error);
    }
    await _convergeAfterCommit();
    return committed;
  }

  Future<void> updatePatient(int patientId, Map<String, Object?> fields,
      {int? expectedRevision}) {
    return SyncRuntime.instance.enqueue(
      () => _updatePatientNow(patientId, fields,
          expectedRevision: expectedRevision),
    );
  }

  Future<void> updatePatientWithAppointments(int patientId,
      Map<String, Object?> fields, List<Map<String, Object?>> appointments,
      {int? expectedRevision}) {
    return SyncRuntime.instance.enqueue(
      () => _updatePatientNow(patientId, fields,
          appointments: appointments, expectedRevision: expectedRevision),
    );
  }

  Future<void> _updatePatientNow(int patientId, Map<String, Object?> fields,
      {List<Map<String, Object?>> appointments = const [],
      int? expectedRevision}) async {
    final stageOffline = await _prepareWrite();
    final resolved = await resolvePatientId(patientId);
    final expected = await _formRevision('patients', resolved,
        expectedRevision ?? await _baselineRevision(resolved));
    if (stageOffline) {
      await _offlineMutation(
        mutation: MutationKind.update,
        fields: fields,
        patientId: resolved,
        expectedRevision: expected,
        appointments: appointments,
      );
      return;
    }
    final children = await _appointmentChildren(resolved, appointments);
    try {
      await _commitOnline(
        mutation: MutationKind.update,
        fields: fields,
        patientId: resolved,
        expectedRevision: expected,
        children: children,
      );
    } on SyncProtocolException {
      rethrow;
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      throw _unknownCommit(error);
    }
    await _convergeAfterCommit();
  }

  Future<void> deletePatient(int patientId) {
    return SyncRuntime.instance.enqueue(() => _deletePatientNow(patientId));
  }

  Future<void> _deletePatientNow(int patientId) async {
    final stageOffline = await _prepareWrite();
    final resolved = await resolvePatientId(patientId);
    final expected = await _localRevision(resolved);
    if (stageOffline) {
      await _offlineMutation(
        mutation: MutationKind.delete,
        fields: const {},
        patientId: resolved,
        expectedRevision: expected,
      );
      return;
    }
    try {
      await _commitOnline(
        mutation: MutationKind.delete,
        fields: const {},
        patientId: resolved,
        expectedRevision: expected,
      );
    } on SyncProtocolException {
      rethrow;
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      throw _unknownCommit(error);
    }
    await _convergeAfterCommit();
  }

  Future<void> _convergeAfterCommit() async {
    if (await _hasUnappliedReceipt()) {
      _replicaRefreshPending = true;
      return;
    }
    try {
      await converge();
      _replicaRefreshPending = false;
    } catch (error) {
      _replicaRefreshPending = true;
      if (!isSyncConnectionFailure(error)) {
        degradedNotice = '主库已保存，本地副本更新失败，请到同步页核对后继续';
        _notifyStateChanged();
        return;
      }
      _replicaRefreshPending = true;
      // 回执已确认；镜像失败不能再为同一输入创建第二条写入命令。
      markOffline('主库已确认提交，本地镜像待连接恢复后更新');
    }
  }

  /// 提交到主库并保存回执，不推进拉取游标。
  Future<int> commitOnlineCreateWithoutPull(Map<String, Object?> fields) async {
    _requireWritable();
    final localId = await _allocateId();
    return _commitOnline(
      mutation: MutationKind.create,
      fields: fields,
      patientId: localId,
      expectedRevision: null,
    );
  }

  Future<void> captureEditBaseline(int patientId) async {
    _requireSnapshot();
    if (_replicaRefreshPending) {
      throw SyncProtocolException('not_ready', '主库已保存，本地副本尚未更新，请先同步后重新打开编辑页面');
    }
    final resolved = await resolvePatientId(patientId);
    final revision = await _localRevision(resolved);
    final row = await readPatient(resolved);
    baselines[resolved] = revision;
    baselines[patientId] = revision;
    final rootRef = resolved < 0
        ? 'local:$deviceId:patients:$resolved'
        : 'server:patients:$resolved';
    await cache.insert('app_local_edit_contexts', {
      'context_id': newSyncHexId(),
      'database_uuid': databaseUuid,
      'actor_user_id': actorUserId,
      'generation': 1,
      'root_ref': rootRef,
      'base_rows_json': jsonEncode(row ?? const <String, Object?>{}),
      'base_versions_json': jsonEncode({'revision': revision}),
      'base_members_json': jsonEncode(await _memberRefs(resolved)),
      'draft_json': '{}',
      'created_at': _stamp,
    });
  }

  Future<Map<String, List<ChildMutation>>> _appointmentChildren(
    int patientLocalId,
    List<Map<String, Object?>> appointments,
  ) async {
    final rootRef = _ref('patients', patientLocalId);
    final children = <ChildMutation>[];
    for (final fields in appointments) {
      final sequence = await _allocateIdFor('appointments');
      children.add(
        ChildMutation(
          ref: 'local:$deviceId:appointments:$sequence',
          mutationKind: MutationKind.create,
          fields: {
            ..._appointmentColumns(fields),
            'patient_id': {'ref': rootRef},
          },
        ),
      );
    }
    if (children.isEmpty) return const {};
    return {'appointments': children};
  }

  Future<List<Map<String, Object?>>> listAppointments() async {
    _requireSnapshot();
    final rows = await cache.query('appointments', orderBy: 'id');
    return [
      for (final row in rows)
        {
          ...row,
          '_sync_revision':
              await _tableRevision('appointments', row['id'] as int)
        }
    ];
  }

  Future<int> createAppointment(Map<String, Object?> fields) {
    return SyncRuntime.instance.enqueue(() => _mutateAppointment(
          MutationKind.create,
          null,
          fields,
        ));
  }

  Future<void> updateAppointment(int appointmentId, Map<String, Object?> fields,
      {int? expectedRevision}) {
    return SyncRuntime.instance.enqueue(() async {
      await _mutateAppointment(MutationKind.update, appointmentId, fields,
          expectedRevision: expectedRevision);
    });
  }

  Future<void> deleteAppointmentRecord(int appointmentId) {
    return SyncRuntime.instance.enqueue(() async {
      await _mutateAppointment(MutationKind.delete, appointmentId, const {});
    });
  }

  Future<int> _mutateAppointment(
      MutationKind mutation, int? appointmentId, Map<String, Object?> fields,
      {int? expectedRevision}) async {
    final stageOffline = await _prepareWrite();
    final id = appointmentId == null
        ? await _allocateIdFor('appointments')
        : await resolveAppointmentId(appointmentId);
    final values = Map<String, Object?>.from(fields);
    final patientId = values['patient_id'];
    if (patientId is int) {
      values['patient_id'] = {
        'ref': _ref('patients', await resolvePatientId(patientId))
      };
    }
    final expected = mutation == MutationKind.create
        ? null
        : await _formRevision('appointments', id,
            expectedRevision ?? await _tableRevision('appointments', id));
    if (stageOffline) {
      return _offlineMutation(
        mutation: mutation,
        fields: values,
        patientId: id,
        expectedRevision: expected,
        rootTable: 'appointments',
      );
    }

    late final int committed;
    try {
      committed = await _commitOnline(
        mutation: mutation,
        fields: values,
        patientId: id,
        expectedRevision: expected,
        rootTable: 'appointments',
      );
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      throw _unknownCommit(error);
    }
    await _convergeAfterCommit();
    return committed;
  }

  String _ref(String table, int id) =>
      id < 0 ? 'local:$deviceId:$table:$id' : 'server:$table:$id';

  Future<int> resolveAppointmentId(int id) => _resolveId('appointments', id);

  Future<int> _resolveId(String table, int id) async {
    if (id >= 0) return id;
    final confirmed = priorIds[_ref(table, id)];
    if (confirmed != null) return confirmed;
    final rows = await cache.query('app_local_id_map',
        where: 'table_name = ? AND temporary_id = ?', whereArgs: [table, id]);
    return rows.isEmpty ? id : rows.single['server_id'] as int;
  }

  Future<int> _formRevision(String table, int id, int revision) async {
    if (revision != 0 || id < 0) return revision;
    // A form may stay open while its temporary ID becomes a server ID.
    // Retain its creation baseline, never substitute the latest server version.
    final maps = await cache.query('app_local_id_map',
        where: 'table_name = ? AND server_id = ?', whereArgs: [table, id]);
    if (maps.isEmpty) return revision;
    final receipts = await cache.query('app_local_outbox',
        columns: ['receipt_json'],
        where: 'operation_id = ?',
        whereArgs: [maps.single['create_operation_id']]);
    if (receipts.isEmpty || receipts.single['receipt_json'] is! String) {
      return revision;
    }
    final receipt =
        jsonDecode(receipts.single['receipt_json'] as String) as Map;
    for (final row in receipt['changed_rows'] as List) {
      if (row is Map &&
          row['table_name'] == table &&
          row['record_id'] == id &&
          row['revision'] is int) {
        return row['revision'] as int;
      }
    }
    return revision;
  }

  Future<int> _tableRevision(String table, int id) async {
    final rows = await cache.query(
      'app_local_row_state',
      where: 'table_name = ? AND record_id = ?',
      whereArgs: [table, id],
    );
    if (rows.isEmpty) return 0;
    final revision = rows.single['revision'];
    if (revision is! int) {
      throw SyncProtocolException('schema_mismatch', '预约行版本不是整数');
    }
    return revision;
  }

  Future<List<Map<String, Object?>>> listPatients() async {
    _requireSnapshot();
    return cache.rawQuery(
      'SELECT p.*, COALESCE(s.revision, 0) AS _sync_revision '
      'FROM patients p LEFT JOIN app_local_row_state s '
      'ON s.table_name = ? AND s.record_id = p.id ORDER BY p.id',
      ['patients'],
    );
  }

  Future<List<Map<String, Object?>>> readPatientsByIds(List<int> ids) async {
    _requireSnapshot();
    final wanted = ids.toSet().toList()..sort();
    final result = <Map<String, Object?>>[];
    // 为复用此入口的长列表保留 SQLite 绑定参数余量。
    const batchSize = 500;
    for (var offset = 0; offset < wanted.length; offset += batchSize) {
      final batch = wanted.skip(offset).take(batchSize).toList();
      final placeholders = List.filled(batch.length, '?').join(',');
      result.addAll(await cache.rawQuery(
        'SELECT p.*, COALESCE(s.revision, 0) AS _sync_revision '
        'FROM patients p LEFT JOIN app_local_row_state s '
        'ON s.table_name = ? AND s.record_id = p.id '
        'WHERE p.id IN ($placeholders) ORDER BY p.id',
        ['patients', ...batch],
      ));
    }
    return result;
  }

  Future<Map<String, Object?>?> readPatient(int id) async {
    _requireSnapshot();
    final resolved = await resolvePatientId(id);
    final rows = await cache.query(
      'patients',
      where: 'id = ?',
      whereArgs: [resolved],
    );
    if (rows.isEmpty) return null;
    return {
      ...rows.single,
      '_sync_revision': await _tableRevision('patients', resolved)
    };
  }

  Future<List<Map<String, Object?>>> searchPatients(String query) async {
    final needle = query.trim().toLowerCase();
    final rows = await listPatients();
    if (needle.isEmpty) return rows;
    return [
      for (final row in rows)
        if (_rowText(row, 'name').contains(needle) ||
            _rowText(row, 'name_pinyin').contains(needle) ||
            _rowText(row, 'name_initials').contains(needle) ||
            _rowText(row, 'phone').contains(needle) ||
            _rowText(row, 'medical_record_number').contains(needle) ||
            _rowText(row, 'address').contains(needle))
          row,
    ];
  }

  Map<String, int> summarizePatients(List<Map<String, Object?>> rows) {
    var male = 0;
    var female = 0;
    var unknown = 0;
    for (final row in rows) {
      if (row['gender'] == '男') {
        male += 1;
      } else if (row['gender'] == '女') {
        female += 1;
      } else {
        unknown += 1;
      }
    }
    return {
      'total': rows.length,
      'male': male,
      'female': female,
      'unknown': unknown,
    };
  }

  Future<int> resolvePatientId(int id) async {
    final confirmed = priorIds[_ref('patients', id)];
    if (confirmed != null) return confirmed;
    var current = id;
    final seen = <int>{};
    while (current < 0 && seen.add(current)) {
      final rows = await cache.query(
        'app_local_id_map',
        where: 'table_name = ? AND temporary_id = ?',
        whereArgs: ['patients', current],
      );
      if (rows.isEmpty) return current;
      final serverId = rows.single['server_id'];
      if (serverId is! int) return current;
      current = serverId;
    }
    return current;
  }

  Future<List<Map<String, Object?>>> pendingTasks() async {
    return cache.query(
      'app_local_outbox',
      where: "status IN ('prepared', 'sending', 'pending')",
      orderBy: 'local_seq',
    );
  }

  void markOffline(String message) {
    offline = true;
    degradedNotice = message;
    _notifyStateChanged();
    SyncRuntime.instance.coordinator.reconnectProbe = probe;
    SyncRuntime.instance.coordinator.setReconnectInterval(
      reconnectSeconds,
      persistedKnown: true,
    );
  }

  Future<SyncRunResult> recoverAfterAuthentication(int userId) async {
    _emergencyActorUserId = null;
    baselines.clear();
    if (!snapshotComplete) {
      return SyncRunResult(ok: false, message: '首次快照未完成，不能同步或离线录入');
    }
    final tasks = await repairScope();
    final repairs =
        await cache.query('app_local_repairs', where: "phase != 'completed'");
    const mismatchMessage = '队列属于其他用户，已拒绝自动代传；当前会话只读';
    if (tasks.any((task) => task['actor_user_id'] != userId) ||
        repairs.any((repair) => repair['actor_user_id'] != userId)) {
      _authenticated = false;
      _authenticationMismatch = true;
      blockedMessage = mismatchMessage;
      _notifyStateChanged();
      return SyncRunResult(ok: false, message: mismatchMessage);
    }
    actorUserId = userId;
    _authenticationMismatch = false;
    if (blockedMessage == mismatchMessage) blockedMessage = null;
    _authenticated = true;
    if (offline) {
      markOffline('当前使用完整缓存，主库恢复后将继续同步');
      return SyncRunResult(ok: true, message: '已离线登录，待主库恢复后同步');
    }
    return synchronize();
  }

  @override
  Future<SyncRunResult> synchronize() {
    return SyncRuntime.instance.enqueue(() async {
      try {
        return await _synchronizeNow();
      } catch (error) {
        if (!isSyncConnectionFailure(error)) rethrow;
        markOffline('同步时连接断开，原任务已保留，将按所选周期重试');
        return SyncRunResult(ok: false, message: degradedNotice ?? '主库连接不可用');
      }
    });
  }

  Future<void> _resumeActorReadTasks() async {
    if (!authenticatedForMaintenance || repairPending) return;
    final rows = await cache.rawQuery(
      'SELECT o.operation_id, o.error_code, c.remote_json FROM app_local_outbox o '
      'JOIN app_local_conflicts c ON c.operation_id = o.operation_id '
      "WHERE o.status = 'blocked' AND o.error_code = c.error_code "
      "AND o.error_code IN ('schema_mismatch', 'permission_denied') "
      'AND c.resolution IS NULL AND o.actor_user_id = ? '
      'AND o.database_uuid = ? AND o.device_id = ?',
      [actorUserId, databaseUuid, deviceId],
    );
    final retryable = <String, String>{};
    for (final row in rows) {
      final raw = row['remote_json'];
      final id = row['operation_id'];
      final code = row['error_code'];
      if (raw is! String || id is! String || code is! String) continue;
      final remote = jsonDecode(raw);
      if (remote is Map &&
          remote.length == 1 &&
          ((code == 'schema_mismatch' &&
                  remote['message'] == 'avatar 无法按 UTF-8 无损解释') ||
              (code == 'permission_denied' && remote['message'] == '用户角色无效'))) {
        retryable[id] = code;
      }
    }
    if (retryable.isEmpty) return;
    // 仅重试已修正的读取错误，先确认主库身份及同一用户行可正常读取。
    await _checkPrimaryConnection();
    await store.readCommitted((tx) => loadActor(tx, actorUserId));
    await cache.transaction((txn) async {
      for (final entry in retryable.entries) {
        final id = entry.key;
        final changed = await txn.update(
          'app_local_outbox',
          {'status': 'pending', 'error_code': null},
          where: "operation_id = ? AND status = 'blocked' AND error_code = ?",
          whereArgs: [id, entry.value],
        );
        if (changed == 1) {
          await txn.update(
            'app_local_conflicts',
            {'resolution': 'retry_after_actor_read_fix'},
            where: 'operation_id = ? AND resolution IS NULL',
            whereArgs: [id],
          );
        }
      }
    });
    blockedMessage = null;
  }

  Future<SyncRunResult> _synchronizeNow() async {
    if (!snapshotComplete) {
      return SyncRunResult(ok: false, message: '首次快照未完成，不能同步或离线录入');
    }
    await restoreLocalState();
    if (repairPending) {
      blockedMessage = '有未完成的整批恢复，已暂停发送和拉取';
      return SyncRunResult(ok: false, message: blockedMessage!);
    }
    await _resumeActorReadTasks();
    try {
      await _checkPrimaryConnection();
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      markOffline('主库仍不可用，将按所选周期再次尝试');
      return SyncRunResult(ok: false, message: degradedNotice ?? '主库连接不可用');
    }
    _emergencyActorUserId = null;
    offline = false;
    // 冲突任务搁置，同一行的后续任务等待，其他任务照常提交。
    await _replayParking(await pendingTasks());
    if (await _hasUnappliedReceipt()) {
      _replicaRefreshPending = true;
      _notifyStateChanged();
      return SyncRunResult(ok: false, message: '主库已保存，本地副本待更新，请检查本地副本后重试');
    }
    final pulled = await converge();
    _replicaRefreshPending = false;
    await _refreshEmergencyCount();
    offline = false;
    degradedNotice = null;
    openConflicts = await openConflictCount();
    SyncRuntime.instance.coordinator.stopReconnect();
    _notifyStateChanged();
    return SyncRunResult(
      ok: true,
      message: openConflicts > 0 ? '其他修改已同步；有 $openConflicts 条冲突待处理' : '患者同步完成',
      pulled: pulled,
    );
  }

  Future<int> converge() async {
    final before = await cursor();
    final knownMissing = await listMissingRows();
    final remote = await store.readCommitted((tx) async {
      final meta = await tx.lockMeta();
      if (meta.databaseUuid != databaseUuid) {
        throw SyncProtocolException('identity_mismatch', '主库身份不一致');
      }
      final states = await tx.listRowStates(afterRevision: before);
      final rows = <Map<String, Object?>>[];
      for (final state in states) {
        final table = state['table_name'];
        final id = state['record_id'];
        final revision = state['revision'];
        if (table is! String || id is! int || revision is! int) {
          throw SyncProtocolException('schema_mismatch', '增量行版本无效');
        }
        if (state['is_deleted'] == 1) {
          rows.add({
            'table_name': table,
            'id': id,
            'deleted': true,
            'revision': revision,
          });
          continue;
        }
        final row = await tx.readRow(table, id);
        if (row == null) {
          rows.add({
            'table_name': table,
            'id': id,
            'record_id': id,
            'revision': revision,
            'missing': true
          });
          continue;
        }
        rows.add({
          'table_name': table,
          ...row,
          'deleted': false,
          'revision': revision,
        });
      }
      final seen = {
        for (final row in rows) '${row['table_name']}:${row['id']}'
      };
      for (final pending in knownMissing) {
        if (seen.contains('${pending.table}:${pending.id}')) continue;
        final restored = await tx.readRow(pending.table, pending.id);
        if (restored == null) continue;
        final revision = await tx.readRevision(pending.table, pending.id);
        if (revision == null) {
          throw SyncProtocolException('schema_mismatch', '恢复的业务行缺少版本');
        }
        rows.add({
          'table_name': pending.table,
          ...restored,
          'deleted': false,
          'revision': revision
        });
      }
      return (head: meta.currentRevision, rows: rows);
    });
    if (remote.head < before) {
      throw SyncProtocolException('identity_mismatch', '主库版本倒退，已停止推进游标');
    }
    final upserts = [
      for (final row in remote.rows)
        if (row['deleted'] != true && row['missing'] != true) row,
    ];
    final deletions = [
      for (final row in remote.rows)
        if (row['deleted'] == true) row,
    ];
    upserts.sort(
      (a, b) => _orderOf(a['table_name'] as String)
          .compareTo(_orderOf(b['table_name'] as String)),
    );
    deletions.sort(
      (a, b) => _orderOf(b['table_name'] as String)
          .compareTo(_orderOf(a['table_name'] as String)),
    );
    // 有本机未确认修改（冲突或等待中）的行保留本机内容，处理冲突时再统一。
    final held = await heldRowKeys();
    await cache.transaction((txn) async {
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      for (final row in upserts) {
        final table = row['table_name'] as String;
        final id = row['id'] as int;
        if (held.contains('$table:$id')) continue;
        final values = Map<String, Object?>.from(row)
          ..remove('table_name')
          ..remove('deleted')
          ..remove('revision');
        await txn.insert(
          table,
          _sqliteRow(values),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _writeLocalState(txn, table, id, row['revision'] as int, false);
      }
      for (final row in deletions) {
        final table = row['table_name'] as String;
        final id = row['id'] as int;
        if (held.contains('$table:$id')) continue;
        await txn.delete(table, where: 'id = ?', whereArgs: [id]);
        await _writeLocalState(txn, table, id, row['revision'] as int, true);
      }
      for (final row in remote.rows.where((row) => row['missing'] == true)) {
        await txn.insert(
            'app_local_row_state', MissingSyncRow.fromState(row).state,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await txn.update(
        'app_local_sync_state',
        {'last_pulled_revision': remote.head},
        where: 'database_uuid = ?',
        whereArgs: [databaseUuid],
      );
    });
    return remote.head;
  }

  @override
  Future<int> savePatient(Map<String, Object?> fields) {
    return createPatient(fields);
  }

  @override
  void probe() {
    if (_closed || _probePending != null) return;
    final pending = SyncRuntime.instance.enqueue(() async {
      try {
        await _probeAndSync();
      } finally {
        _probePending = null;
      }
    });
    _probePending = pending;
    unawaited(pending);
  }

  Future<void> _checkPrimaryConnection() async {
    final minimumRevision = await cursor();
    final primary = store;
    if (primary is ReconnectingPrimaryStore) {
      if (!primary.connected) {
        await primary.reconnect(minimumRevision: minimumRevision);
      } else {
        try {
          await primary.verifyIdentity(minimumRevision: minimumRevision);
        } catch (error) {
          if (!isSyncConnectionFailure(error)) rethrow;
          await primary.reconnect(minimumRevision: minimumRevision);
        }
      }
      return;
    }
    final meta = await primary.readCommitted((tx) => tx.lockMeta());
    if (meta.databaseUuid != databaseUuid ||
        meta.currentRevision < minimumRevision) {
      throw SyncProtocolException('identity_mismatch', '主库身份或版本不符，已阻止续传');
    }
    if (meta.protocolVersion != protocolVersion ||
        meta.schemaVersion != schemaVersion) {
      throw SyncProtocolException('schema_mismatch', '主库协议或结构版本不符');
    }
  }

  Future<void> _probeAndSync() async {
    if (_closed) return;
    if (blockedMessage == legacyMissingRowMessage) {
      blockedMessage = null;
    }
    try {
      await _checkPrimaryConnection();
      if (_closed) return;
      if (_authenticated && !repairPending && blockedMessage == null) {
        final result = await _synchronizeNow();
        if (!result.ok) return;
      }
      offline = false;
      degradedNotice = _authenticated ? null : '主库已连接，登录后恢复同步';
      SyncRuntime.instance.coordinator.stopReconnect();
      _notifyStateChanged();
    } catch (error) {
      if (_closed) return;
      if (isSyncConnectionFailure(error)) {
        markOffline('主库仍不可用，将按所选周期再次尝试');
      } else {
        blockedMessage = error is SyncProtocolException
            ? error.message
            : '主库检测失败，已暂停同步，请检查配置与数据库状态';
        SyncRuntime.instance.coordinator.stopReconnect();
        _notifyStateChanged();
      }
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _emergencyActorUserId = null;
    _stateListeners.clear();
    await cache.close();
    final primary = store;
    if (primary is ReconnectingPrimaryStore) {
      await primary.close();
    } else if (primary is SqlitePrimaryStore) {
      await primary.database.close();
    } else if (primary is MysqlPrimaryStore) {
      await primary.connection.close();
    }
  }

  void _requireSnapshot() {
    if (_closed) {
      throw SyncProtocolException('not_ready', '同步会话已关闭');
    }
    if (!snapshotComplete) {
      throw SyncProtocolException('not_ready', '首次快照未完成，已阻止本次患者操作');
    }
  }

  void _requireWritable() {
    _requireSnapshot();
    final current = SyncRuntime.instance.session;
    if (current != null && !identical(current, this)) {
      throw SyncProtocolException('identity_mismatch', '当前主库会话已变化，请重新打开页面');
    }
    if (actorUserId == unboundActorUserId) {
      throw SyncProtocolException('permission_denied', '请先登录应用账号');
    }
    if (_authenticationMismatch) {
      throw SyncProtocolException('permission_denied', '当前账号不能写入其他账号的离线会话');
    }
    if (repairPending) {
      throw SyncProtocolException('not_ready', '有未完成的整批恢复，已暂停患者写入');
    }
    if (blockedMessage != null) {
      throw SyncProtocolException('not_ready', blockedMessage!);
    }
  }

  Future<int> _commitOnline({
    required MutationKind mutation,
    required Map<String, Object?> fields,
    required int? patientId,
    required int? expectedRevision,
    Map<String, List<ChildMutation>> children = const {},
    String rootTable = 'patients',
  }) async {
    final operationId = newSyncHexId();
    final table = rootTable;
    final rootRef = mutation == MutationKind.create
        ? 'local:$deviceId:$table:$patientId'
        : (patientId! < 0
            ? 'local:$deviceId:$table:$patientId'
            : 'server:$table:$patientId');
    final members = table == 'patients' && mutation == MutationKind.delete
        ? await _memberRefs(patientId!)
        : const <String>[];
    final command = _command(
      operationId: operationId,
      mutation: mutation,
      rootRef: rootRef,
      fields: fields,
      expectedRevision: expectedRevision,
      expectedMembers: members,
      dependencies: const [],
      previousOperation: null,
      children: children,
      commandType: table == 'appointments'
          ? (mutation == MutationKind.delete
              ? CommandType.appointmentDelete
              : CommandType.appointmentSave)
          : null,
    );
    await _checkOnlineDependencies(command);
    await _insertOutbox(command, status: 'sending', localApplied: 0);
    final cursorBefore = await cursor();
    try {
      final receipt = await executor.execute(command);
      final cursorAfterCommit = await cursor();
      if (cursorAfterCommit != cursorBefore) {
        throw SyncProtocolException('protocol_error', '回执提前推进了拉取游标');
      }
      await _acknowledge(command.operationId, receipt);
      return _patientIdFromReceipt(receipt);
    } on SyncProtocolException catch (error) {
      if (error.code == 'version_conflict') {
        await _keepConflict(
          {
            'operation_id': operationId,
            'payload_json': jsonEncode({
              'command_type': command.commandType.wireName,
              'payload': command.payload.toWire(),
            }),
          },
          error,
        );
      } else {
        await cache.update(
          'app_local_outbox',
          {'status': 'rejected', 'error_code': error.code},
          where: 'operation_id = ?',
          whereArgs: [operationId],
        );
      }
      rethrow;
    }
  }

  Future<int> _offlineMutation({
    required MutationKind mutation,
    required Map<String, Object?> fields,
    required int? patientId,
    required int? expectedRevision,
    List<Map<String, Object?>> appointments = const [],
    String rootTable = 'patients',
  }) async {
    final members = rootTable == 'patients' &&
            mutation == MutationKind.delete &&
            patientId != null
        ? await _memberRefs(patientId)
        : const <String>[];
    final saved = await cache.transaction((txn) async {
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      final id = patientId ?? await _allocateNamed(txn, rootTable);
      final root = _ref(rootTable, id);
      final previous = await _openDependencies(txn, root);
      final dependencies = <String>{...previous};
      // Parent creation and member changes must precede this immutable command.
      final patient = fields['patient_id'];
      if (patient is Map && patient['ref'] is String) {
        dependencies
            .addAll(await _openDependencies(txn, patient['ref'] as String));
      }
      for (final member in members) {
        dependencies.addAll(await _openDependencies(txn, member));
      }
      final children = <ChildMutation>[];
      for (final appointment in appointments) {
        final childId = await _allocateNamed(txn, 'appointments');
        children.add(ChildMutation(
          ref: _ref('appointments', childId),
          mutationKind: MutationKind.create,
          fields: {
            ..._appointmentColumns(appointment),
            'patient_id': {'ref': root}
          },
        ));
      }
      final command = _command(
        operationId: newSyncHexId(),
        mutation: mutation,
        rootRef: root,
        fields: fields,
        expectedRevision: expectedRevision,
        expectedMembers: members,
        dependencies: dependencies.toList(),
        previousOperation: previous.isEmpty ? null : previous.last,
        children: children.isEmpty ? const {} : {'appointments': children},
        commandType: rootTable == 'appointments'
            ? (mutation == MutationKind.delete
                ? CommandType.appointmentDelete
                : CommandType.appointmentSave)
            : null,
      );
      await _authorizeEmergency(command, db: txn);
      await _persistCommand(txn, command, 'pending', 1);
      await _applyLocalCommand(txn, command);
      for (final dependency in dependencies) {
        await txn.insert('app_local_dependencies', {
          'operation_id': command.operationId,
          'depends_on_operation_id': dependency,
        });
      }
      return id;
    });
    await _refreshEmergencyCount();
    _notifyStateChanged();
    return saved;
  }

  Future<void> _applyLocalCommand(Transaction txn, SyncCommand command) async {
    if (command.commandType.rootTable != 'patients' &&
        command.commandType.rootTable != 'appointments') {
      await applyLocalAggregate(txn, command, registry, deviceId, priorIds);
      return;
    }
    final payload = command.payload;
    final root = RowRef.parse(payload.rootRef);
    final id = priorIds[payload.rootRef] ?? root.id;
    Map<String, Object?> localFields(Map<String, Object?> fields) =>
        _sqliteRow({
          for (final entry in fields.entries)
            entry.key:
                entry.value is Map && (entry.value as Map)['ref'] is String
                    ? (priorIds[(entry.value as Map)['ref']] ??
                        RowRef.parse((entry.value as Map)['ref'] as String).id)
                    : entry.value,
        });
    if (payload.mutationKind == MutationKind.create) {
      await txn.insert(root.table, {'id': id, ...localFields(payload.fields)});
    } else if (payload.mutationKind == MutationKind.update) {
      final count = await txn.update(root.table, localFields(payload.fields),
          where: 'id = ?', whereArgs: [id]);
      if (count != 1) throw SyncProtocolException('validation', '待编辑记录不存在');
    } else if (root.table == 'patients') {
      await _deleteLocalMembers(txn, id, payload.expectedMembers);
    } else {
      await txn.delete(root.table, where: 'id = ?', whereArgs: [id]);
    }
    for (final entry in payload.children.entries) {
      for (final child in entry.value) {
        final childRef = RowRef.parse(child.ref);
        await txn.insert(
            entry.key, {'id': childRef.id, ...localFields(child.fields)});
      }
    }
  }

  Future<void> _replay(Map<String, Object?> task) async {
    final payload = jsonDecode(task['payload_json'] as String);
    if (payload is! Map) {
      throw SyncProtocolException('protocol_error', '队列内容无法读取');
    }
    final body = payload['payload'];
    if (body is! Map) {
      throw SyncProtocolException('protocol_error', '队列内容无法读取');
    }
    final command = SyncCommand(
      protocolVersion: protocolVersion,
      databaseUuid: databaseUuid,
      deviceId: deviceId,
      operationId: task['operation_id'] as String,
      actorUserId: actorUserId,
      commandType: CommandType.parse(payload['command_type'] as String),
      payload: SyncPayload.parse(body),
    );
    final cursorBefore = await cursor();
    SyncReceipt? confirmed;
    if (payload['write_policy'] != _onlinePolicy &&
        payload['write_policy'] != _emergencyPolicy) {
      confirmed = await executor.findReceipt(command);
      if (confirmed == null) await _requireRecoverableTask(task);
    }
    final receipt = confirmed ??
        (command.commandType.onlineOnly
            ? await executor.fence(command, auditActorId: actorUserId)
            : await executor.execute(command));
    if (receipt.outcome == 'cancelled') {
      await cache.update('app_local_outbox',
          {'status': 'cancelled', 'receipt_json': receipt.resultText},
          where: 'operation_id = ?', whereArgs: [command.operationId]);
      return;
    }
    if (await cursor() != cursorBefore) {
      throw SyncProtocolException('protocol_error', '回执提前推进了拉取游标');
    }
    await _acknowledge(command.operationId, receipt);
  }

  Future<void> _acknowledgeLocal(
      String operationId, SyncReceipt receipt) async {
    final remappedPatients = <(int, int)>[];
    final remappedAppointments = <(int, int)>[];
    await cache.transaction((txn) async {
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      final tasks = await txn.query('app_local_outbox',
          where: 'operation_id = ?', whereArgs: [operationId]);
      if (tasks.length != 1) {
        throw SyncProtocolException('protocol_error', '回执没有唯一的本地任务');
      }
      if (tasks.single['local_applied'] == 0) {
        final command = _restoreCommand(tasks.single);
        if (command.commandType != CommandType.initialDataImport) {
          await _applyLocalCommand(txn, command);
        }
      }
      await txn.update(
        'app_local_outbox',
        {
          'status': 'acknowledged',
          'receipt_json': receipt.resultText,
          'local_applied': 1
        },
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      final outbox = LocalOutboxStore(cache, registry);
      for (final mapping in receipt.idMap) {
        final ref = RowRef.parse(mapping.localRef);
        final rows = await txn.query(
          ref.table,
          where: 'id = ?',
          whereArgs: [ref.id],
        );
        if (rows.isNotEmpty) {
          await outbox.remapTemporaryId(
            table: ref.table,
            temporaryId: ref.id,
            serverId: mapping.serverId,
            operationId: operationId,
            txn: txn,
          );
        } else {
          final mapped = await txn.query(
            'app_local_id_map',
            where: 'table_name = ? AND temporary_id = ?',
            whereArgs: [ref.table, ref.id],
          );
          if (mapped.isEmpty) {
            await txn.insert('app_local_id_map', {
              'table_name': ref.table,
              'temporary_id': ref.id,
              'server_id': mapping.serverId,
              'create_operation_id': operationId,
            });
          }
        }
        if (ref.table == 'patients') {
          remappedPatients.add((ref.id, mapping.serverId));
        } else if (ref.table == 'appointments') {
          remappedAppointments.add((ref.id, mapping.serverId));
        }
      }
    });
    // Publish in-memory mappings only after the SQLite transaction commits.
    for (final mapping in receipt.idMap) {
      priorIds[mapping.localRef] = mapping.serverId;
    }
    for (final mapping in remappedPatients) {
      baselines.remove(mapping.$1);
      baselines.remove(mapping.$2);
      onPatientIdRemapped?.call(mapping.$1, mapping.$2);
    }
    for (final row in receipt.changedRows) {
      if (row.tableName == 'patients') baselines.remove(row.recordId);
    }
    for (final mapping in remappedAppointments) {
      onAppointmentIdRemapped?.call(mapping.$1, mapping.$2);
    }
    if (receipt.idMap.isNotEmpty) _notifyStateChanged();
  }

  Future<void> _keepConflict(
    Map<String, Object?> task,
    SyncProtocolException error,
  ) async {
    final root = RowRef.parse(
        _restoreCommand({...task, 'actor_user_id': actorUserId})
            .payload
            .rootRef);
    final localId = await _resolveId(root.table, root.id);
    final localRow = await _readLocal(localId, table: root.table) ??
        const <String, Object?>{};
    Map<String, Object?> remote = const {};
    if (localId > 0) {
      final row = await store.readCommitted(
        (tx) => tx.readRow(root.table, localId),
      );
      if (row != null) remote = row;
    }
    final attempted = _attemptedFields(task);
    await cache.insert(
        'app_local_conflicts',
        {
          'operation_id': task['operation_id'],
          'error_code': error.code,
          'base_json': task['payload_json'],
          'local_json': jsonEncode(attempted.isEmpty ? localRow : attempted),
          'remote_json':
              jsonEncode(remote.isEmpty ? {'message': error.message} : remote),
          'detected_at': _stamp,
          'resolution': null,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    await cache.update(
      'app_local_outbox',
      {'status': 'blocked', 'error_code': error.code},
      where: 'operation_id = ?',
      whereArgs: [task['operation_id']],
    );
    openConflicts = await openConflictCount();
    _notifyStateChanged();
  }

  Future<Map<String, Object?>?> _readLocal(int id,
      {String table = 'patients'}) async {
    final rows = await cache.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return Map<String, Object?>.from(rows.single);
  }

  Future<void> _insertOutbox(
    SyncCommand command, {
    required String status,
    required int localApplied,
  }) async {
    await cache.transaction(
        (txn) => _persistCommand(txn, command, status, localApplied));
  }

  SyncCommand _restoreCommand(Map<String, Object?> task) {
    final raw = jsonDecode(task['payload_json'] as String) as Map;
    return SyncCommand(
        protocolVersion: protocolVersion,
        databaseUuid: databaseUuid,
        deviceId: deviceId,
        operationId: task['operation_id'] as String,
        actorUserId: task['actor_user_id'] as int,
        commandType: CommandType.parse(raw['command_type'] as String),
        payload: SyncPayload.parse(raw['payload']));
  }

  Future<void> _persistCommand(Transaction txn, SyncCommand command,
      String status, int localApplied) async {
    final ref = RowRef.parse(command.payload.rootRef);
    final rows =
        await txn.query(ref.table, where: 'id = ?', whereArgs: [ref.id]);
    await txn.insert('app_local_edit_contexts', {
      'context_id': command.operationId,
      'database_uuid': databaseUuid,
      'actor_user_id': actorUserId,
      'generation': 1,
      'root_ref': command.payload.rootRef,
      'base_rows_json': jsonEncode(rows.isEmpty ? {} : rows.single),
      'base_versions_json':
          jsonEncode(command.payload.toWire()['expected_rows']),
      'base_members_json': jsonEncode(command.payload.expectedMembers),
      'draft_json': jsonEncode(command.payload.toWire()),
      'created_at': _stamp,
    });
    await txn.insert(
        'app_local_outbox', _outboxRow(command, status, localApplied));
  }

  Map<String, Object?> _outboxRow(
    SyncCommand command,
    String status,
    int localApplied,
  ) {
    return {
      'operation_id': command.operationId,
      'database_uuid': databaseUuid,
      'device_id': deviceId,
      'actor_user_id': actorUserId,
      'protocol_version': protocolVersion,
      'command_type': command.commandType.wireName,
      'payload_json': jsonEncode({
        'write_policy': localApplied == 1 ? _emergencyPolicy : _onlinePolicy,
        'command_type': command.commandType.wireName,
        'payload': command.payload.toWire(),
      }),
      'payload_hash': command.payloadHash,
      'edit_context_id': command.operationId,
      'status': status,
      'local_applied': localApplied,
      'attempt_count': 0,
      'receipt_json': null,
      'error_code': null,
      'created_at': _stamp,
      'updated_at': _stamp,
    };
  }

  SyncCommand _command({
    required String operationId,
    required MutationKind mutation,
    required String rootRef,
    required Map<String, Object?> fields,
    required int? expectedRevision,
    required List<String> expectedMembers,
    required List<String> dependencies,
    required String? previousOperation,
    Map<String, List<ChildMutation>> children = const {},
    CommandType? commandType,
  }) {
    final expected = <String, ExpectedVersion>{};
    if (mutation != MutationKind.create) {
      if (previousOperation != null) {
        expected[rootRef] = ExpectedVersion.previousOperation(
          operationId: previousOperation,
          rowRef: rootRef,
        );
      } else {
        expected[rootRef] = ExpectedVersion.server(expectedRevision ?? 0);
      }
    }
    return SyncCommand(
      protocolVersion: protocolVersion,
      databaseUuid: databaseUuid,
      deviceId: deviceId,
      operationId: operationId,
      actorUserId: actorUserId,
      commandType: commandType ??
          (mutation == MutationKind.delete
              ? CommandType.patientDelete
              : CommandType.patientSave),
      payload: SyncPayload(
        schemaVersion: schemaVersion,
        rootRef: rootRef,
        mutationKind: mutation,
        fields: commandType == CommandType.appointmentSave ||
                commandType == CommandType.appointmentDelete
            ? _appointmentColumns(fields)
            : _patientColumns(fields),
        children: children,
        expectedRows: expected,
        expectedMembers: expectedMembers,
        blobRefs: const [],
        dependencies: dependencies,
      ),
    );
  }

  Map<String, Object?> _patientColumns(Map<String, Object?> fields) {
    const names = {
      'name',
      'gender',
      'age',
      'phone',
      'doctor',
      'address',
      'medical_record_number',
      'first_visit_date',
      'created_at',
      'updated_at',
      'total_cost',
      'name_pinyin',
      'name_initials',
      'medical_history',
      'dental_condition',
      'treatment_items',
      'identification_number',
      'address_pinyin',
    };
    return {
      for (final entry in fields.entries)
        if (names.contains(entry.key)) entry.key: entry.value,
    };
  }

  Future<int> _baselineRevision(int patientId) async {
    final saved = baselines[patientId];
    if (saved != null) return saved;
    await captureEditBaseline(patientId);
    final revision = baselines[patientId];
    if (revision == null) {
      throw SyncProtocolException('validation', '没有可用的患者编辑基准');
    }
    return revision;
  }

  Future<int> _localRevision(int patientId) async {
    final rows = await cache.query(
      'app_local_row_state',
      where: 'table_name = ? AND record_id = ?',
      whereArgs: ['patients', patientId],
    );
    if (rows.isEmpty) return 0;
    final revision = rows.single['revision'];
    if (revision is! int) {
      throw SyncProtocolException('schema_mismatch', '本地行版本不是整数');
    }
    return revision;
  }

  Future<List<String>> _memberRefs(int patientId) async {
    final refs = <String>[];
    void add(String table, Object? id) {
      if (id is! int || id == 0) return;
      refs.add(_ref(table, id));
    }

    final materials = await cache.query(
      'patient_materials',
      columns: ['id'],
      where: 'patient_id = ?',
      whereArgs: [patientId],
    );
    for (final material in materials) {
      add('patient_materials', material['id']);
      final images = await cache.query(
        'material_images',
        columns: ['id'],
        where: 'material_id = ?',
        whereArgs: [material['id']],
      );
      for (final image in images) {
        add('material_images', image['id']);
      }
    }
    final records = await cache.query(
      'financial_records',
      columns: ['id'],
      where: 'patient_id = ?',
      whereArgs: [patientId],
    );
    for (final record in records) {
      add('financial_records', record['id']);
      final items = await cache.query(
        'financial_items',
        columns: ['id'],
        where: 'financial_record_id = ?',
        whereArgs: [record['id']],
      );
      for (final item in items) {
        add('financial_items', item['id']);
      }
    }
    final appointments = await cache.query(
      'appointments',
      columns: ['id'],
      where: 'patient_id = ?',
      whereArgs: [patientId],
    );
    for (final row in appointments) {
      add('appointments', row['id']);
    }
    final medical = await cache.query(
      'patient_medical_records',
      columns: ['id'],
      where: 'patient_id = ?',
      whereArgs: [patientId],
    );
    for (final row in medical) {
      add('patient_medical_records', row['id']);
    }
    return refs;
  }

  Future<void> _deleteLocalMembers(
    Transaction txn,
    int patientId,
    List<String> members,
  ) async {
    final ordered = [...members]..sort(
        (a, b) => _orderOf(RowRef.parse(b).table)
            .compareTo(_orderOf(RowRef.parse(a).table)),
      );
    for (final member in ordered) {
      final ref = RowRef.parse(member);
      await txn.delete(ref.table,
          where: 'id = ?', whereArgs: [priorIds[member] ?? ref.id]);
    }
    await txn.delete('patients', where: 'id = ?', whereArgs: [patientId]);
  }

  Future<int> _allocateId() {
    return cache.transaction(_allocate);
  }

  Future<int> _allocateIdFor(String table) {
    return cache.transaction((txn) => _allocateNamed(txn, table));
  }

  Future<int> _allocate(Transaction txn) => _allocateNamed(txn, 'patients');

  Future<int> _allocateNamed(Transaction txn, String table) async {
    final rows = await txn.query(
      'app_local_id_allocators',
      where: 'table_name = ?',
      whereArgs: [table],
    );
    final next = rows.isEmpty ? -1 : rows.single['next_temporary_id'] as int;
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
  }

  Map<String, Object?> _appointmentColumns(Map<String, Object?> fields) {
    const names = {
      'patient_id',
      'appointment_date',
      'appointment_time',
      'status',
      'treatment_type',
      'notes',
      'cost',
      'created_at',
      'updated_at',
    };
    return {
      for (final entry in fields.entries)
        if (names.contains(entry.key)) entry.key: entry.value,
    };
  }

  Future<List<String>> _openDependencies(Transaction txn, String root) async {
    final rows = await txn.query(
      'app_local_outbox',
      columns: ['operation_id', 'payload_json'],
      where: "status IN ('pending', 'sending', 'prepared')",
      orderBy: 'local_seq',
    );
    final matches = <String>[];
    for (final row in rows) {
      final raw = row['payload_json'];
      if (raw is! String) continue;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) continue;
      final body = decoded['payload'];
      if (body is Map &&
          (body['root_ref'] == root ||
              (body['children'] is Map &&
                  (body['children'] as Map).values.any((children) =>
                      children is List &&
                      children.any(
                          (child) => child is Map && child['ref'] == root))))) {
        final operationId = row['operation_id'];
        if (operationId is String) matches.add(operationId);
      }
    }
    if (matches.isEmpty) return const [];
    return [matches.last];
  }

  Future<void> _writeLocalState(
    Transaction txn,
    String table,
    int id,
    int revision,
    bool deleted,
  ) async {
    await txn.insert(
        'app_local_row_state',
        {
          'table_name': table,
          'record_id': id,
          'revision': revision,
          'is_deleted': deleted ? 1 : 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  int _orderOf(String table) => registry.byName[table]?.replicationOrder ?? 0;

  int _patientIdFromReceipt(SyncReceipt receipt) {
    for (final row in receipt.changedRows) {
      if (row.tableName == 'patients' && !row.isDeleted) return row.recordId;
    }
    if (receipt.changedRows.isEmpty) {
      throw SyncProtocolException('protocol_error', '患者命令没有变更行');
    }
    return receipt.changedRows.first.recordId;
  }

  Map<String, Object?> _attemptedFields(Map<String, Object?> task) {
    final raw = task['payload_json'];
    if (raw is! String) return const {};
    final payload = jsonDecode(raw);
    if (payload is! Map) return const {};
    final body = payload['payload'];
    if (body is! Map || body['fields'] is! Map) return const {};
    return Map<String, Object?>.from(body['fields'] as Map);
  }

  String _rowText(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value == null) return '';
    return value.toString().toLowerCase();
  }
}

String get _stamp => DateTimeFormatter.nowDbString();

Map<String, Object?> _sqliteRow(Map<String, Object?> row) {
  final copy = <String, Object?>{};
  for (final entry in row.entries) {
    final value = entry.value;
    if (value is List<int> && value is! Uint8List) {
      copy[entry.key] = Uint8List.fromList(value);
    } else {
      copy[entry.key] = value;
    }
  }
  return copy;
}
