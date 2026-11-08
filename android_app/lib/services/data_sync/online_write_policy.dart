part of 'patient_sync_session.dart';

const _onlinePolicy = 'strict_online';
const _emergencyPolicy = 'emergency_offline';

extension OnlineWritePolicy on PatientSyncSession {
  Future<void> _acknowledge(String operationId, SyncReceipt receipt) async {
    _confirmedPendingOperations.add(operationId);
    // 主库提交事实先独立落盘，副本业务应用失败不能撤销成功回执。
    try {
      await cache.update(
        'app_local_outbox',
        {'receipt_json': receipt.resultText},
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      await _refreshEmergencyCount();
      await _acknowledgeLocal(operationId, receipt);
      _confirmedPendingOperations.remove(operationId);
    } catch (_) {
      for (final mapping in receipt.idMap) {
        priorIds[mapping.localRef] = mapping.serverId;
      }
      _replicaRefreshPending = true;
      degradedNotice = '主库已保存，本地副本待更新；请到同步页处理，不要重新录入';
      _notifyStateChanged();
    }
  }

  Future<bool> _hasUnappliedReceipt() async =>
      _confirmedPendingOperations.isNotEmpty ||
      (await cache.query(
        'app_local_outbox',
        where: "receipt_json IS NOT NULL AND status IN ('sending', 'pending')",
        limit: 1,
      )).isNotEmpty;

  // 回执应用只确认本地业务内容；版本与主库字段须等增量拉取事务完成。
  // 此检查用于启动恢复，不能并入 _hasUnappliedReceipt，否则会阻止必要的拉取。
  Future<bool> _hasUnconvergedReceipt() async {
    final pulled = await cursor();
    final tasks = await cache.query(
      'app_local_outbox',
      columns: ['receipt_json'],
      where: "status = 'acknowledged' AND receipt_json IS NOT NULL",
    );
    for (final task in tasks) {
      final receipt = jsonDecode(task['receipt_json'] as String);
      if (receipt is! Map ||
          receipt['outcome'] != 'committed' ||
          receipt['changed_rows'] is! List) {
        throw SyncProtocolException('protocol_error', '已确认操作的回执无效，无法核验副本版本');
      }
      for (final row in receipt['changed_rows'] as List) {
        if (row is! Map ||
            row['revision'] is! int ||
            (row['revision'] as int) < 0) {
          throw SyncProtocolException('protocol_error', '已确认操作的回执缺少有效版本');
        }
        if ((row['revision'] as int) > pulled) return true;
      }
    }
    return false;
  }

  Future<bool> _receiptStillPending(String operationId) async =>
      _confirmedPendingOperations.contains(operationId) ||
      (await cache.query(
        'app_local_outbox',
        where:
            "operation_id = ? AND receipt_json IS NOT NULL AND status IN ('sending', 'pending')",
        whereArgs: [operationId],
        limit: 1,
      )).isNotEmpty;

  Future<bool> _queueBusy() async =>
      (await cache.query(
        'app_local_outbox',
        where: activeOutboxWhere,
        limit: 1,
      )).isNotEmpty;

  /// 只核验连接，不发送业务命令；供 AI 入口和每次提交使用。
  Future<void> requireOnlineEntry() => SyncRuntime.instance.enqueue(() async {
    if (!identical(SyncRuntime.instance.session, this) ||
        SyncRuntime.instance.configurationRequiresRestart) {
      throw SyncProtocolException('not_ready', '当前连接已变化，请重新打开录入页面');
    }
    await _prepareWrite(onlineOnly: true);
  });

  Future<void> _checkEmergencyAvailable() =>
      SyncRuntime.instance.enqueue(_checkEmergencyAvailableNow);

  Future<void> _checkEmergencyAvailableNow() async {
    _requireWritable();
    if (_replicaRefreshPending) {
      throw SyncProtocolException('not_ready', '主库已保存，本地副本尚未更新，请先恢复同步');
    }
    if (!authenticatedForMaintenance ||
        !identical(SyncRuntime.instance.session, this) ||
        SyncRuntime.instance.configurationRequiresRestart) {
      throw SyncProtocolException('not_ready', '请先登录当前主库账号并完成初始化');
    }
    final users = await cache.query(
      'users',
      where: 'id = ?',
      whereArgs: [actorUserId],
    );
    if (users.length != 1 || users.single['role'] is! String) {
      throw SyncProtocolException('permission_denied', '无法核验本机账号权限，不能开启应急离线录入');
    }
    final user = users.single;
    final actor = ServerActor(
      id: actorUserId,
      role: user['role'] as String,
      doctor: user['doctor'] as String?,
      modulePermissions: user['module_permissions'] as String?,
    );
    if (!const [
      'patients',
      'appointments',
      'financial',
      'purchase',
      'materials',
      'medical_records',
    ].any(actor.allowsModule)) {
      throw SyncProtocolException('permission_denied', '当前账号没有可用的离线业务权限');
    }
    try {
      await _checkPrimaryConnection();
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      markOffline('主库不可用；默认禁止业务写入，可前往同步页手动开启应急离线录入');
      return;
    }
    _emergencyActorUserId = null;
    offline = false;
    _notifyStateChanged();
    throw SyncProtocolException('online_required', '主库连接正常，请使用在线保存');
  }

  Future<void> _enableEmergencyOffline() =>
      SyncRuntime.instance.enqueue(() async {
        await _checkEmergencyAvailableNow();
        _emergencyActorUserId = actorUserId;
        await _refreshEmergencyCount();
        _notifyStateChanged();
      });

  void _disableEmergencyOffline() {
    _emergencyActorUserId = null;
    _notifyStateChanged();
  }

  /// 返回 true 仅表示用户明确授权且主库实际不可达。
  Future<bool> _prepareWrite({bool onlineOnly = false}) async {
    _requireWritable();
    if (SyncRuntime.instance.configurationRequiresRestart) {
      throw SyncProtocolException('not_ready', '配置已改变，请完整重启后再保存');
    }
    final recovering =
        offline || emergencyOfflineEnabled || _replicaRefreshPending;
    try {
      await _checkPrimaryConnection();
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      markOffline('MySQL 主库连接不可用，输入已保留；普通保存及 AI 录入已暂停');
      if (!onlineOnly && emergencyOfflineEnabled && !_replicaRefreshPending) {
        return true;
      }
      throw SyncProtocolException(
        'online_required',
        onlineOnly
            ? '无法连接 MySQL 主库，本次未提交。输入已保留；此操作仅支持在线保存'
            : '无法连接 MySQL 主库，本次未提交，输入已保留。请恢复连接，或到“同步与本地副本”手动开启应急离线录入',
      );
    }
    _emergencyActorUserId = null;
    offline = false;
    if (recovering) {
      // 先核对已发送操作，再恢复副本及基准；不重放未发送草稿。
      try {
        await _replayParking(await pendingTasks());
        if (await _hasUnappliedReceipt()) {
          throw SyncProtocolException(
            'not_ready',
            '主库已保存，本地副本尚未恢复，请前往同步页处理后继续',
          );
        }
        await converge();
        _replicaRefreshPending = false;
        await _refreshEmergencyCount();
      } catch (error) {
        if (isSyncConnectionFailure(error)) throw _unknownCommit(error);
        rethrow;
      }
    }
    if (recovering) _notifyStateChanged();
    return false;
  }

  Future<void> _refreshEmergencyCount() async {
    final tasks = await cache.query(
      'app_local_outbox',
      where: activeOutboxWhere,
    );
    _emergencyPendingCount =
        tasks.where((row) {
          final raw = jsonDecode(row['payload_json'] as String);
          return raw is Map &&
              raw['write_policy'] == _emergencyPolicy &&
              !syncTaskHasCommittedReceipt(row) &&
              !_confirmedPendingOperations.contains(row['operation_id']);
        }).length;
  }

  /// 在线命令与未决任务有交集时停止相关提交，无关冲突不影响主库写入。
  Future<void> _checkOnlineDependencies(SyncCommand command) async {
    final current = <String>{};
    Future<void> add(String ref) async {
      final row = RowRef.parse(ref);
      current.add('${row.table}:${await _resolveId(row.table, row.id)}');
    }

    await add(command.payload.rootRef);
    for (final ref in command.payload.expectedRows.keys) {
      await add(ref);
    }
    for (final ref in command.payload.expectedMembers) {
      await add(ref);
    }
    for (final children in command.payload.children.values) {
      for (final child in children) {
        await add(child.ref);
      }
    }
    Future<void> references(Object? value) async {
      if (value is Map) {
        final ref = value['ref'];
        if (ref is String) await add(ref);
        for (final nested in value.values) {
          await references(nested);
        }
      } else if (value is Iterable) {
        for (final nested in value) {
          await references(nested);
        }
      }
    }

    await references(command.payload.fields);
    for (final children in command.payload.children.values) {
      for (final child in children) {
        await references(child.fields);
      }
    }
    for (final task in await cache.query(
      'app_local_outbox',
      where: activeOutboxWhere,
    )) {
      if (task['operation_id'] == command.operationId) continue;
      final rows = await _taskRows(task);
      if (rows.all.any(current.contains)) {
        throw SyncProtocolException(
          'dependency_blocked',
          '此记录或关联记录有未核实操作，请到“同步与本地副本”处理后保存；本次未转为本地写入',
        );
      }
    }
  }

  Future<void> _authorizeEmergency(
    SyncCommand command, {
    DatabaseExecutor? db,
  }) async {
    if (!emergencyOfflineEnabled || command.commandType.onlineOnly) {
      throw SyncProtocolException('online_required', '应急离线未授权或此操作只允许在线执行');
    }
    // 应急授权不允许绕过同一记录尚未核实的在线操作或旧冲突。
    Set<String> keys(Object? value) {
      final result = <String>{};
      void scan(Object? raw) {
        if (raw is String &&
            (raw.startsWith('server:') || raw.startsWith('local:'))) {
          final ref = RowRef.parse(raw);
          result.add('${ref.table}:${priorIds[raw] ?? ref.id}');
        } else if (raw is Map) {
          for (final entry in raw.entries) {
            if (entry.key == 'root_ref' ||
                entry.key == 'ref' ||
                entry.key == 'row_ref' ||
                entry.key == 'expected_members' ||
                entry.value is Map ||
                entry.value is List) {
              scan(entry.value);
            }
          }
        } else if (raw is Iterable) {
          for (final entry in raw) {
            scan(entry);
          }
        }
      }

      scan(value);
      return result;
    }

    final affected = keys(command.payload.toWire());
    for (final task in await (db ?? cache).query(
      'app_local_outbox',
      where: activeOutboxWhere,
    )) {
      final raw = jsonDecode(task['payload_json'] as String);
      if (raw is! Map) {
        throw SyncProtocolException('protocol_error', '原任务内容无效，请先核对');
      }
      if (raw['write_policy'] == _emergencyPolicy &&
          task['status'] == 'pending') {
        continue;
      }
      if (keys(raw['payload']).any(affected.contains)) {
        throw SyncProtocolException(
          'dependency_blocked',
          '此记录有未核实操作或冲突，应急离线也不能覆盖，请恢复连接后处理',
        );
      }
    }
    final users = await (db ?? cache).query(
      'users',
      where: 'id = ?',
      whereArgs: [actorUserId],
    );
    if (users.length != 1 || users.single['role'] is! String) {
      throw SyncProtocolException('permission_denied', '无法核验应急离线权限');
    }
    final row = users.single;
    final root = RowRef.parse(command.payload.rootRef);
    final target = await (db ?? cache).query(
      root.table,
      where: 'id = ?',
      whereArgs: [root.id],
    );
    authorizeCommand(
      actor: ServerActor(
        id: actorUserId,
        role: row['role'] as String,
        doctor: row['doctor'] as String?,
        modulePermissions: row['module_permissions'] as String?,
      ),
      command: command,
      targetRow: target.isEmpty ? null : target.single,
    );
  }

  Future<void> _requireRecoverableTask(Map<String, Object?> task) async {
    final raw = jsonDecode(task['payload_json'] as String);
    final policy = raw is Map ? raw['write_policy'] : null;
    if (policy == _onlinePolicy || policy == _emergencyPolicy) return;
    throw SyncProtocolException(
      'legacy_review_required',
      '升级前的待回传操作来源待核对，已保留且未自动回传；请核对原操作及主库结果',
    );
  }

  SyncProtocolException _unknownCommit(Object error) {
    markOffline('连接中断，操作结果待核实；请勿重复提交，恢复后将按原操作号核对');
    return SyncProtocolException('uncertain', '连接中断，保存结果待核实。输入和原操作号已保留，请勿重复录入');
  }

  void _revokeWriteAuthentication() {
    _emergencyActorUserId = null;
    _authenticated = false;
    actorUserId = PatientSyncSession.unboundActorUserId;
    _notifyStateChanged();
  }
}
