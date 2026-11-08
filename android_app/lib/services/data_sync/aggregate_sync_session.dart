part of 'patient_sync_session.dart';

class SavedOperationCapture {
  String? operationId;
  String? status;
  String? errorCode;
  String table = '';
  int? localId;
  int localApplied = 0;

  void copyFrom(SavedOperationCapture other) {
    operationId = other.operationId;
    status = other.status;
    errorCode = other.errorCode;
    table = other.table;
    localId = other.localId;
    localApplied = other.localApplied;
  }
}

/// A form owns this immutable view even if an automatic pull refreshes the cache.
class AggregateEditSnapshot {
  AggregateEditSnapshot._(
    this.session,
    this.rows,
    this.revisions,
    this.priorOperations,
  );
  static final _zoneKey = Object();
  final PatientSyncSession session;
  final Map<String, Map<String, Object?>> rows;
  final Map<String, int> revisions;
  final Map<String, String?> priorOperations;

  static Future<AggregateEditSnapshot> capture(
    PatientSyncSession session, {
    Map<String, Map<String, Object?>> displayedRows = const {},
    Set<String> childTables = const {},
  }) async {
    if (session.replicaRefreshPending) {
      throw SyncProtocolException('not_ready', '主库已保存，本地副本尚未更新，请先同步后重新打开编辑页面');
    }
    // New forms have no existing edit baseline. Their references are checked
    // by saveAggregate when the user saves, without locking the cache on open.
    if (displayedRows.isEmpty) {
      return AggregateEditSnapshot._(session, const {}, const {}, const {});
    }
    return session.cache.transaction((txn) async {
      final rows = <String, Map<String, Object?>>{};
      final revisions = <String, int>{};
      final operations = <String, String?>{};
      final capturedIds = <String, Map<int, String>>{};
      final dependencies = await session._readOpenDependencies(txn);

      List<String> columns(SyncTable table) => [
        for (final column in table.columns)
          if (!column.isBlob) column.name,
      ];

      void include(
        SyncTable table,
        Map<String, Object?> row, {
        String? displayedKey,
      }) {
        final id = row['id'];
        if (id is! int) {
          throw SyncProtocolException('protocol_error', '编辑记录缺少有效 ID');
        }
        final key = displayedKey ?? '${table.name}:$id';
        final source = displayedRows[key] ?? row;
        rows[key] = Map.unmodifiable({
          for (final column in table.columns)
            if (!column.isBlob && source.containsKey(column.name))
              column.name: source[column.name],
        });
        capturedIds.putIfAbsent(table.name, () => {})[id] = key;
        operations[key] = dependencies[session._ref(table.name, id)];
      }

      for (final entry in displayedRows.entries) {
        final parts = entry.key.split(':');
        final id = parts.length == 2 ? int.tryParse(parts[1]) : null;
        if (id == null) {
          throw SyncProtocolException('validation', '编辑记录标识无效');
        }
        final table = session.registry.require(parts.first);
        var actualId = id;
        if (id < 0) {
          final mapped = await txn.query(
            'app_local_id_map',
            columns: ['server_id'],
            where: 'table_name = ? AND temporary_id = ?',
            whereArgs: [table.name, id],
          );
          if (mapped.isNotEmpty) actualId = mapped.single['server_id'] as int;
        }
        final current = await txn.query(
          table.name,
          columns: columns(table),
          where: 'id = ?',
          whereArgs: [actualId],
          limit: 1,
        );
        if (current.isEmpty) {
          throw SyncProtocolException('version_conflict', '记录已不存在，请刷新后重新打开表单');
        }
        include(table, current.single, displayedKey: entry.key);
        for (final name in childTables) {
          final child = session.registry.require(name);
          final links = child.columns.where(
            (column) => column.references == '${table.name}.id',
          );
          if (links.isEmpty) {
            throw SyncProtocolException('validation', '编辑明细与主记录没有关联');
          }
          for (final row in await txn.query(
            child.name,
            columns: columns(child),
            where: links.map((column) => '${column.name} = ?').join(' OR '),
            whereArgs: [for (final _ in links) actualId],
          )) {
            include(child, row);
          }
        }
      }
      // Keep the version read in the same transaction, limited to captured IDs.
      // Leave room below SQLite's variable limit for the table-name parameter.
      const idsPerQuery = 500;
      for (final entry in capturedIds.entries) {
        final ids = entry.value.keys.toList();
        for (var start = 0; start < ids.length; start += idsPerQuery) {
          final batch = ids.skip(start).take(idsPerQuery).toList();
          for (final state in await txn.query(
            'app_local_row_state',
            columns: ['record_id', 'revision'],
            where:
                'table_name = ? AND record_id IN (${batch.map((_) => '?').join(',')})',
            whereArgs: [entry.key, ...batch],
          )) {
            final key = entry.value[state['record_id']];
            if (key != null) revisions[key] = state['revision'] as int;
          }
        }
      }
      return AggregateEditSnapshot._(
        session,
        Map.unmodifiable(rows),
        Map.unmodifiable(revisions),
        Map.unmodifiable(operations),
      );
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
  const AggregateChildInput({
    required this.table,
    this.id,
    this.mutation = MutationKind.create,
    this.fields = const {},
    this.expectedRevision,
  });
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
          '_sync_revision': await _tableRevision(table, row['id'] as int),
        },
    ];
  }

