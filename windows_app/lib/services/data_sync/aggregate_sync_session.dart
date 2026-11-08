part of 'patient_sync_session.dart';

/// A form owns this immutable view even if an automatic pull refreshes the cache.
class AggregateEditSnapshot {
  AggregateEditSnapshot._(
      this.session, this.rows, this.revisions, this.priorOperations);
  static final _zoneKey = Object();
  final PatientSyncSession session;
  final Map<String, Map<String, Object?>> rows;
  final Map<String, int> revisions;
  final Map<String, String?> priorOperations;

  static Future<AggregateEditSnapshot> capture(PatientSyncSession session,
      {Map<String, Map<String, Object?>> displayedRows = const {}}) async {
    if (session.replicaRefreshPending) {
      throw SyncProtocolException('not_ready', '主库已保存，本地副本尚未更新，请先同步后重新打开编辑页面');
    }
    return session.cache.transaction((txn) async {
      final rows = <String, Map<String, Object?>>{};
      final revisions = <String, int>{};
      final operations = <String, String?>{};
      for (final table in session.registry.tables) {
        for (final row in await txn.query(table.name)) {
          final key = '${table.name}:${row['id']}';
          rows[key] = Map.unmodifiable(displayedRows[key] ?? row);
          final previous = await session._openDependencies(
              txn, session._ref(table.name, row['id'] as int));
          operations[key] = previous.isEmpty ? null : previous.last;
        }
      }
      for (final state in await txn.query('app_local_row_state')) {
        revisions['${state['table_name']}:${state['record_id']}'] =
            state['revision'] as int;
      }
      return AggregateEditSnapshot._(session, Map.unmodifiable(rows),
          Map.unmodifiable(revisions), Map.unmodifiable(operations));
    });
  }

  String? key(String table, int id) {
    final direct = '$table:$id';
    if (rows.containsKey(direct)) return direct;
    for (final entry in session.priorIds.entries) {
      final ref = RowRef.parse(entry.key);
      if (ref.table == table &&
          entry.value == id &&
          rows.containsKey('$table:${ref.id}')) {
        return '$table:${ref.id}';
      }
    }
    return null;
  }

  Future<T> run<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {_zoneKey: this});
}

class AggregateChildInput {
  const AggregateChildInput(
      {required this.table,
      this.id,
      this.mutation = MutationKind.create,
      this.fields = const {},
      this.expectedRevision});
  final String table;
  final int? id;
  final MutationKind mutation;
  final Map<String, Object?> fields;
  final int? expectedRevision;
}

extension AggregateSyncSession on PatientSyncSession {
  Future<List<Map<String, Object?>>> readRows(String table) async {
    _requireSnapshot();
    registry.require(table);
    return [
      for (final row in await cache.query(table))
        {
          ...row,
          '_sync_revision': await _tableRevision(table, row['id'] as int)
        }
    ];
  }

  Future<int> resolveRowId(String table, int id) => _resolveId(table, id);

