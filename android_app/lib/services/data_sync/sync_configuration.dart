import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import '../../models/database_models.dart';
import 'patient_sync_session.dart';
import 'mysql_replica_path.dart';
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
        !const {
          'mysql_primary',
          'sqlite_standalone',
        }.contains(decoded['selected_source'])) {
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
typedef CredentialWriter =
    Future<void> Function(String reference, String password);

/// 保存前读取旧密码，只用于失败回滚。还没有 v2 主库配置时返回空串。
Future<String> previousCredentialOrEmpty(CredentialReader read) async {
  try {
    return await read(SyncConfigurationService.credentialReference);
  } on SyncProtocolException catch (error) {
    if (error.code != 'not_ready') rethrow;
    return '';
  }
}

/// 切回曾使用的主库时沿用该副本身份；只读检查，不改副本或待上传任务。
Future<String> resolveMysqlReplicaDeviceId({
  required String dataDirectory,
  required String databaseUuid,
  String? configuredDeviceId,
}) async {
  validateHexId(databaseUuid, 'database_uuid');
  String fallback() {
    final device = configuredDeviceId ?? newSyncHexId();
    validateHexId(device, 'device_id');
    return device;
  }

  final file = File(
    await resolveMysqlReplicaPath(
      dataDirectory: dataDirectory,
      databaseUuid: databaseUuid,
    ),
  );
  if (!await file.exists()) return fallback();
  final db = await openDatabase(
    file.path,
    readOnly: true,
    singleInstance: false,
  );
  try {
    final rows = await db.query('app_local_sync_state');
    if (rows.isEmpty) {
      final tasks = await db.query('app_local_outbox', limit: 1);
      final repairs = await db.query(
        'app_local_repairs',
        where: "phase != 'completed'",
        limit: 1,
      );
      if (tasks.isNotEmpty || repairs.isNotEmpty) {
        throw SyncProtocolException(
          'identity_mismatch',
          '目标副本缺少身份信息但仍有任务或恢复记录，原副本已保留，请先检查该副本',
        );
      }
      return fallback();
    }
    if (rows.length != 1 ||
        rows.single['database_uuid'] != databaseUuid ||
        rows.single['protocol_version'] != protocolVersion ||
        rows.single['schema_version'] != schemaVersion) {
      throw SyncProtocolException(
        'identity_mismatch',
        '目标副本的主库身份或协议版本与目标库不一致，原副本已保留，请先检查该副本',
      );
    }
    final device = rows.single['device_id'];
    if (device is! String) {
      throw SyncProtocolException('identity_mismatch', '目标副本缺少有效设备身份，原副本已保留');
    }
    validateHexId(device, 'device_id');
    final foreignTasks = await db.query(
      'app_local_outbox',
      where: 'device_id != ?',
      whereArgs: [device],
      limit: 1,
    );
    if (foreignTasks.isNotEmpty) {
      throw SyncProtocolException(
        'identity_mismatch',
        '目标副本包含其他设备的任务，原副本已保留，请先检查任务归属',
      );
    }
    return device;
  } finally {
    await db.close();
  }
}

class SyncConfigurationService {
  SyncConfigurationService({
    required this.store,
    required this.readCredential,
    required this.writeCredential,
    this.connectMysql = SyncSessionFactory.connectExplicitMysql,
  });
  final SyncConfigurationStore store;
  final CredentialReader readCredential;
  final CredentialWriter writeCredential;
  final MysqlConnectionOpener connectMysql;
  static const credentialReference = 'mysql_primary_v2';

  /// 只读测试：能连上，且主库协议、身份就绪（与 Windows 一致）。不保存、不切换。
  Future<String> testMysqlConnection(SyncMysqlTarget target) async {
    final connection = await connectMysql(
      target,
    ).timeout(connectionProbeTimeout);
    try {
      final meta = await connection.query(
        'SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id=1',
      );
      if (meta.length != 1 ||
          meta.single['protocol_version'] != protocolVersion ||
          meta.single['schema_version'] != schemaVersion) {
        throw SyncProtocolException('schema_mismatch', '连接可达，但主库协议尚未就绪');
      }
      final uuid = meta.single['database_uuid'];
      if (uuid is! String) {
        throw SyncProtocolException('identity_mismatch', '主库身份无效');
      }
      validateHexId(uuid, 'database_uuid');
      return '连接和主库身份检查通过。尚未保存或切换数据源。';
    } finally {
      await connection.close();
    }
  }

  Future<List<String>> inspectStandaloneTarget(String sqlitePath) async {
    if (!await File(sqlitePath).exists()) {
      throw SyncProtocolException('validation', '所选独立库不存在，未创建文件');
    }
    final db = await openDatabase(
      sqlitePath,
      readOnly: true,
      singleInstance: false,
    );
    try {
      if ((await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name GLOB 'app_local_*'",
      )).isNotEmpty) {
        return ['所选文件是 MySQL 副本，不能作为独立库'];
      }
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('users','patients')",
      );
      if (tables.length != 2) return ['所选文件缺少 users 或 patients，无法识别为独立业务库'];
      return [];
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

  Future<void> selectMysql({
    required SyncMysqlTarget target,
    required String dataDirectory,
    required String standalonePath,
    int? reconnectSeconds,
  }) => SyncRuntime.instance.enqueue(() async {
    final current = SyncRuntime.instance.session;
    final old = await store.read();
    final connection = await connectMysql(
      target,
    ).timeout(connectionProbeTimeout);
    late String uuid;
    try {
      final rows = await connection.query(
        'SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id = 1',
      );
      if (rows.length != 1 ||
          rows.single['protocol_version'] != protocolVersion ||
          rows.single['schema_version'] != schemaVersion) {
        throw SyncProtocolException(
          'schema_mismatch',
          '目标库尚未完成协议迁移，请先执行经确认的迁移方案',
        );
      }
      uuid = rows.single['database_uuid'] as String;
      validateHexId(uuid, 'database_uuid');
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
    final device = await resolveMysqlReplicaDeviceId(
      dataDirectory: dataDirectory,
      databaseUuid: uuid,
      configuredDeviceId:
          old?['mysql_database_uuid'] == uuid && oldDevice is String
              ? oldDevice
              : null,
    );
    final interval = old?['mysql_reconnect_interval_seconds'];
    final seconds =
        reconnectSeconds != null &&
                reconnectIntervalSeconds.contains(reconnectSeconds)
            ? reconnectSeconds
            : interval is int && reconnectIntervalSeconds.contains(interval)
            ? interval
            : defaultReconnectIntervalSeconds;
    final raw = <String, Object?>{
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': uuid,
      'device_id': device,
      'mysql_reconnect_interval_seconds': seconds,
      'primary_kind': 'mysql',
      'data_directory': dataDirectory,
      'standalone_sqlite_path': standalonePath,
      'mysql': {
        'host': target.host,
        'port': target.port,
        'database': target.database,
        'user': target.user,
        'password_ref': credentialReference,
      },
    };
    final previousPassword = await previousCredentialOrEmpty(readCredential);
    // 配置落盘不加载业务表或快照；副本初始化交给完整重启。
    try {
      await writeCredential(credentialReference, target.password);
      await store.write(raw);
    } catch (_) {
      await writeCredential(credentialReference, previousPassword);
      rethrow;
    }
    final runtime = SyncRuntime.instance;
    runtime.configurationRequiresRestart = true;
    runtime.requiresConfiguredSession = true;
    runtime.coordinator.stopReconnect();
    runtime.session = null;
    runtime.lastMessage = '配置已保存，请完整重启应用后初始化目标库副本';
    try {
      await current?.close();
    } catch (_) {
      // 配置已持久化，关闭旧连接失败不能误报为保存失败。
      runtime.lastMessage = '配置已保存，旧连接关闭未完成，请完整重启应用';
    }
    runtime.notifyStatusChanged();
  });

  /// First-run helper: create a new empty clinic DB when the path is missing,
  /// then select it. Existing files are validated the same way as [selectStandalone].
  Future<void> selectStandaloneAllowCreate(String sqlitePath) async {
    final normalized = path.normalize(path.absolute(sqlitePath.trim()));
    if (normalized.isEmpty || path.split(normalized).contains('mysql_cache')) {
      throw SyncProtocolException('validation', '必须选择独立 SQLite，不能选择 MySQL 缓存');
    }
    final file = File(normalized);
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      DatabaseHelper.setCustomDbPath(normalized);
      final helper = DatabaseHelper();
      await helper.database;
      await helper.closeDatabase();
    }
    await selectStandalone(normalized);
  }

  Future<void> selectStandalone(String sqlitePath) =>
      SyncRuntime.instance.enqueue(() async {
        final file = File(sqlitePath);
        if (sqlitePath.isEmpty ||
            !await file.exists() ||
            path.split(path.normalize(sqlitePath)).contains('mysql_cache')) {
          throw SyncProtocolException(
            'validation',
            '必须选择已有独立 SQLite，不能选择 MySQL 缓存',
          );
        }
        final priorProfile = await store.read();
        final current = SyncRuntime.instance.session;
        if (current is PatientSyncSession) await _requireNoTasks(current);
        if (current == null) await _requireStoredReplicaSettled(priorProfile);
        final issues = await inspectStandaloneTarget(sqlitePath);
        if (issues.isNotEmpty) {
          throw SyncProtocolException('validation', issues.join('\n'));
        }
        final old = await store.read();
        await store.write({
          ...?old,
          'profile_version': 2,
          'selected_source': 'sqlite_standalone',
          'standalone_sqlite_path': sqlitePath,
        });
        SyncRuntime.instance.coordinator.stopReconnect();
        if (current != null) await current.close();
        SyncRuntime.instance.session = null;
        SyncRuntime.instance.requiresConfiguredSession = false;
        SyncRuntime.instance.configurationRequiresRestart = true;
        SyncRuntime.instance.coordinator.enterStandalone();
      });

  Future<void> _requireStoredReplicaSettled(
    Map<String, Object?>? profile,
  ) async {
    if (profile == null || profile['selected_source'] != 'mysql_primary') {
      return;
    }
    final uuid = profile['mysql_database_uuid'];
    final directory = profile['data_directory'];
    if (uuid is! String || directory is! String) {
      throw SyncProtocolException('identity_mismatch', '原副本身份配置不完整，不能切换');
    }
    validateHexId(uuid, 'database_uuid');
    final file = File(
      await resolveMysqlReplicaPath(
        dataDirectory: directory,
        databaseUuid: uuid,
      ),
    );
    if (!await file.exists()) return;
    final db = await openDatabase(
      file.path,
      readOnly: true,
      singleInstance: false,
    );
    try {
      final active = await db.query(
        'app_local_outbox',
        where: activeOutboxWhere,
        limit: 1,
      );
      final repair = await db.query(
        'app_local_repairs',
        where: "phase != 'completed'",
        limit: 1,
      );
      if (active.isNotEmpty || repair.isNotEmpty) {
        throw SyncProtocolException('not_ready', '原副本仍有任务或恢复草稿，即使会话未绑定也禁止切库');
      }
    } finally {
      await db.close();
    }
  }

  Future<void> _requireNoTasks(PatientSyncSession session) async {
    final active = await session.cache.query(
      'app_local_outbox',
      where: activeOutboxWhere,
      limit: 1,
    );
    if (active.isNotEmpty || session.repairPending) {
      throw SyncProtocolException('not_ready', '仍有待处理操作或恢复草稿，禁止换库或覆盖');
    }
  }
}
