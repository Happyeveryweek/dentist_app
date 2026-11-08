import 'dart:convert';
import 'dart:io';

import 'package:mysql1/mysql1.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'mysql_primary_store.dart';
import 'mysql_replica_path.dart';
import 'replica_initialization_files.dart';
import 'patient_sync_session.dart';
import 'primary_store.dart';
import 'reconnecting_primary_store.dart';
import 'replica_database_factory.dart';
import 'sqlite_primary_store.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'sync_table_registry.dart';

/// 启动流程读取的 v2 配置。文件不存在时只进入配置引导，不创建或读取旧配置。
class SyncProfileV2 {
  SyncProfileV2({
    required this.databaseUuid,
    required this.deviceId,
    this.actorUserId,
    required this.reconnectSeconds,
    required this.primaryKind,
    required this.dataDirectory,
    this.primarySqlitePath,
    this.mysql,
  });

  static const fileName = 'sync_profile_v2.json';

  final String databaseUuid;
  final String deviceId;
  final int? actorUserId;
  final int reconnectSeconds;
  final String primaryKind;
  final String dataDirectory;
  final String? primarySqlitePath;
  final SyncMysqlTarget? mysql;

  static SyncProfileV2 parse(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map) {
      throw SyncProtocolException('validation', 'v2 配置不是对象');
    }
    if (decoded['profile_version'] != 2) {
      throw SyncProtocolException('validation', 'v2 配置版本不符');
    }
    if (decoded['selected_source'] != 'mysql_primary') {
      throw SyncProtocolException('not_ready', 'v2 配置未选择 MySQL 主库');
    }
    final databaseUuid = decoded['mysql_database_uuid'];
    final deviceId = decoded['device_id'];
    final actorUserId = decoded['actor_user_id'];
    final reconnectSeconds = decoded['mysql_reconnect_interval_seconds'];
    final primaryKind = decoded['primary_kind'];
    final dataDirectory = decoded['data_directory'];
    if (databaseUuid is! String ||
        deviceId is! String ||
        (actorUserId != null && actorUserId is! int) ||
        reconnectSeconds is! int ||
        primaryKind is! String ||
        dataDirectory is! String ||
        dataDirectory.isEmpty) {
      throw SyncProtocolException('validation', 'v2 配置缺少身份或目录');
    }
    validateHexId(databaseUuid, 'database_uuid');
    validateHexId(deviceId, 'device_id');
    if (actorUserId is int && actorUserId <= 0) {
      throw SyncProtocolException('validation', 'v2 配置的用户编号无效');
    }
    if (!reconnectIntervalSeconds.contains(reconnectSeconds)) {
      throw SyncProtocolException('validation', '重连间隔不在允许集合');
    }
    String? sqlitePath;
    SyncMysqlTarget? mysql;
    if (primaryKind == 'sqlite_surrogate') {
      final raw = decoded['primary_sqlite_path'];
      if (raw is! String || raw.isEmpty) {
        throw SyncProtocolException('validation', '替身主库路径为空');
      }
      sqlitePath = raw;
    } else if (primaryKind == 'mysql') {
      mysql = SyncMysqlTarget.parse(decoded['mysql']);
    } else {
      throw SyncProtocolException('validation', 'v2 配置的主库类型无效');
    }
    return SyncProfileV2(
      databaseUuid: databaseUuid,
      deviceId: deviceId,
      actorUserId: actorUserId as int?,
      reconnectSeconds: reconnectSeconds,
      primaryKind: primaryKind,
      dataDirectory: dataDirectory,
      primarySqlitePath: sqlitePath,
      mysql: mysql,
    );
  }
}

class SyncMysqlTarget {
  SyncMysqlTarget({
    required this.host,
    required this.port,
    required this.database,
    required this.user,
    required this.password,
  });

  final String host;
  final int port;
  final String database;
  final String user;
  final String password;

  static SyncMysqlTarget parse(Object? raw) {
    if (raw is! Map) {
      throw SyncProtocolException('not_ready', 'v2 配置没有明确的 MySQL 目标，已拒绝连接');
    }
    final host = raw['host'];
    final port = raw['port'];
    final database = raw['database'];
    final user = raw['user'];
    final password = raw['password'];
    if (host is! String ||
        host.isEmpty ||
        port is! int ||
        port <= 0 ||
        port > 65535 ||
        database is! String ||
        database.isEmpty ||
        user is! String ||
        user.isEmpty ||
        password is! String) {
      throw SyncProtocolException('not_ready', 'v2 配置没有明确的 MySQL 目标，已拒绝连接');
    }
    return SyncMysqlTarget(
      host: host,
      port: port,
      database: database,
      user: user,
      password: password,
    );
  }
}

typedef MysqlConnectionOpener =
    Future<MySqlConnection> Function(SyncMysqlTarget target);

