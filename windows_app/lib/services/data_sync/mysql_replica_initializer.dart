import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'mysql_replica_path.dart';
import 'patient_sync_session.dart';
import 'replica_database_factory.dart';
import 'replica_initialization_files.dart';
import 'sync_authorization.dart';
import 'sync_protocol.dart';
import 'primary_store.dart';
import 'sync_runtime.dart';
import 'sync_session_factory.dart';

class ReplicaInitializationResult {
  const ReplicaInitializationResult(this.path, {required this.cleanupPending});
  final String path;
  final bool cleanupPending;
  String get message => cleanupPending
      ? '本机副本已初始化，请完整重启应用；旧文件清理将在启动时重试。'
      : '本机副本已初始化，请完整重启应用后使用。';
}

/// 强制初始化只读主库，从空文件发布快照；绝不执行旧副本的回传链。
class MysqlReplicaInitializer {
  const MysqlReplicaInitializer({this.onPhase});
  final PhaseHook? onPhase;

  Future<({String source, String destination, String configuration})> _target(
      PatientSyncSession session) async {
    final runtime = SyncRuntime.instance;
    if (runtime.configurationRequiresRestart ||
        !identical(runtime.session, session) ||
        !session.authenticatedForMaintenance) {
      throw SyncProtocolException('not_ready', '当前连接或登录状态已变化，请重新打开页面');
    }
    final directory = SyncSessionFactory.configDirectory;
    if (directory == null) {
      throw SyncProtocolException('not_ready', '当前 MySQL 配置不可用');
    }
    final configuration =
        await File(p.join(directory, SyncProfileV2.fileName)).readAsString();
    final raw = jsonDecode(configuration);
    if (raw is! Map ||
        raw['profile_version'] != 2 ||
        raw['selected_source'] != 'mysql_primary' ||
        raw['primary_kind'] != 'mysql' ||
        raw['mysql_database_uuid'] != session.databaseUuid ||
        raw['device_id'] != session.deviceId) {
      throw SyncProtocolException('identity_mismatch', '当前配置与本机副本身份不符，禁止初始化');
    }
    final dataDirectory = raw['data_directory'];
    final mysql = raw['mysql'];
    final name = mysql is Map ? mysql['database'] : null;
    if (dataDirectory is! String ||
        !p.isAbsolute(dataDirectory) ||
        name is! String ||
        name.trim().isEmpty) {
      throw SyncProtocolException('validation', 'MySQL 副本目录或数据库名称无效');
    }
    final source = await resolveMysqlReplicaPath(
        dataDirectory: dataDirectory,
        databaseUuid: session.databaseUuid,
        databaseName: name);
    if (!p.equals(p.normalize(p.absolute(session.cache.path)),
            p.normalize(p.absolute(source))) ||
        await FileSystemEntity.type(source, followLinks: false) !=
            FileSystemEntityType.file) {
      throw SyncProtocolException('identity_mismatch', '本机副本位置已变化，禁止替换其他文件');
    }
    return (
      source: source,
      destination:
          newMysqlReplicaPath(dataDirectory, session.databaseUuid, name),
      configuration: configuration,
    );
  }

  Future<ReplicaInitializationResult> initialize(
    PatientSyncSession session, {
    required bool confirmed,
  }) =>
      SyncRuntime.instance.enqueue(() async {
        if (!confirmed) {
          throw SyncProtocolException('validation', '必须明确确认丢弃本机修改后才能初始化');
        }
        final target = await _target(session);
        final actorId = session.actorUserId;
        // 不读取旧任务、不应用旧回执；只核验当前主库身份与当前登录账号。
        await session.store.readCommitted((tx) async {
          final meta = await tx.lockMeta();
          if (meta.databaseUuid != session.databaseUuid ||
              meta.protocolVersion != protocolVersion ||
              meta.schemaVersion != schemaVersion) {
            throw SyncProtocolException(
                'identity_mismatch', 'MySQL 身份或协议不符，原副本已保留');
          }
          await loadActor(tx, actorId);
        });
        final workspace =
            await Directory(p.dirname(p.dirname(target.destination)))
                .createTemp('.initialize_${session.databaseUuid}_');
        Database? staged;
        try {
          final candidatePath =
              p.join(workspace.path, p.basename(target.destination));
          staged = await ReplicaDatabaseFactory(session.registry)
              .createEmpty(candidatePath);
          final candidate = PatientSyncSession(
              store: session.store,
              cache: staged,
              databaseUuid: session.databaseUuid,
              deviceId: session.deviceId,
              actorUserId: actorId,
              registry: session.registry,
              reconnectSeconds: session.reconnectSeconds);
          await candidate.publishInitialSnapshot();
          await staged.close();
          staged = null;
          await validateInitializedReplica(candidatePath, session.databaseUuid,
              deviceId: session.deviceId);
          await onPhase?.call('candidate_ready');
          final checked = await _target(session);
          if (actorId != session.actorUserId ||
              checked.configuration != target.configuration ||
              checked.source != target.source ||
              checked.destination != target.destination) {
            throw SyncProtocolException(
                'identity_mismatch', '初始化期间账号或配置已变化，原副本已保留');
          }

          final runtime = SyncRuntime.instance;
          runtime.configurationRequiresRestart = true;
          runtime.requiresConfiguredSession = true;
          runtime.stopAutoSync();
          runtime.coordinator.stopReconnect();
          runtime.notifyStatusChanged();
          await session.close();
          runtime.session = null;
          final cleanupPending = await replaceInitializedReplica(
              source: target.source,
              destination: target.destination,
              candidate: candidatePath,
              databaseUuid: session.databaseUuid,
              deviceId: session.deviceId,
              onPhase: onPhase);
          final result = ReplicaInitializationResult(target.destination,
              cleanupPending: cleanupPending);
          runtime.lastMessage = result.message;
          runtime.notifyStatusChanged();
          return result;
        } finally {
          await staged?.close();
          if (await workspace.exists()) await workspace.delete(recursive: true);
        }
      });
}
