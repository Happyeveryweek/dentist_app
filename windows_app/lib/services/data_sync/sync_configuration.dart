import 'sync_structure_inspector.dart';
import 'sync_table_registry.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'patient_sync_session.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'sync_session_factory.dart';

class SyncConfigurationStore {
  SyncConfigurationStore(this.directory);
  final String directory;
  File get file => File(path.join(directory, SyncProfileV2.fileName));
  Future<Map<String, Object?>?> read() async {
    if (!await file.exists()) return null;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map ||
        decoded['profile_version'] != 2 ||
        !const {'mysql_primary', 'sqlite_standalone'}
            .contains(decoded['selected_source'])) {
      throw SyncProtocolException('validation', '数据源配置格式或版本无效，原文件未改');
    }
    return Map<String, Object?>.from(decoded);
  }

  Future<void> write(Map<String, Object?> value) async {
    if (value['profile_version'] != 2) {
      throw SyncProtocolException('validation', '配置版本错误');
    }
    final mysql = value['mysql'];
    if (mysql is Map && mysql.containsKey('password')) {
      throw SyncProtocolException('validation', '配置文件禁止保存密码副本');
    }
    await file.parent.create(recursive: true);
    final next = File('${file.path}.next');
    await next.writeAsString(jsonEncode(value), flush: true);
    if (await file.exists()) await file.copy('${file.path}.previous');
    await next.rename(file.path);
  }
}

typedef CredentialReader = Future<String> Function(String reference);
typedef CredentialWriter = Future<void> Function(
    String reference, String password);

class SyncConfigurationService {
  SyncConfigurationService(
      {required this.store,
      required this.readCredential,
      required this.writeCredential});
  final SyncConfigurationStore store;
  final CredentialReader readCredential;
  final CredentialWriter writeCredential;
  static const credentialReference = 'mysql_primary_v2';

  Future<String> testMysqlConnection(SyncMysqlTarget target, String username) async {
    final connection = await SyncSessionFactory.connectExplicitMysql(target)
        .timeout(connectionProbeTimeout);
    try {
      final meta = await connection.query('SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id=1');
      if (meta.length != 1 || meta.single['protocol_version'] != protocolVersion ||
          meta.single['schema_version'] != schemaVersion) {
        throw SyncProtocolException('schema_mismatch', '连接可达，但主库协议尚未就绪');
      }
      final uuid = meta.single['database_uuid'];
      if (uuid is! String) throw SyncProtocolException('identity_mismatch', '主库身份无效');
      validateHexId(uuid, 'database_uuid');
      final users = await connection.query('SELECT id FROM users WHERE username=?', [username]);
      if (users.length != 1) throw SyncProtocolException('permission_denied', '主库没有该应用登录账号');
      return '连接、主库身份和应用账号检查通过。尚未保存或切换数据源。';
    } finally { await connection.close(); }
  }

  Future<List<String>> inspectMysqlTarget(SyncMysqlTarget target) async {
    final connection = await SyncSessionFactory.connectExplicitMysql(target);
    try {
      return await SyncStructureInspector(SyncTableRegistry.instance)
          .inspectMysql(connection);
    } finally {
      await connection.close();
    }
  }

