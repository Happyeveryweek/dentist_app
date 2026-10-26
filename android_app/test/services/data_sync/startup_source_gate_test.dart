import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('startup-source-gate-');
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncSessionFactory.standaloneSqlitePath = null;
    SyncSessionFactory.firstRunRequired = false;
    SyncSessionFactory.diagnosticRequired = false;
  });
  tearDown(() async {
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncSessionFactory.firstRunRequired = false;
    SyncSessionFactory.diagnosticRequired = false;
    SyncSessionFactory.configurationWarning = null;
    SyncSessionFactory.standaloneSqlitePath = null;
    await root.delete(recursive: true);
  });
  test('缺少新版配置时只进入首次向导，不读旧配置或打开数据库', () async {
    final legacy = File('${root.path}/app_config.json');
    await legacy.writeAsString('{"db_type":"mysql","keep":true}');
    final before = await legacy.readAsBytes();
    var connections = 0;
    final session = await SyncSessionFactory.attachFromConfigDirectory(
      root.path,
      openMysql: (_) async {
        connections++;
        throw StateError('不应连接');
      },
    );
    expect(session, isNull);
    expect(connections, 0);
    expect(SyncSessionFactory.firstRunRequired, isTrue);
    expect(SyncSessionFactory.diagnosticRequired, isFalse);
    expect(SyncSessionFactory.configurationWarning, contains('数据源'));
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
    expect(await legacy.readAsBytes(), before);
    expect(
      await File('${root.path}/${SyncProfileV2.fileName}').exists(),
      isFalse,
    );
  });
  test('保存的独立库文件丢失时停止，不创建空库', () async {
    final target = File('${root.path}/missing.sqlite');
    await File('${root.path}/${SyncProfileV2.fileName}').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'sqlite_standalone',
        'standalone_sqlite_path': target.path,
      }),
    );
    await expectLater(
      SyncSessionFactory.attachFromConfigDirectory(root.path),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await target.exists(), isFalse);
    expect(() => boundReplicaSession, throwsA(isA<SyncProtocolException>()));
  });
  test('明确选择独立 SQLite 后才允许独立库入口，旧 MySQL 配置不参与决策', () async {
    await File('${root.path}/selected.sqlite').writeAsBytes([]);
    await File('${root.path}/${SyncProfileV2.fileName}').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'sqlite_standalone',
        'standalone_sqlite_path': '${root.path}/selected.sqlite',
      }),
    );
    SyncSessionFactory.firstRunRequired = true;
    SyncSessionFactory.diagnosticRequired = true;
    SyncSessionFactory.configurationWarning = '旧错误';
    final session = await SyncSessionFactory.attachFromConfigDirectory(
      root.path,
    );
    expect(session, isNull);
    expect(SyncSessionFactory.firstRunRequired, isFalse);
    expect(SyncSessionFactory.diagnosticRequired, isFalse);
    expect(SyncSessionFactory.configurationWarning, isNull);
    expect(boundReplicaSession, isNull);
    expect(
      SyncSessionFactory.standaloneSqlitePath,
      '${root.path}/selected.sqlite',
    );
  });
}
