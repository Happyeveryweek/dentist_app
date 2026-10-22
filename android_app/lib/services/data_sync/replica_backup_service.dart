import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'patient_sync_session.dart';
import 'replica_database_factory.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'backup_file_name.dart';

/// Full SQLite snapshots include queue, contexts, BLOBs, receipts and repairs.
class ReplicaBackupService {
  Future<String> backup(
    PatientSyncSession session,
    String directory, {
    DateTime? createdAt,
    Set<String> reservedNames = const {},
  }) => SyncRuntime.instance.enqueue(
    () => _backup(
      session,
      directory,
      createdAt: createdAt,
      reservedNames: reservedNames,
    ),
  );

  Future<String> _backup(
    PatientSyncSession session,
    String directory, {
    DateTime? createdAt,
    Set<String> reservedNames = const {},
  }) async {
    final file = File(
      await nextBackupFilePath(
        directory,
        'replica',
        createdAt ?? DateTime.now(),
        reservedNames: reservedNames,
      ),
    );
    await file.parent.create(recursive: true);
    if (await file.exists()) {
      throw SyncProtocolException('validation', '备份目标已存在');
    }
    await session.cache.execute('VACUUM INTO ?', [file.path]);
    final bytes = await file.readAsBytes();
    final manifest = {
      'manifest_id': 'mysql_replica_v1',
      'format_version': 1,
      'database_uuid': session.databaseUuid,
      'device_id': session.deviceId,
      'schema_version': schemaVersion,
      'protocol_version': protocolVersion,
      'size_bytes': bytes.length,
      'sha256': sha256Hex(bytes),
      'state': (await session.cache.query('app_local_sync_state')).single,
      'tasks': await session.cache.query(
        'app_local_outbox',
        columns: ['operation_id', 'status', 'actor_user_id'],
        orderBy: 'local_seq',
      ),
      'repairs': await session.cache.query(
        'app_local_repairs',
        columns: ['repair_id', 'phase'],
        orderBy: 'repair_id',
      ),
    };
    await File(
      '${file.path}.manifest.json',
    ).writeAsString(jsonEncode(manifest), flush: true);
    await inspect(session, file.path);
    return file.path;
  }

