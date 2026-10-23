import 'dart:collection';
import 'dart:io';
import 'package:dentist_app_windows/services/data_sync/sync_configuration.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql1/mysql1.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _device = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

class _Row implements ResultRow {
  @override
  final Map<String, dynamic> fields = {
    'database_uuid': _uuid,
    'protocol_version': 1,
    'schema_version': 1
  };
  @override
  dynamic operator [](dynamic key) => fields[key];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Results extends IterableBase<ResultRow> implements Results {
  @override
  Iterator<ResultRow> get iterator => <ResultRow>[_Row()].iterator;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Connection implements MySqlConnection {
  final queries = <String>[];
  @override
  Future<Results> query(String sql, [List<Object?>? values]) async {
    queries.add(sql);
    // 保存若尝试读取业务表、information_schema 或快照，此测试立即失败。
    expect(sql, contains('FROM app_sync_meta WHERE singleton_id'));
    return _Results();
  }

  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store extends SyncConfigurationStore {
  _Store() : super('unused');
  Map<String, Object?>? raw;
  int writes = 0;
  bool fail = false;
  @override
  Future<Map<String, Object?>?> read() async => raw;
  @override
  Future<void> write(Map<String, Object?> value) async {
    if (fail) throw StateError('simulated config write failure');
    writes++;
    raw = value;
  }
}

class _Session implements SyncSession {
  bool closed = false;
  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late _Store store;
  late _Connection connection;
  late SyncConfigurationService service;
  late String credential;
  final runtime = SyncRuntime.instance;
  final target = SyncMysqlTarget(
      host: 'database.test',
      port: 3306,
      database: 'clinic',
      user: 'fixture',
      password: 'new-fixture-password');
  Future<void> save() => service.selectMysql(
      target: target,
      dataDirectory: root.path,
      standalonePath: '',
      reconnectSeconds: 15);
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('configuration-save-');
    store = _Store();
    connection = _Connection();
    credential = 'old-fixture-password';
    runtime.session = null;
    runtime.configurationRequiresRestart = false;
    runtime.requiresConfiguredSession = false;
    service = SyncConfigurationService(
        store: store,
        readCredential: (_) async => credential,
        writeCredential: (_, value) async {
          credential = value;
        },
        connectMysql: (_) async => connection);
  });
  tearDown(() async {
    runtime.session = null;
    runtime.configurationRequiresRestart = false;
    runtime.requiresConfiguredSession = false;
    runtime.coordinator.stopReconnect();
    await root.delete(recursive: true);
  });
  test('连接测试和保存只读主库身份；保存不检查业务结构、不创建或下载副本', () async {
    await service.testMysqlConnection(target);
    await save();
    expect(connection.queries, hasLength(2));
    expect(store.writes, 1);
    expect(store.raw?['mysql_database_uuid'], _uuid);
    expect(store.raw?['mysql_reconnect_interval_seconds'], 15);
    expect((store.raw?['mysql'] as Map).containsKey('password'), isFalse);
    expect(credential, target.password);
    expect(runtime.configurationRequiresRestart, isTrue);
    expect(runtime.session, isNull);
    expect(
        await Directory(path.join(root.path, 'mysql_cache')).exists(), isFalse);
  });
  test('切回旧库保存原副本身份，不打开快照或改写副本', () async {
    store.raw = {
      'profile_version': 2,
      'selected_source': 'sqlite_standalone',
      'mysql_database_uuid': 'dddddddddddddddddddddddddddddddd',
      'device_id': 'cccccccccccccccccccccccccccccccc'
    };
    final file =
        File(path.join(root.path, 'mysql_cache', _uuid, 'cache_v1.sqlite'));
    await file.parent.create(recursive: true);
    final db = await openDatabase(file.path, singleInstance: false);
    await db.execute(
        'CREATE TABLE app_local_sync_state (database_uuid TEXT,device_id TEXT,protocol_version INTEGER,schema_version INTEGER)');
    await db.execute('CREATE TABLE app_local_outbox (device_id TEXT)');
    await db.insert('app_local_sync_state', {
      'database_uuid': _uuid,
      'device_id': _device,
      'protocol_version': 1,
      'schema_version': 1
    });
    await db.close();
    final before = await file.readAsBytes();
    await save();
    expect(store.raw?['device_id'], _device);
    expect(await file.readAsBytes(), before);
    expect(connection.queries, hasLength(1));
  });
  test('配置写入失败回滚凭据，保留当前会话，不误标保存成功', () async {
    final old = _Session();
    runtime.session = old;
    store.fail = true;
    await expectLater(save(), throwsStateError);
    expect(credential, 'old-fixture-password');
    expect(store.raw, isNull);
    expect(identical(runtime.session, old), isTrue);
    expect(old.closed, isFalse);
    expect(runtime.configurationRequiresRestart, isFalse);
  });
}
