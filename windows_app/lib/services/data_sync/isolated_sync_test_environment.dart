import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../../utils/app_paths.dart';
import 'patient_sync_session.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'sync_session_factory.dart';

/// Explicitly invoked by main_sync_test.dart; never called by the normal app.
class IsolatedSyncTestEnvironment {
  static const databaseName = 'dental_clinic_test';
  static const databaseUuid = 'c0ffee00c0ffee00c0ffee00c0ffee00';
  static const username = 'sync-test-admin';
  static const bootstrapMarker = r'pbkdf2_sha256$1$aa$bb';

  static Future<SyncMysqlTarget> readTarget() async {
    final env = Platform.environment;
    final keys = [
      'DENTIST_TEST_MYSQL_HOST',
      'DENTIST_TEST_MYSQL_USER',
      'DENTIST_TEST_MYSQL_PASSWORD',
      'DENTIST_TEST_MYSQL_PORT'
    ];
    Map<String, Object?> values;
    if (keys.any(env.containsKey)) {
      if (!keys.every(env.containsKey)) throw StateError('测试 MySQL 环境变量不完整');
      values = {
        'host': env[keys[0]],
        'user': env[keys[1]],
        'password': env[keys[2]],
        'port': int.tryParse(env[keys[3]] ?? '')
      };
    } else {
      final appData = env['APPDATA'];
      if (appData == null) throw StateError('找不到本机 MySQL 连接配置');
      final file = File(path.join(appData, 'com.example', 'dentist_app_windows',
          'shared_preferences.json'));
      if (!await file.exists()) throw StateError('没有已保存的 MySQL 账户，请设置测试连接环境变量');
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) throw StateError('MySQL 连接配置无效');
      final port = raw['flutter.mysqlPort'];
      values = {
        'host': raw['flutter.mysqlHost'],
        'user': raw['flutter.mysqlUsername'],
        'password': raw['flutter.mysqlPassword'],
        'port': port is int ? port : int.tryParse('$port')
      };
    }
    // The saved database name is deliberately ignored; every connector uses this allowlist.
    return SyncMysqlTarget.parse({...values, 'database': databaseName});
  }

  static Future<PatientSyncSession> open() async {
    final target = await readTarget();
    final support = await getApplicationSupportDirectory();
    final root = Directory(path.join(support.path, 'mysql_primary_test_v2'));
    final marker = File(path.join(root.path, '.dental_sync_test'));
    if (await root.exists()) {
      if (!await marker.exists() ||
          (await marker.readAsString()).trim() != databaseName) {
        throw StateError('测试目录已存在但身份标记不符，未覆盖');
      }
    } else {
      await root.create(recursive: true);
      await marker.writeAsString(databaseName, flush: true);
    }
    await AppPaths.initializeIsolatedSyncTest(root.path);
    final identityFile = File(path.join(root.path, 'device.json'));
    Map<String, Object?> identity;
    if (await identityFile.exists()) {
      final raw = jsonDecode(await identityFile.readAsString());
      if (raw is! Map ||
          raw['database_uuid'] != databaseUuid ||
          raw['device_id'] is! String ||
          raw['actor_user_id'] is! int) {
        throw StateError('测试设备身份无效，未覆盖');
      }
      identity = Map<String, Object?>.from(raw);
    } else {
      final connection = await SyncSessionFactory.connectExplicitMysql(target)
          .timeout(connectionProbeTimeout);
      try {
        final db = await connection.query('SELECT DATABASE() AS db');
        if (db.single['db'] != databaseName) throw StateError('当前连接不是测试库');
        final meta = await connection.query(
            'SELECT database_uuid, protocol_version, schema_version FROM app_sync_meta WHERE singleton_id = 1');
        if (meta.length != 1 ||
            meta.single['database_uuid'] != databaseUuid ||
            meta.single['protocol_version'] != protocolVersion ||
            meta.single['schema_version'] != schemaVersion) {
          throw StateError('测试库协议身份不符，禁止启动');
        }
        final users = await connection.query(
            'SELECT id FROM users WHERE username = ? AND email = ? AND role = ?',
            [username, '$username@example.test', 'admin']);
        if (users.length != 1) throw StateError('缺少隔离测试账号，请先运行测试库验收初始化');
        identity = {
          'database_uuid': databaseUuid,
          'device_id': newSyncHexId(),
          'actor_user_id': users.single['id']
        };
        await identityFile.writeAsString(jsonEncode(identity), flush: true);
      } finally {
        await connection.close();
      }
    }
    final session = await SyncSessionFactory.openProfile(SyncProfileV2(
      databaseUuid: databaseUuid,
      deviceId: identity['device_id'] as String,
      actorUserId: identity['actor_user_id'] as int,
      reconnectSeconds: defaultReconnectIntervalSeconds,
      primaryKind: 'mysql',
      dataDirectory: AppPaths.dataDirectory,
      mysql: target,
    ));
    SyncRuntime.instance.bindSession(session);
    if (session.offline) session.markOffline('已回退到测试缓存，尽量暂停录入，登录后自动回传');
    return session;
  }
}
