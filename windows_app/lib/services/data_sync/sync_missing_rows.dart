part of 'patient_sync_session.dart';

// 仅本机行状态使用 2：主库仍有未删除版本，但业务行缺失；绝不上传该值。
const localMissingRowState = 2;
const legacyMissingRowMessage = '版本存在但业务行缺失';

class MissingSyncRow {
  const MissingSyncRow(this.table, this.id, this.revision);
  final String table;
  final int id;
  final int revision;
  String get ref => RowRef.server(table, id).wire;
  String get label =>
      '${syncTableLabel(table)} · 业务表 $table · ID $id\n同步版本索引：存在，版本 $revision，登记为未删除；业务表对应行：缺失。';
  Map<String, Object?> get state => {
        'table_name': table,
        'record_id': id,
        'revision': revision,
        'is_deleted': localMissingRowState,
      };
  static MissingSyncRow fromState(Map<String, Object?> row) {
    final table = row['table_name'];
    final id = row['record_id'];
    final revision = row['revision'];
    if (table is! String ||
        id is! int ||
        id <= 0 ||
        revision is! int ||
        revision <= 0) {
      throw SyncProtocolException('schema_mismatch', '异常行版本格式无效');
    }
    return MissingSyncRow(table, id, revision);
  }
}

extension MissingSyncRows on PatientSyncSession {
  Future<void> _inspectMissingRows() => SyncRuntime.instance.enqueue(() async {
        if (!authenticatedForMaintenance || offline || repairPending) {
          throw SyncProtocolException('not_ready', '请登录并连接主库，完成未结束的恢复后再核对。');
        }
        final previous = await listMissingRows();
        final indexed = <String>{};
        final missing = await store.readCommitted((tx) async {
          final meta = await tx.lockMeta();
          if (meta.databaseUuid != databaseUuid ||
              meta.protocolVersion != protocolVersion ||
              meta.schemaVersion != schemaVersion) {
            throw SyncProtocolException(
                'identity_mismatch', '主库身份或协议结构与本机副本不一致，未核对缺失行。');
          }
          final live = <String, List<MissingSyncRow>>{};
          for (final state in await tx.listRowStates()) {
            indexed.add(MissingSyncRow.fromState(state).ref);
            if (state['is_deleted'] == 1) continue;
            if (state['is_deleted'] != 0) {
              throw SyncProtocolException('schema_mismatch', '主库版本索引的删除状态无效。');
            }
            final row = MissingSyncRow.fromState(state);
            registry.require(row.table);
            live.putIfAbsent(row.table, () => []).add(row);
          }
          final result = <MissingSyncRow>[];
          for (final entry in live.entries) {
            final table = registry.require(entry.key);
            // 只取 ID，避免核对索引时下载业务字段和图片。
            final ids = {
              for (final row in await tx.listRowsExcluding(entry.key, {
                for (final column in table.columns)
                  if (column.name != 'id') column.name,
              }))
                row['id'],
            };
            result.addAll(entry.value.where((row) => !ids.contains(row.id)));
          }
          return result;
        });
        await cache.transaction((txn) async {
          for (final row
              in previous.where((row) => !indexed.contains(row.ref))) {
            await txn.delete('app_local_row_state',
                where: 'table_name = ? AND record_id = ? AND is_deleted = ?',
                whereArgs: [row.table, row.id, localMissingRowState]);
          }
          for (final row in missing) {
            await txn.insert('app_local_row_state', row.state,
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        });
        final current = missing.map((row) => row.ref).toSet();
        // 已恢复或已有删除标记的异常，沿用增量应用规则更新本机业务行和版本。
        if (previous.any((row) => !current.contains(row.ref))) await converge();
        _notifyStateChanged();
      });

  Future<List<MissingSyncRow>> listMissingRows() async => [
        for (final row in await cache.query('app_local_row_state',
            where: 'is_deleted = ?',
            whereArgs: [localMissingRowState],
            orderBy: 'table_name, record_id'))
          MissingSyncRow.fromState(row),
      ];

  Future<void> deleteMissingIndexes(List<MissingSyncRow> confirmed) =>
      SyncRuntime.instance.enqueue(() async {
        if (!authenticatedForMaintenance || offline || repairPending) {
          throw SyncProtocolException('not_ready', '请登录并恢复主库连接，完成未结束的恢复后处理');
        }
        if (confirmed.isEmpty ||
            confirmed.map((r) => r.ref).toSet().length != confirmed.length) {
          throw SyncProtocolException('validation', '处理范围为空或重复');
        }
        final held = await heldRowKeys();
        if (confirmed.any((r) => held.contains('${r.table}:${r.id}'))) {
          throw SyncProtocolException('not_ready', '异常记录仍有本机待回传修改，请先处理相关任务');
        }
        final current = {
          for (final row in await listMissingRows()) row.ref: row.revision
        };
        for (final row in confirmed) {
          registry.require(row.table);
          if (current[row.ref] != row.revision) {
            throw SyncProtocolException('version_conflict', '异常范围已变化，请刷新后重新确认');
          }
        }
        final command = SyncCommand(
            protocolVersion: protocolVersion,
            databaseUuid: databaseUuid,
            deviceId: deviceId,
            operationId: newSyncHexId(),
            actorUserId: actorUserId,
            commandType: CommandType.syncDeleteMissingIndexes,
            payload: SyncPayload(
                schemaVersion: schemaVersion,
                rootRef: confirmed.first.ref,
                mutationKind: MutationKind.update,
                fields: const {},
                children: const {},
                expectedRows: {
                  for (final row in confirmed)
                    row.ref: ExpectedVersion.server(row.revision)
                },
                expectedMembers: const [],
                blobRefs: const [],
                dependencies: const []));
        await executor.execute(command);
        await cache.transaction((txn) async {
          for (final row in confirmed) {
            await txn.delete('app_local_row_state',
                where: 'table_name = ? AND record_id = ? AND is_deleted = ?',
                whereArgs: [row.table, row.id, localMissingRowState]);
          }
        });
        await converge();
        _notifyStateChanged();
      });
}