  Future<Map<String, Object?>> inspect(
    PatientSyncSession session,
    String filePath,
  ) async {
    final file = File(filePath);
    final manifestFile = File('$filePath.manifest.json');
    if (!await file.exists() || !await manifestFile.exists()) {
      throw SyncProtocolException('validation', '缺少完整备份或 manifest');
    }
    final raw = jsonDecode(await manifestFile.readAsString());
    if (raw is! Map ||
        raw['manifest_id'] != 'mysql_replica_v1' ||
        raw['format_version'] != 1 ||
        raw['database_uuid'] != session.databaseUuid ||
        raw['device_id'] != session.deviceId ||
        raw['schema_version'] != schemaVersion ||
        raw['protocol_version'] != protocolVersion) {
      throw SyncProtocolException('identity_mismatch', '备份类型、数据库、设备或协议版本不符');
    }
    final bytes = await file.readAsBytes();
    if (raw['size_bytes'] != bytes.length ||
        raw['sha256'] != sha256Hex(bytes)) {
      throw SyncProtocolException('validation', '备份长度或哈希不符');
    }
    final db = await ReplicaDatabaseFactory(
      session.registry,
    ).openPreflightReadOnly(filePath);
    try {
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.single.values.single != 'ok') {
        throw SyncProtocolException('validation', 'SQLite 完整性检查失败');
      }
      if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw SyncProtocolException('validation', '备份外键不完整');
      }
      final state = await db.query('app_local_sync_state');
      if (state.length != 1 ||
          state.single['database_uuid'] != session.databaseUuid ||
          state.single['device_id'] != session.deviceId ||
          state.single['schema_version'] != schemaVersion ||
          state.single['protocol_version'] != protocolVersion) {
        throw SyncProtocolException('identity_mismatch', '文件内部身份与 manifest 不符');
      }
      if (canonicalJson(raw['state']) != canonicalJson(state.single) ||
          canonicalJson(raw['tasks']) !=
              canonicalJson(
                await db.query(
                  'app_local_outbox',
                  columns: ['operation_id', 'status', 'actor_user_id'],
                  orderBy: 'local_seq',
                ),
              ) ||
          canonicalJson(raw['repairs']) !=
              canonicalJson(
                await db.query(
                  'app_local_repairs',
                  columns: ['repair_id', 'phase'],
                  orderBy: 'repair_id',
                ),
              )) {
        throw SyncProtocolException(
          'validation',
          'manifest 的游标、任务或恢复摘要与备份内部不符',
        );
      }
      for (final blob in await db.query('app_local_blobs')) {
        final data = blob['bytes'];
        if (data is! List<int> ||
            data.length != blob['byte_length'] ||
            sha256Hex(data) != blob['blob_sha256']) {
          throw SyncProtocolException('validation', '任务图片哈希不符');
        }
      }
      for (final task in await db.query('app_local_outbox')) {
        if (task['database_uuid'] != session.databaseUuid ||
            task['device_id'] != session.deviceId) {
          throw SyncProtocolException('identity_mismatch', '任务身份不符');
        }
        // Decode every payload before any overwrite. Operation IDs stay unchanged.
        final wire = jsonDecode(task['payload_json'] as String) as Map;
        final payload = SyncPayload.parse(wire['payload']);
        final command = SyncCommand(
          protocolVersion: task['protocol_version'] as int,
          databaseUuid: session.databaseUuid,
          deviceId: session.deviceId,
          operationId: task['operation_id'] as String,
          actorUserId: task['actor_user_id'] as int,
          commandType: CommandType.parse(wire['command_type'] as String),
          payload: payload,
        );
        if (command.payloadHash != task['payload_hash']) {
          throw SyncProtocolException('validation', '任务内容哈希不符');
        }
        for (final hash in payload.blobRefs) {
          if ((await db.query(
                'app_local_blobs',
                where: 'blob_sha256 = ?',
                whereArgs: [hash],
              )).length !=
              1) {
            throw SyncProtocolException('validation', '任务缺少图片');
          }
        }
      }
      return Map<String, Object?>.from(raw);
    } finally {
      await db.close();
    }
  }

  Future<String> restore(
    PatientSyncSession session,
    String filePath, {
    required bool confirmed,
  }) => SyncRuntime.instance.enqueue(() async {
    if (!confirmed) throw SyncProtocolException('validation', '必须确认完整恢复计划');
    if (path.equals(
      path.normalize(filePath),
      path.normalize(session.cache.path),
    )) {
      throw SyncProtocolException('validation', '不能用当前文件恢复自身');
    }
    final manifest = await inspect(session, filePath);
    if (!session.authenticatedForMaintenance) {
      throw SyncProtocolException('permission_denied', '请先以原账号登录并确认恢复计划');
    }
    final active = await session.cache.query(
      'app_local_outbox',
      where: activeOutboxWhere,
      limit: 1,
    );
    if (active.isNotEmpty || session.repairPending) {
      throw SyncProtocolException('not_ready', '当前仍有任务或恢复草稿，禁止覆盖');
    }
    final target = session.cache.path;
    final previous = await _backup(session, path.dirname(target));
    final stage = File('$target.restore_${newSyncHexId()}');
    await File(filePath).copy(stage.path);
    // Check the staged file against the inspected bytes; the source may change.

    if (sha256Hex(await stage.readAsBytes()) != manifest['sha256']) {
      throw SyncProtocolException('validation', '恢复源在检查后变化');
    }
    SyncRuntime.instance.configurationRequiresRestart = true;
    SyncRuntime.instance.coordinator.stopReconnect();
    await session.close();
    SyncRuntime.instance.session = null;
    for (final suffix in ['-wal', '-journal']) {
      final sidecar = File('$target$suffix');
      if (await sidecar.exists() && await sidecar.length() != 0) {
        throw SyncProtocolException('not_ready', '数据库未完成关闭，未覆盖；请重启。恢复前备份已保留');
      }
    }
    final original = File('$target.before_restore_${newSyncHexId()}');
    await File(target).rename(original.path);
    try {
      await stage.rename(target);
    } catch (_) {
      await original.rename(target);
      rethrow;
    }
    SyncRuntime.instance.lastMessage = '完整副本已恢复，请重启并以原账号登录，任务沿用原操作号';
    return previous;
  });
}