/// 正式启动工厂。没有 v2 文件时暂停业务并引导配置，不改旧配置或连接数据库。
class SyncSessionFactory {
  SyncSessionFactory._();

  static String? configDirectory;
  static Future<String> Function(String reference)? readCredential;
  static String? standaloneSqlitePath;
  static String? configurationWarning;

  /// True when sync_profile_v2.json is missing — show first-run wizard, not diagnostics.
  static bool firstRunRequired = false;

  /// True when a profile exists but the session/structure cannot open.
  static bool diagnosticRequired = false;

  /// 仅检查是否缺少 v2 配置，不连接 MySQL。供冷启动首帧前分流使用。
  static Future<void> probeConfigPresence(String directory) async {
    SyncRuntime.instance.beginSessionInitialization();
    configDirectory = directory;
    diagnosticRequired = false;
    firstRunRequired = false;
    configurationWarning = null;
    standaloneSqlitePath = null;
    final file = File(path.join(directory, SyncProfileV2.fileName));
    if (!await file.exists()) {
      SyncRuntime.instance.requiresConfiguredSession = true;
      firstRunRequired = true;
      configurationWarning =
          '尚未确认全局数据源。请配置 MySQL 主库，或明确选择独立 SQLite；原配置和数据保留，不会自动连接旧库。';
    }
  }

  static Future<PatientSyncSession?> attachFromConfigDirectory(
    String directory, {
    MysqlConnectionOpener? openMysql,
  }) async {
    SyncRuntime.instance.beginSessionInitialization();
    try {
      return await _attachFromConfigDirectory(directory, openMysql: openMysql);
    } catch (_) {
      SyncRuntime.instance.failSessionInitialization();
      rethrow;
    }
  }