  Future<List<String>> inspectStandaloneTarget(String sqlitePath) async {
    if (!await File(sqlitePath).exists()) {
      throw SyncProtocolException('validation', '所选独立库不存在，未创建文件');
    }
    final db =
        await openDatabase(sqlitePath, readOnly: true, singleInstance: false);
    try {
      if ((await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name='app_local_outbox'"))
          .isNotEmpty) {
        return ['所选文件是 MySQL 副本，不能作为独立库'];
      }
      return await SyncStructureInspector(SyncTableRegistry.instance)
          .inspectSqlite(db);
    } finally {
      await db.close();
    }
  }

  Future<void> setReconnectInterval(int seconds) async {
    if (!reconnectIntervalSeconds.contains(seconds)) {
      throw SyncProtocolException('validation', '重连周期不在允许集合');
    }
    final raw = await store.read();
    if (raw == null) throw SyncProtocolException('not_ready', '请先完成数据源配置');
    await store.write({...raw, 'mysql_reconnect_interval_seconds': seconds});
    final session = SyncRuntime.instance.session;
    if (session is PatientSyncSession) session.changeReconnectInterval(seconds);
  }

  Future<void> selectMysql(
          {required SyncMysqlTarget target,
          int? actorUserId,
          String? loginUsername,
          required String dataDirectory,
          required String standalonePath}) =>
      SyncRuntime.instance.enqueue(() async {
        final current = SyncRuntime.instance.session;
        final old = await store.read();
        final connection = await SyncSessionFactory.connectExplicitMysql(target)
            .timeout(connectionProbeTimeout);
        late String uuid;
        try {
          final rows = await connection.query(
              'SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id = 1');
          if (rows.length != 1 ||
              rows.single['protocol_version'] != protocolVersion ||
              rows.single['schema_version'] != schemaVersion) {
            throw SyncProtocolException(
                'schema_mismatch', '目标库尚未完成协议迁移，请先执行经确认的迁移方案');
          }
          uuid = rows.single['database_uuid'] as String;
          validateHexId(uuid, 'database_uuid');
          final users = actorUserId != null
              ? await connection
                  .query('SELECT id FROM users WHERE id = ?', [actorUserId])
              : await connection.query(
                  'SELECT id FROM users WHERE username = ?', [loginUsername]);
          if (users.length != 1) {
            throw SyncProtocolException('permission_denied', '目标主库不存在指定登录账号');
          }
          actorUserId = users.single['id'] as int;
        } finally {
          await connection.close();
        }
        if (current is PatientSyncSession && current.databaseUuid != uuid) {
          await _requireNoTasks(current);
        }
        if (current is PatientSyncSession && current.repairPending) {
          throw SyncProtocolException('not_ready', '请先完成冲突恢复');
        }
        if (current == null && old?['mysql_database_uuid'] != uuid) {
          await _requireStoredReplicaSettled(old);
        }
        final oldDevice = old?['device_id'];
        final device =
            old?['mysql_database_uuid'] == uuid && oldDevice is String
                ? oldDevice
                : newSyncHexId();
        final interval = old?['mysql_reconnect_interval_seconds'];
        final seconds =
            interval is int && reconnectIntervalSeconds.contains(interval)
                ? interval
                : defaultReconnectIntervalSeconds;
        final profile = SyncProfileV2(
            databaseUuid: uuid,
            deviceId: device,
            actorUserId: actorUserId as int,
            reconnectSeconds: seconds,
            primaryKind: 'mysql',
            dataDirectory: dataDirectory,
            mysql: target);
        final raw = <String, Object?>{
          'profile_version': 2,
          'selected_source': 'mysql_primary',
          'mysql_database_uuid': uuid,
          'device_id': device,
          'actor_user_id': actorUserId,
          'mysql_reconnect_interval_seconds': seconds,
          'primary_kind': 'mysql',
          'data_directory': dataDirectory,
          'standalone_sqlite_path': standalonePath,
          'mysql': {
            'host': target.host,
            'port': target.port,
            'database': target.database,
            'user': target.user,
            'password_ref': credentialReference
          }
        };
        final previousPassword = await readCredential(credentialReference);
        SyncRuntime.instance.configurationRequiresRestart = true;
        SyncRuntime.instance.requiresConfiguredSession = true;
        SyncRuntime.instance.coordinator.stopReconnect();
        if (current != null) await current.close();
        SyncRuntime.instance.session = null;
        PatientSyncSession? candidate;
        try {
          candidate = await SyncSessionFactory.openProfile(profile);
          await writeCredential(credentialReference, target.password);
          await store.write(raw);
          SyncRuntime.instance.bindSession(candidate);
          SyncRuntime.instance.requiresConfiguredSession = true;
          SyncRuntime.instance.configurationRequiresRestart = true;
          SyncRuntime.instance.notifyStatusChanged();
        } catch (error) {
          await candidate?.close();
          await writeCredential(credentialReference, previousPassword);
          // No cache or tasks are deleted. Reopening a prior profile is explicit at restart.
          SyncRuntime.instance.lastMessage = '配置未切换，原配置及缓存保留，请重新启动后重试';
          rethrow;
        }
      });

  Future<void> selectStandalone(String sqlitePath) =>
      SyncRuntime.instance.enqueue(() async {
        final file = File(sqlitePath);
        if (sqlitePath.isEmpty ||
            !await file.exists() ||
            path.split(path.normalize(sqlitePath)).contains('mysql_cache')) {
          throw SyncProtocolException(
              'validation', '必须选择已有独立 SQLite，不能选择 MySQL 缓存');
        }
        final priorProfile = await store.read();
        final current = SyncRuntime.instance.session;
        if (current is PatientSyncSession) await _requireNoTasks(current);
        if (current == null) await _requireStoredReplicaSettled(priorProfile);
        final db = await openDatabase(sqlitePath,
            readOnly: true, singleInstance: false);
        try {
          final local = await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'app_local_%'");
          final business = await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('users','patients')");
          if (business.length != 2) {
            throw SyncProtocolException(
                'schema_mismatch', '所选文件缺少 users 或 patients 业务表');
          }
          if (local.isNotEmpty) {
            throw SyncProtocolException('identity_mismatch', '离线副本不能作为独立库');
          }
        } finally {
          await db.close();
        }
        final old = await store.read();
        await store.write({
          ...?old,
          'profile_version': 2,
          'selected_source': 'sqlite_standalone',
          'standalone_sqlite_path': sqlitePath
        });
        SyncRuntime.instance.coordinator.stopReconnect();
        if (current != null) await current.close();
        SyncRuntime.instance.session = null;
        SyncRuntime.instance.requiresConfiguredSession = false;
        SyncRuntime.instance.configurationRequiresRestart = true;
        SyncRuntime.instance.coordinator.enterStandalone();
        SyncRuntime.instance.notifyStatusChanged();
      });

  Future<void> _requireStoredReplicaSettled(
      Map<String, Object?>? profile) async {
    if (profile == null || profile['selected_source'] != 'mysql_primary') {
      return;
    }
    final uuid = profile['mysql_database_uuid'];
    final directory = profile['data_directory'];
    if (uuid is! String || directory is! String) {
      throw SyncProtocolException('identity_mismatch', '原副本身份配置不完整，不能切换');
    }
    validateHexId(uuid, 'database_uuid');
    final file =
        File(path.join(directory, 'mysql_cache', uuid, 'cache_v1.sqlite'));
    if (!await file.exists()) return;
    final db =
        await openDatabase(file.path, readOnly: true, singleInstance: false);
    try {
      final active = await db.query('app_local_outbox',
          where: activeOutboxWhere, limit: 1);
      final repair = await db.query('app_local_repairs',
          where: "phase != 'completed'", limit: 1);
      if (active.isNotEmpty || repair.isNotEmpty) {
        throw SyncProtocolException('not_ready', '原副本仍有任务或恢复草稿，即使会话未绑定也禁止切库');
      }
    } finally {
      await db.close();
    }
  }

  Future<void> _requireNoTasks(PatientSyncSession session) async {
    final active = await session.cache
        .query('app_local_outbox', where: activeOutboxWhere, limit: 1);
    if (active.isNotEmpty || session.repairPending) {
      throw SyncProtocolException('not_ready', '仍有待处理操作或恢复草稿，禁止换库或覆盖');
    }
  }
}
