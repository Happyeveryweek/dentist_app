part of 'patient_sync_session.dart';

extension SyncMaintenanceSession on PatientSyncSession {
  Future<void> importLegacyTemplates(
          String operationId, List<Map<String, Object?>> rows) =>
      SyncRuntime.instance.enqueue(() async {
        _requireWritable();
        validateHexId(operationId, 'operation_id');
        if (offline || await _queueBusy()) {
          throw SyncProtocolException('online_required', '导入要求在线且没有待处理任务');
        }
        final existing = await cache.query('app_local_outbox',
            where: 'operation_id = ?', whereArgs: [operationId]);
        late SyncCommand command;
        if (existing.isNotEmpty) {
          command = _restoreCommand(existing.single);
          final previousRows =
              command.payload.children['clinical_text_templates'] ?? [];
          if (command.commandType != CommandType.initialDataImport ||
              jsonEncode(previousRows.map((c) => c.fields).toList()) !=
                  jsonEncode(rows)) {
            throw SyncProtocolException('business_constraint', '导入批次内容已经变化');
          }
          if (existing.single['status'] == 'cancelled') {
            throw SyncProtocolException('not_ready', '原导入已取消，请重新预览');
          }
        } else {
          await cache.transaction((txn) async {
            final root = await _allocateNamed(txn, 'clinical_text_templates');
            final children = <ChildMutation>[];
            for (final row in rows) {
              final id = await _allocateNamed(txn, 'clinical_text_templates');
              children.add(ChildMutation(
                  ref: _ref('clinical_text_templates', id),
                  mutationKind: MutationKind.create,
                  fields: row));
            }
            command = SyncCommand(
                protocolVersion: protocolVersion,
                databaseUuid: databaseUuid,
                deviceId: deviceId,
                operationId: operationId,
                actorUserId: actorUserId,
                commandType: CommandType.initialDataImport,
                payload: SyncPayload(
                    schemaVersion: schemaVersion,
                    rootRef: _ref('clinical_text_templates', root),
                    mutationKind: MutationKind.create,
                    fields: const {},
                    children: {'clinical_text_templates': children},
                    expectedRows: const {},
                    expectedMembers: const [],
                    blobRefs: const [],
                    dependencies: const []));
            await _persistCommand(txn, command, 'sending', 0);
          });
        }
        final receipt = await executor.execute(command);
        if (receipt.outcome != 'committed') {
          throw SyncProtocolException('not_ready', '原导入已取消，请重新预览');
        }
        await _acknowledge(command.operationId, receipt);
        await _convergeAfterCommit();
        _notifyStateChanged();
      });

  Future<List<Map<String, Object?>>> repairScope(
      {List<String> selectedRejected = const []}) async {
    for (final id in selectedRejected) {
      validateHexId(id, 'selected_operation_id');
    }
    if (selectedRejected.toSet().length != selectedRejected.length) {
      throw SyncProtocolException('validation', '失败草稿选择重复');
    }
    final rows = await cache.query('app_local_outbox',
        where: selectedRejected.isEmpty
            ? activeOutboxWhere
            : "$activeOutboxWhere OR (status='rejected' AND operation_id IN (${List.filled(selectedRejected.length, '?').join(',')}))",
        whereArgs: selectedRejected.isEmpty ? null : selectedRejected,
        orderBy: 'local_seq');
    if (selectedRejected.any((id) =>
        !rows.any((r) => r['operation_id'] == id && r['status'] == 'rejected'))) {
      throw SyncProtocolException('validation', '失败草稿范围已经变化');
    }
    return rows;
  }