  static Future<PatientSyncSession?> _attachFromConfigDirectory(
    String directory, {
    MysqlConnectionOpener? openMysql,
  }) async {
    configDirectory = directory;
    final current = SyncRuntime.instance.session;
    if (current is PatientSyncSession) return current;
    diagnosticRequired = false;
    firstRunRequired = false;
    configurationWarning = null;
    standaloneSqlitePath = null;
    final file = File(path.join(directory, SyncProfileV2.fileName));
    if (!await file.exists()) {
      SyncRuntime.instance.requiresConfiguredSession = true;
      firstRunRequired = true;
      configurationWarning =
          '尚未确认全局数据源。请配置 MySQL 主库，或明确选择独立 SQLite；原配置和数据保留，不会自动连接旧库。';
      return null;
    }
    SyncRuntime.instance.requiresConfiguredSession = true;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map || decoded['profile_version'] != 2) {
      throw SyncProtocolException('validation', '数据源配置格式无效');
    }
    final raw = Map<String, Object?>.from(decoded);
    final localPath = raw['standalone_sqlite_path'];
    standaloneSqlitePath = localPath is String ? localPath : null;
    if (raw['selected_source'] == 'sqlite_standalone') {
      if (localPath is! String || localPath.trim().isEmpty) {
        throw SyncProtocolException('validation', '独立库路径缺失');
      }
      if (!await File(localPath).exists()) {
        throw SyncProtocolException(
          'not_ready',
          '所选独立 SQLite 文件不存在，请重新选择；未创建空库或切换到默认库',
        );
      }
      SyncRuntime.instance.requiresConfiguredSession = false;
      return null;
    }
    SyncRuntime.instance.requiresConfiguredSession = true;
    final interval = raw['mysql_reconnect_interval_seconds'];
    if (interval is! int || !reconnectIntervalSeconds.contains(interval)) {
      configurationWarning =
          '原重连周期不在当前选项中，已使用 $defaultReconnectIntervalSeconds 秒；可在设置中保存新周期';
      raw['mysql_reconnect_interval_seconds'] = defaultReconnectIntervalSeconds;
    }
    final mysql = raw['mysql'];
    if (mysql is Map && !mysql.containsKey('password')) {
      final reference = mysql['password_ref'];
      final reader = readCredential;
      if (reference is! String || reader == null) {
        throw SyncProtocolException('not_ready', 'MySQL 凭据读取器不可用');
      }
      raw['mysql'] = {...mysql, 'password': await reader(reference)};
    }
    final profile = SyncProfileV2.parse(jsonEncode(raw));
    final session = await openProfile(profile, openMysql: openMysql);
    SyncRuntime.instance.bindSession(session);
    if (session.offline) {
      session.markOffline('主库连接不可用，已使用完整缓存离线进入');
    }
    SyncRuntime.instance.lastMessage =
        session.readyForRead ? '患者缓存已发布' : '首次快照未完成，不能离线录入';
    return session;
  }

  static Future<PatientSyncSession> openProfile(
    SyncProfileV2 profile, {
    MysqlConnectionOpener? openMysql,
  }) async {
    final registry = SyncTableRegistry.instance;
    if (profile.primaryKind == 'mysql') {
      await recoverReplicaInitialization(
        profile.dataDirectory,
        profile.databaseUuid,
        deviceId: profile.deviceId,
      );
    }
    final cachePath = await resolveMysqlReplicaPath(
      dataDirectory: profile.dataDirectory,
      databaseUuid: profile.databaseUuid,
      databaseName: profile.mysql?.database,
    );
    final PrimaryStore store;
    if (profile.primaryKind == 'mysql') {
      store = ReconnectingPrimaryStore(
        databaseUuid: profile.databaseUuid,
        openStore: () => _openPrimary(profile, registry, openMysql),
        closeStore: _closePrimary,
      );
    } else {
      store = await _openPrimary(profile, registry, openMysql);
    }

    Object? connectionError;
    if (store is ReconnectingPrimaryStore) {
      try {
        await store.reconnect();
      } catch (error) {
        if (!isSyncConnectionFailure(error)) {
          await store.close();
          rethrow;
        }
        connectionError = error;
      }
    }
    if (connectionError != null && !await databaseExists(cachePath)) {
      await _closePrimary(store);
      throw connectionError;
    }

    Database? cache;
    try {
      final configuredActor = profile.actorUserId;
      if (store is SqlitePrimaryStore && configuredActor != null) {
        await store.ensureActor(configuredActor);
      }
      cache = await _openCache(cachePath, registry);
      final session = PatientSyncSession(
        store: store,
        cache: cache,
        databaseUuid: profile.databaseUuid,
        deviceId: profile.deviceId,
        actorUserId:
            profile.primaryKind == 'mysql'
                ? PatientSyncSession.unboundActorUserId
                : profile.actorUserId ?? PatientSyncSession.unboundActorUserId,
        registry: registry,
        reconnectSeconds: profile.reconnectSeconds,
        offline: connectionError != null,
      );
      await session.restoreLocalState();
      if (connectionError != null) {
        if (!session.snapshotComplete) throw connectionError;
        session.degradedNotice = '主库连接不可用，已使用完整缓存离线进入';
      } else if (!session.snapshotComplete) {
        await session.publishInitialSnapshot();
      } else if (store is ReconnectingPrimaryStore) {
        await store.verifyIdentity(minimumRevision: await session.cursor());
      }
      return session;
    } catch (_) {
      await cache?.close();
      await _closePrimary(store);
      rethrow;
    }
  }

  static Future<SyncRunResult?> recoverAuthenticatedUser(int userId) async {
    final directory = configDirectory;
    if (directory == null) return null;
    final session = await attachFromConfigDirectory(directory);
    if (session == null) return null;
    return session.recoverAfterAuthentication(userId);
  }

  static Future<MySqlConnection> connectExplicitMysql(SyncMysqlTarget target) {
    return MySqlConnection.connect(
      ConnectionSettings(
        host: target.host,
        port: target.port,
        user: target.user,
        password: target.password,
        db: target.database,
        // 与重连探测一致，避免无超时时长时间卡住冷启动后台任务。
        timeout: connectionProbeTimeout,
      ),
    );
  }

  static Future<PrimaryStore> _openPrimary(
    SyncProfileV2 profile,
    SyncTableRegistry registry,
    MysqlConnectionOpener? openMysql,
  ) async {
    if (profile.primaryKind == 'sqlite_surrogate') {
      final sqlitePath = profile.primarySqlitePath;
      if (sqlitePath == null) {
        throw SyncProtocolException('validation', '替身主库路径为空');
      }
      return SqlitePrimaryStore.open(
        path: sqlitePath,
        databaseUuid: profile.databaseUuid,
        registry: registry,
      );
    }
    final target = profile.mysql;
    if (target == null) {
      throw SyncProtocolException('not_ready', 'v2 配置没有明确的 MySQL 目标，已拒绝连接');
    }
    final opener = openMysql ?? connectExplicitMysql;
    final connection = await opener(target);
    return MysqlPrimaryStore(
      connection: connection,
      registry: registry,
      databaseUuid: profile.databaseUuid,
      expectedDatabase: target.database,
    );
  }

  static Future<void> _closePrimary(PrimaryStore store) async {
    if (store is ReconnectingPrimaryStore) {
      await store.close();
    } else if (store is MysqlPrimaryStore) {
      await store.connection.close();
    } else if (store is SqlitePrimaryStore) {
      await store.database.close();
    }
  }

  static Future<Database> _openCache(
    String cachePath,
    SyncTableRegistry registry,
  ) async {
    final factory = ReplicaDatabaseFactory(registry);
    if (await databaseExists(cachePath)) {
      return factory.openExisting(cachePath);
    }
    return factory.createEmpty(cachePath);
  }
}