  Future<int> saveAggregate(
      {required CommandType type,
      int? id,
      required Map<String, Object?> fields,
      List<AggregateChildInput> children = const [],
      MutationKind? mutation,
      int? expectedRevision,
      List<String>? expectedMembers,
      bool requireOnline = false}) {
    return SyncRuntime.instance.enqueue(() async {
      _requireWritable();
      final kind =
          mutation ?? (id == null ? MutationKind.create : MutationKind.update);
      if (kind != MutationKind.create && id == null) {
        throw SyncProtocolException('validation', '更新或删除必须指定记录 ID');
      }
      for (final child in children) {
        if (child.mutation != MutationKind.create &&
            (child.id == null || child.id == 0)) {
          throw SyncProtocolException('validation', '更新或删除子记录必须指定 ID');
        }
      }
      final table = type.rootTable;
      registry.require(table);
      final edit = Zone.current[AggregateEditSnapshot._zoneKey]
          as AggregateEditSnapshot?;
      if (edit != null && !identical(edit.session, this)) {
        throw SyncProtocolException('identity_mismatch', '表单所属会话已变化，请重新打开');
      }
      final resolved = id == null ? null : await _resolveId(table, id);
      final stageOffline =
          await _prepareWrite(onlineOnly: type.onlineOnly || requireOnline);
      if (type.onlineOnly && stageOffline) {
        throw SyncProtocolException('online_required', '此操作需要连接 MySQL，离线时不能执行');
      }
      late final SyncCommand command;
      late final int localId;
      await cache.transaction((txn) async {
        await txn.execute('PRAGMA defer_foreign_keys = ON');
        localId = resolved ?? await _allocateNamed(txn, table);
        final root = _ref(table, localId);
        final expected = <String, ExpectedVersion>{};
        final dependencies = <String>{};
        final blobs = <String>{};
        Future<void> expect(String ref, int? captured) async {
          final target = RowRef.parse(ref);
          final missing = await txn.query('app_local_row_state',
              where: 'table_name = ? AND record_id = ? AND is_deleted = ?',
              whereArgs: [target.table, target.id, localMissingRowState],
              limit: 1);
          if (missing.isNotEmpty) {
            throw SyncProtocolException('missing_business_row',
                '该记录在主库缺失，请先到设置处理：${target.table} ID ${target.id}');
          }
          final previous = await _openDependencies(txn, ref);
          final parsed = RowRef.parse(ref);
          final editKey = edit?.key(parsed.table, parsed.id);
          final capturedOperation =
              editKey == null ? null : edit?.priorOperations[editKey];
          if (editKey != null &&
              previous.isNotEmpty &&
              previous.last != capturedOperation) {
            throw SyncProtocolException(
                'version_conflict', '表单打开后本地记录已被修改，请保留输入并重新打开表单');
          }
          dependencies.addAll(previous);
          if (capturedOperation != null || previous.isNotEmpty) {
            expected[ref] = ExpectedVersion.previousOperation(
                operationId: capturedOperation ?? previous.last, rowRef: ref);
          } else {
            final states = await txn.query('app_local_row_state',
                where: 'table_name = ? AND record_id = ?',
                whereArgs: [parsed.table, parsed.id]);
            final key = edit?.key(parsed.table, parsed.id);
            final revision = captured ??
                (key == null ? null : edit?.revisions[key]) ??
                (states.isEmpty ? 0 : states.single['revision'] as int);
            expected[ref] = ExpectedVersion.server(revision);
          }
        }

        Future<Map<String, Object?>> prepare(
            String table, Map<String, Object?> input,
            {int? existingId}) async {
          final result = <String, Object?>{};
          final key = existingId == null ? null : edit?.key(table, existingId);
          final original = key == null ? null : edit?.rows[key];
          for (final entry in input.entries) {
            if (entry.key == 'id' || entry.key.startsWith('_sync_')) continue;
            // 创建信息不是编辑字段，不能随表单重建或追加明细被覆盖。
            if (existingId != null &&
                (entry.key == 'created_at' ||
                    entry.key == 'created_by_doctor')) {
              continue;
            }
            final column = registry.require(table)[entry.key];
            if (column == null) {
              throw SyncProtocolException(
                  'validation', '$table.${entry.key} 不在协议结构内');
            }
            var value = entry.value;
            Object? comparable(Object? raw) {
              if (raw != null &&
                  (column.logicalType == 'datetime' ||
                      column.logicalType == 'date' ||
                      entry.key == 'created_at' ||
                      entry.key == 'updated_at')) {
                final date = DateTimeFormatter.fromStored(raw);
                return column.logicalType == 'date'
                    ? DateTime(date.year, date.month, date.day)
                    : date;
              }
              if (column.logicalType == 'float' && raw is num) {
                return raw.toDouble().toString();
              }
              if (column.isDecimal && raw is num) {
                return raw.toStringAsFixed(column.scale ?? 2);
              }
              if (raw is List<int>) return sha256Hex(raw);
              return raw;
            }

            if (entry.key != 'updated_at' &&
                original != null &&
                original.containsKey(entry.key) &&
                comparable(value) == comparable(original[entry.key])) {
              continue;
            }
            if (column.logicalType == 'float' && value is num) {
              if (!value.isFinite) {
                throw SyncProtocolException('validation', '浮点金额必须是有限数值');
              }
              value = value.toDouble().toString();
            }
            if (column.isDecimal && value is num) {
              value = value.toStringAsFixed(column.scale ?? 2);
            }
            if (column.logicalType == 'date' &&
                value is String &&
                value.length == 19) {
              value = value.substring(0, 10);
            }
            if (column.isReference && value is int) {
              final reference = column.references;
              if (reference == null) {
                throw SyncProtocolException('validation', '外键缺少目标表');
              }
              final target = reference.split('.').first;
              final maps = await txn.query('app_local_id_map',
                  where: 'table_name = ? AND temporary_id = ?',
                  whereArgs: [target, value]);
              if (maps.isNotEmpty) value = maps.single['server_id'];
              value = <String, Object?>{'ref': _ref(target, value as int)};
            }
            if (value is Map && value['ref'] is String) {
              dependencies
                  .addAll(await _openDependencies(txn, value['ref'] as String));
            }
            if (column.isBlob && value is List<int>) {
              final bytes = Uint8List.fromList(value);
              final hash = sha256Hex(bytes);
              await txn.insert(
                  'app_local_blobs',
                  {
                    'blob_sha256': hash,
                    'byte_length': bytes.length,
                    'bytes': bytes
                  },
                  conflictAlgorithm: ConflictAlgorithm.ignore);
              blobs.add(hash);
              value = <String, Object?>{'sha256': hash, 'length': bytes.length};
            }
            result[entry.key] = value;
          }
          return result;
        }

        if (kind != MutationKind.create) await expect(root, expectedRevision);
        final values = await prepare(table, fields,
            existingId: kind == MutationKind.create ? null : localId);
        if (type == CommandType.financialSave ||
            type == CommandType.purchaseSave) {
          values.remove('total_quantity');
          values.remove('total_amount');
        }
        final childChanges = <String, List<ChildMutation>>{};
        for (final child in children) {
          final childId = child.id == null
              ? await _allocateNamed(txn, child.table)
              : child.id as int;
          final maps = await txn.query('app_local_id_map',
              where: 'table_name = ? AND temporary_id = ?',
              whereArgs: [child.table, childId]);
          final actual =
              maps.isEmpty ? childId : maps.single['server_id'] as int;
          final ref = _ref(child.table, actual);
          if (child.mutation != MutationKind.create) {
            await expect(ref, child.expectedRevision);
          }
          final childFields = await prepare(child.table, child.fields,
              existingId:
                  child.mutation == MutationKind.create ? null : actual);
          for (final column in registry.require(child.table).columns) {
            if (column.references == '$table.id') {
              childFields[column.name] = {'ref': root};
            }
          }
          childChanges.putIfAbsent(child.table, () => []).add(ChildMutation(
              ref: ref, mutationKind: child.mutation, fields: childFields));
        }
        final members = <String>[...?expectedMembers];
        if (expectedMembers == null &&
            (kind == MutationKind.delete ||
                type == CommandType.financialDeleteItemAndCleanup ||
                type == CommandType.purchaseDeleteItemAndCleanup)) {
          for (final candidate in registry.tables) {
            for (final column in candidate.columns) {
              if (column.references != '$table.id') continue;
              for (final row in await txn.query(candidate.name,
                  columns: ['id'],
                  where: '${column.name} = ?',
                  whereArgs: [localId])) {
                members.add(_ref(candidate.name, row['id'] as int));
              }
            }
          }
        }
        for (final member in members) {
          dependencies.addAll(await _openDependencies(txn, member));
        }
        command = SyncCommand(
            protocolVersion: protocolVersion,
            databaseUuid: databaseUuid,
            deviceId: deviceId,
            operationId: newSyncHexId(),
            actorUserId: actorUserId,
            commandType: type,
            payload: SyncPayload(
                schemaVersion: schemaVersion,
                rootRef: root,
                mutationKind: kind,
                fields: values,
                children: childChanges,
                expectedRows: expected,
                expectedMembers: members,
                blobRefs: blobs.toList(),
                dependencies: dependencies.toList()));
        await _persistCommand(txn, command,
            stageOffline ? 'pending' : 'prepared', stageOffline ? 1 : 0);
        for (final dependency in dependencies) {
          await txn.insert('app_local_dependencies', {
            'operation_id': command.operationId,
            'depends_on_operation_id': dependency
          });
        }
        if (stageOffline) {
          await _authorizeEmergency(command, db: txn);
          await _applyLocalCommand(txn, command);
        }
      });
      if (stageOffline) {
        await _refreshEmergencyCount();
        _notifyStateChanged();
        return localId;
      }
      try {
        await _checkOnlineDependencies(command);
        await cache.update('app_local_outbox', {'status': 'sending'},
            where: 'operation_id = ?', whereArgs: [command.operationId]);
        final receipt = await executor.execute(command);
        await _acknowledge(command.operationId, receipt);
      } on SyncProtocolException catch (error) {
        if (error.code == 'version_conflict' ||
            error.code == 'permission_denied') {
          final tasks = await cache.query('app_local_outbox',
              where: 'operation_id = ?', whereArgs: [command.operationId]);
          await _keepConflict(tasks.single, error);
        } else {
          await cache.update('app_local_outbox',
              {'status': 'rejected', 'error_code': error.code},
              where: 'operation_id = ?', whereArgs: [command.operationId]);
        }
        rethrow;
      } catch (error) {
        if (!isSyncConnectionFailure(error)) rethrow;
        throw _unknownCommit(error);
      }
      await _convergeAfterCommit();
      _notifyStateChanged();
      return _resolveId(table, localId);
    });
  }
}