  Future<int> resolveRowId(String table, int id) => _resolveId(table, id);

  Future<SavedOperationCapture?> findSavedOperation(String operationId) async {
    final rows = await cache.query(
      'app_local_outbox',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final raw = jsonDecode('${row['payload_json']}');
    if (raw is! Map) {
      throw SyncProtocolException('protocol_error', '原操作载荷无效');
    }
    final payload = raw['payload'];
    if (payload is! Map || payload['root_ref'] is! String) {
      throw SyncProtocolException('protocol_error', '原操作缺少记录引用');
    }
    final ref = RowRef.parse(payload['root_ref'] as String);
    final applied = row['local_applied'];
    return SavedOperationCapture()
      ..operationId = operationId
      ..status = row['status']?.toString()
      ..errorCode = row['error_code']?.toString()
      ..table = ref.table
      ..localId = ref.id
      ..localApplied = applied is int ? applied : 0;
  }

  /// 只释放尚未在本地落业务行、且已被明确拒绝的原操作，供同一操作号重试。
  Future<bool> releaseRejectedUnapplied(String operationId) {
    validateHexId(operationId, 'operation_id');
    return cache.transaction((txn) async {
      final rows = await txn.query(
        'app_local_outbox',
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      if (rows.length != 1) return false;
      final row = rows.single;
      if (row['status'] != 'rejected' || row['local_applied'] != 0) {
        return false;
      }
      await txn.delete(
        'app_local_outbox',
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      await txn.delete(
        'app_local_dependencies',
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      await txn.delete(
        'app_local_edit_contexts',
        where: 'context_id = ?',
        whereArgs: [operationId],
      );
      return true;
    });
  }

  Future<int> saveAggregate({
    required CommandType type,
    int? id,
    required Map<String, Object?> fields,
    List<AggregateChildInput> children = const [],
    MutationKind? mutation,
    int? expectedRevision,
    List<String>? expectedMembers,
    String? operationId,
    SavedOperationCapture? capture,
    bool requireOnline = false,
  }) {
    return SyncRuntime.instance.enqueue(() async {
      _requireWritable();
      if (operationId != null) {
        validateHexId(operationId, 'operation_id');
        final existing = await findSavedOperation(operationId);
        if (existing != null) {
          capture?.copyFrom(existing);
          final localId = existing.localId;
          if (localId == null) {
            throw SyncProtocolException('uncertain', '原操作已存在，但还不能定位业务记录，结果待核实');
          }
          return _resolveId(existing.table, localId);
        }
      }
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
      final edit =
          Zone.current[AggregateEditSnapshot._zoneKey]
              as AggregateEditSnapshot?;
      if (edit != null && !identical(edit.session, this)) {
        throw SyncProtocolException('identity_mismatch', '表单所属会话已变化，请重新打开');
      }
      final resolved = id == null ? null : await _resolveId(table, id);
      final stageOffline = await _prepareWrite(
        onlineOnly: type.onlineOnly || requireOnline,
      );
      if (type.onlineOnly && stageOffline) {
        throw SyncProtocolException('online_required', '此操作需要连接 MySQL，离线时不能执行');
      }
      late final SyncCommand command;
      late final int localId;
      void note(String status, {String? errorCode}) {
        final target = capture;
        if (target == null) return;
        target
          ..operationId = command.operationId
          ..status = status
          ..errorCode = errorCode
          ..table = table
          ..localId = localId;
      }

      await cache.transaction((txn) async {
        await txn.execute('PRAGMA defer_foreign_keys = ON');
        localId = resolved ?? await _allocateNamed(txn, table);
        final root = _ref(table, localId);
        final expected = <String, ExpectedVersion>{};
        final dependencies = <String>{};
        final blobs = <String>{};
        Future<void> expect(String ref, int? captured) async {
          final target = RowRef.parse(ref);
          final missing = await txn.query(
            'app_local_row_state',
            where: 'table_name = ? AND record_id = ? AND is_deleted = ?',
            whereArgs: [target.table, target.id, localMissingRowState],
            limit: 1,
          );
          if (missing.isNotEmpty) {
            throw SyncProtocolException(
              'missing_business_row',
              '该记录在主库缺失，请先到设置处理：${target.table} ID ${target.id}',
            );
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
              'version_conflict',
              '表单打开后本地记录已被修改，请保留输入并重新打开表单',
            );
          }
          dependencies.addAll(previous);
          if (capturedOperation != null || previous.isNotEmpty) {
            expected[ref] = ExpectedVersion.previousOperation(
              operationId: capturedOperation ?? previous.last,
              rowRef: ref,
            );
          } else {
            final states = await txn.query(
              'app_local_row_state',
              where: 'table_name = ? AND record_id = ?',
              whereArgs: [parsed.table, parsed.id],
            );
            final key = edit?.key(parsed.table, parsed.id);
            final revision =
                captured ??
                (key == null ? null : edit?.revisions[key]) ??
                (states.isEmpty ? 0 : states.single['revision'] as int);
            expected[ref] = ExpectedVersion.server(revision);
          }
        }

        Future<Map<String, Object?>> prepare(
          String table,
          Map<String, Object?> input, {
          int? existingId,
        }) async {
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
                'validation',
                '$table.${entry.key} 不在协议结构内',
              );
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
              final maps = await txn.query(
                'app_local_id_map',
                where: 'table_name = ? AND temporary_id = ?',
                whereArgs: [target, value],
              );
              if (maps.isNotEmpty) value = maps.single['server_id'];
              value = <String, Object?>{'ref': _ref(target, value as int)};
            }
            if (value is Map && value['ref'] is String) {
              dependencies.addAll(
                await _openDependencies(txn, value['ref'] as String),
              );
            }
            if (column.isBlob && value is List<int>) {
              final bytes = Uint8List.fromList(value);
              final hash = sha256Hex(bytes);
              await txn.insert('app_local_blobs', {
                'blob_sha256': hash,
                'byte_length': bytes.length,
                'bytes': bytes,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
              blobs.add(hash);
              value = <String, Object?>{'sha256': hash, 'length': bytes.length};
            }
            result[entry.key] = value;
          }
          return result;
        }

        if (kind != MutationKind.create) await expect(root, expectedRevision);
        final values = await prepare(
          table,
          fields,
          existingId: kind == MutationKind.create ? null : localId,
        );
        if (type == CommandType.financialSave ||
            type == CommandType.purchaseSave) {
          values.remove('total_quantity');
          values.remove('total_amount');
        }
        final childChanges = <String, List<ChildMutation>>{};
        for (final child in children) {
          final childId =
              child.id == null
                  ? await _allocateNamed(txn, child.table)
                  : child.id as int;
          final maps = await txn.query(
            'app_local_id_map',
            where: 'table_name = ? AND temporary_id = ?',
            whereArgs: [child.table, childId],
          );
          final actual =
              maps.isEmpty ? childId : maps.single['server_id'] as int;
          final ref = _ref(child.table, actual);
          if (child.mutation != MutationKind.create) {
            await expect(ref, child.expectedRevision);
          }
          final childFields = await prepare(
            child.table,
            child.fields,
            existingId: child.mutation == MutationKind.create ? null : actual,
          );
          for (final column in registry.require(child.table).columns) {
            if (column.references == '$table.id') {
              childFields[column.name] = {'ref': root};
            }
          }
          childChanges
              .putIfAbsent(child.table, () => [])
              .add(
                ChildMutation(
                  ref: ref,
                  mutationKind: child.mutation,
                  fields: childFields,
                ),
              );
        }
        final members = <String>[...?expectedMembers];
        if (expectedMembers == null &&
            (kind == MutationKind.delete ||
                type == CommandType.financialDeleteItemAndCleanup ||
                type == CommandType.purchaseDeleteItemAndCleanup)) {
          for (final candidate in registry.tables) {
            for (final column in candidate.columns) {
              if (column.references != '$table.id') continue;
              for (final row in await txn.query(
                candidate.name,
                columns: ['id'],
                where: '${column.name} = ?',
                whereArgs: [localId],
              )) {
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
          operationId: operationId ?? newSyncHexId(),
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
            dependencies: dependencies.toList(),
          ),
        );
        await _persistCommand(
          txn,
          command,
          stageOffline ? 'pending' : 'prepared',
          stageOffline ? 1 : 0,
        );
        for (final dependency in dependencies) {
          await txn.insert('app_local_dependencies', {
            'operation_id': command.operationId,
            'depends_on_operation_id': dependency,
          });
        }
        if (stageOffline) {
          await _authorizeEmergency(command, db: txn);
          await _applyLocalCommand(txn, command);
        }
      });
      if (stageOffline) {
        await _refreshEmergencyCount();
        note('pending');
        _notifyStateChanged();
        return localId;
      }
      try {
        await _checkOnlineDependencies(command);
        await cache.update(
          'app_local_outbox',
          {'status': 'sending'},
          where: 'operation_id = ?',
          whereArgs: [command.operationId],
        );
        final receipt = await executor.execute(command);
        await _acknowledge(command.operationId, receipt);
      } on SyncProtocolException catch (error) {
        final blocked =
            error.code == 'version_conflict' ||
            error.code == 'permission_denied';
        note(blocked ? 'blocked' : 'rejected', errorCode: error.code);
        if (blocked) {
          final tasks = await cache.query(
            'app_local_outbox',
            where: 'operation_id = ?',
            whereArgs: [command.operationId],
          );
          await _keepConflict(tasks.single, error);
        } else {
          await cache.update(
            'app_local_outbox',
            {'status': 'rejected', 'error_code': error.code},
            where: 'operation_id = ?',
            whereArgs: [command.operationId],
          );
        }
        rethrow;
      } catch (error) {
        if (!isSyncConnectionFailure(error)) rethrow;
        note('uncertain');
        throw _unknownCommit(error);
      }
      note('acknowledged');
      await _convergeAfterCommit();
      _notifyStateChanged();
      return _resolveId(table, localId);
    });
  }
}