  Future<String> beginRepair(String action, List<String> confirmedOperations,
          {List<String> selectedRejected = const []}) =>
      SyncRuntime.instance.enqueue(() async {
        if (!authenticatedForMaintenance) {
          throw SyncProtocolException('permission_denied', '请以离线任务所属账号登录后处理恢复');
        }
        if (!repairActions.contains(action)) {
          throw SyncProtocolException('validation', '恢复动作非法');
        }
        if (repairPending) {
          throw SyncProtocolException('not_ready', '请继续未完成的恢复');
        }
        await _checkPrimaryConnection();
        final tasks = await repairScope(selectedRejected: selectedRejected);
        if (tasks.any((task) => task['actor_user_id'] != actorUserId)) {
          throw SyncProtocolException('permission_denied', '恢复范围必须属于当前账号');
        }
        final operations =
            tasks.map((t) => t['operation_id'] as String).toList();
        if (operations.isEmpty ||
            jsonEncode(operations) != jsonEncode(confirmedOperations)) {
          throw SyncProtocolException('validation', '确认范围已变化，请重新查看整个批次');
        }
        final id = newSyncHexId();
        await cache.transaction((txn) async {
          final drafts = {
            'tasks': tasks,
            'contexts': await txn.query('app_local_edit_contexts'),
            'dependencies': await txn.query('app_local_dependencies')
          };
          await txn.insert('app_local_repairs', {
            'repair_id': id,
            'database_uuid': databaseUuid,
            'actor_user_id': actorUserId,
            'phase': 'fencing',
            'action': action,
            'frozen_operations_json': jsonEncode(operations),
            'drafts_json': jsonEncode(drafts),
            'replacement_map_json': '{}',
            'created_at': _stamp,
            'updated_at': _stamp
          });
        });
        repairPending = true;
        blockedMessage = '整批恢复进行中，输入与图片草稿已保留';
        SyncRuntime.instance.coordinator.stopReconnect();
        _notifyStateChanged();
        return id;
      });

  Future<void> resumeRepair(String repairId) =>
      SyncRuntime.instance.enqueue(() async {
        final repair = await _requireRepair(repairId);
        if (repair['phase'] == 'completed') return;
        repairPending = true;
        await _checkPrimaryConnection();
        if (repair['phase'] == 'fencing') {
          final ids = List<String>.from(
              jsonDecode(repair['frozen_operations_json'] as String) as List);
          for (final id in ids) {
            final task = (await cache.query('app_local_outbox',
                    where: 'operation_id = ?', whereArgs: [id]))
                .single;
            if (const {'acknowledged', 'cancelled'}.contains(task['status'])) {
              continue;
            }
            final receipt = await executor.fence(_restoreCommand(task),
                auditActorId: actorUserId);
            if (receipt.outcome == 'committed') {
              await _acknowledge(id, receipt);
            } else {
              await cache.update('app_local_outbox',
                  {'status': 'cancelled', 'receipt_json': receipt.resultText},
                  where: 'operation_id = ?', whereArgs: [id]);
            }
          }
          if ((await repairScope()).isNotEmpty) {
            throw SyncProtocolException('not_ready', '恢复屏障之外仍有任务，禁止覆盖缓存');
          }
          await cache.update('app_local_repairs',
              {'phase': 'refreshing', 'updated_at': _stamp},
              where: 'repair_id = ?', whereArgs: [repairId]);
        }
        final current = await _requireRepair(repairId);
        if (current['phase'] == 'refreshing') {
          await publishInitialSnapshot(repairId: repairId);
        }
        final finished = await _requireRepair(repairId);
        repairPending = finished['phase'] != 'completed';
        blockedMessage = repairPending ? '草稿已保存，请逐项确认重新编辑后的提交内容' : null;
        _notifyStateChanged();
      });

  Future<Map<String, Object?>> _requireRepair(String id) async {
    if (!authenticatedForMaintenance) {
      throw SyncProtocolException('permission_denied', '请以原账号登录后继续恢复');
    }
    final rows = await cache
        .query('app_local_repairs', where: 'repair_id = ?', whereArgs: [id]);
    if (rows.length != 1 ||
        rows.single['database_uuid'] != databaseUuid ||
        rows.single['actor_user_id'] != actorUserId) {
      throw SyncProtocolException('identity_mismatch', '恢复会话身份不符');
    }
    return rows.single;
  }

  /// Decisions contain every uncommitted operation. Null explicitly discards it;
  /// otherwise the complete reviewed payload is rebuilt against the new snapshot.
  Future<void> rebuildRepair(
          String repairId, Map<String, Map<String, Object?>?> decisions) =>
      SyncRuntime.instance.enqueue(() async {
        final repair = await _requireRepair(repairId);
        if (repair['phase'] != 'rebuilding') {
          throw SyncProtocolException('not_ready', '恢复尚未完成完整快照');
        }
        final drafts = jsonDecode(repair['drafts_json'] as String) as Map;
        final tasks = List<Map<String, Object?>>.from((drafts['tasks'] as List)
            .map((r) => Map<String, Object?>.from(r as Map)));
        final states = {
          for (final row in await cache.query('app_local_outbox'))
            row['operation_id']: row['status']
        };
        final cancelled = tasks
            .where((t) => states[t['operation_id']] == 'cancelled')
            .toList();
        if (decisions.length != cancelled.length ||
            cancelled.any((t) => !decisions.containsKey(t['operation_id']))) {
          throw SyncProtocolException('validation', '必须逐项确认全部未提交草稿');
        }
        await cache.transaction((txn) async {
          await txn.execute('PRAGMA defer_foreign_keys = ON');
          final refs = <String, String>{};
          final replacements = <String, String>{};
          final lastWrites = <String, String>{};
          String resolve(String ref) {
            if (refs.containsKey(ref)) return refs[ref] as String;
            final parsed = RowRef.parse(ref);
            if (parsed.server) return ref;
            final mapped = priorIds[ref];
            if (mapped == null) {
              throw SyncProtocolException('dependency_blocked', '草稿引用的新增记录未保留');
            }
            return _ref(parsed.table, mapped);
          }

          Map<String, Object?> fields(Map<String, Object?> source) => {
                for (final e in source.entries)
                  e.key: e.value is Map && (e.value as Map)['ref'] is String
                      ? {'ref': resolve((e.value as Map)['ref'] as String)}
                      : e.value,
              };
          for (final task in cancelled) {
            final oldId = task['operation_id'] as String;
            final reviewed = decisions[oldId];
            if (reviewed == null) continue;
            final old = _restoreCommand(task);
            if (old.commandType.onlineOnly) {
              throw SyncProtocolException(
                  'online_required', '在线配置草稿请放弃原任务后从原表单重新提交');
            }
            final payload = SyncPayload.parse(reviewed);
            Object topology(SyncPayload p) => {
                  'root': p.rootRef,
                  'kind': p.mutationKind.name,
                  'children': {
                    for (final e in p.children.entries)
                      e.key: [
                        for (final c in e.value)
                          {'ref': c.ref, 'kind': c.mutationKind.name}
                      ]
                  },
                  'blobs': p.blobRefs,
                  'members': p.expectedMembers,
                };
            if (canonicalJson(topology(payload)) !=
                canonicalJson(topology(old.payload))) {
              throw SyncProtocolException(
                  'validation', '重建只能编辑业务字段，不能改变任务范围、图片哈希或父子关系');
            }

            if (payload.rootRef != old.payload.rootRef ||
                payload.mutationKind != old.payload.mutationKind) {
              throw SyncProtocolException('validation', '重新编辑不能改变原操作目标或类型');
            }
            Future<String> reference(String ref, MutationKind kind) async {
              if (kind != MutationKind.create) return resolve(ref);
              final table = RowRef.parse(ref).table;
              final next = _ref(table, await _allocateNamed(txn, table));
              refs[ref] = next;
              return next;
            }

            final root = await reference(payload.rootRef, payload.mutationKind);
            final childRefs = <String, String>{};
            for (final children in payload.children.values) {
              for (final child in children) {
                childRefs[child.ref] =
                    await reference(child.ref, child.mutationKind);
              }
            }
            final expected = <String, ExpectedVersion>{};
            final dependencies = <String>{};
            Future<void> expect(String ref) async {
              final last = lastWrites[ref];
              if (last != null) {
                dependencies.add(last);
                expected[ref] = ExpectedVersion.previousOperation(
                    operationId: last, rowRef: ref);
              } else {
                final parsed = RowRef.parse(ref);
                final rows = await txn.query('app_local_row_state',
                    where:
                        'table_name = ? AND record_id = ? AND is_deleted = 0',
                    whereArgs: [parsed.table, parsed.id]);
                if (rows.length != 1) {
                  throw SyncProtocolException(
                      'version_conflict', '服务器目标已删除，请逐项处理该草稿');
                }
                expected[ref] =
                    ExpectedVersion.server(rows.single['revision'] as int);
              }
            }

            if (payload.mutationKind != MutationKind.create) await expect(root);
            final children = <String, List<ChildMutation>>{};
            for (final entry in payload.children.entries) {
              final childList = <ChildMutation>[];
              children[entry.key] = childList;
              for (final child in entry.value) {
                final ref = childRefs[child.ref] as String;
                if (child.mutationKind != MutationKind.create) {
                  await expect(ref);
                }
                childList.add(ChildMutation(
                    ref: ref,
                    mutationKind: child.mutationKind,
                    fields: fields(child.fields)));
              }
            }
            void dependOnReferences(Map<String, Object?> values) {
              for (final value in values.values) {
                if (value is Map && value['ref'] is String) {
                  final dependency = lastWrites[value['ref']];
                  if (dependency != null) dependencies.add(dependency);
                }
              }
            }

            dependOnReferences(fields(payload.fields));
            for (final rows in children.values) {
              for (final row in rows) {
                dependOnReferences(row.fields);
              }
            }
            final command = SyncCommand(
                protocolVersion: protocolVersion,
                databaseUuid: databaseUuid,
                deviceId: deviceId,
                operationId: newSyncHexId(),
                actorUserId: actorUserId,
                commandType: old.commandType,
                payload: SyncPayload(
                    schemaVersion: schemaVersion,
                    rootRef: root,
                    mutationKind: payload.mutationKind,
                    fields: fields(payload.fields),
                    children: children,
                    expectedRows: expected,
                    expectedMembers: [
                      for (final member in payload.expectedMembers)
                        resolve(member)
                    ],
                    blobRefs: payload.blobRefs,
                    dependencies: dependencies.toList()));
            for (final hash in command.payload.blobRefs) {
              if ((await txn.query('app_local_blobs',
                          where: 'blob_sha256 = ?', whereArgs: [hash]))
                      .length !=
                  1) {
                throw SyncProtocolException('validation', '草稿图片不完整');
              }
            }
            await _persistCommand(txn, command, 'pending', 1);
            for (final dependency in dependencies) {
              await txn.insert('app_local_dependencies', {
                'operation_id': command.operationId,
                'depends_on_operation_id': dependency
              });
            }
            await _applyLocalCommand(txn, command);
            replacements[oldId] = command.operationId;
            lastWrites[root] = command.operationId;
            for (final rows in children.values) {
              for (final row in rows) {
                lastWrites[row.ref] = command.operationId;
              }
            }
          }
          await txn.update(
              'app_local_repairs',
              {
                'phase': 'completed',
                'replacement_map_json': jsonEncode(replacements),
                'updated_at': _stamp
              },
              where: 'repair_id = ?',
              whereArgs: [repairId]);
          await txn.update('app_local_conflicts', {'resolution': 'superseded'},
              where: 'resolution IS NULL');
        });
        repairPending = false;
        blockedMessage = null;
        _notifyStateChanged();
      });
}
