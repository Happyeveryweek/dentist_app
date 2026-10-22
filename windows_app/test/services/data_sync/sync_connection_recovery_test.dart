import 'dart:io';

import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/reconnecting_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app_windows/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const device = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  late Directory root;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await SyncRuntime.instance.releaseSession();
    root = await Directory.systemTemp.createTemp('sync-reconnect-');
    final initial = await SyncSessionFactory.openProfile(
      SyncProfileV2(
        databaseUuid: uuid,
        deviceId: device,
        actorUserId: 1,
        reconnectSeconds: defaultReconnectIntervalSeconds,
        primaryKind: 'sqlite_surrogate',
        dataDirectory: root.path,
        primarySqlitePath: '${root.path}/primary.sqlite',
      ),
    );
    await initial.close();
  });

  tearDown(() async {
    await SyncRuntime.instance.releaseSession();
    await root.delete(recursive: true);
  });

  SyncProfileV2 mysqlProfile() => SyncProfileV2(
        databaseUuid: uuid,
        deviceId: device,
        actorUserId: 1,
        reconnectSeconds: defaultReconnectIntervalSeconds,
        primaryKind: 'mysql',
        dataDirectory: root.path,
        mysql: SyncMysqlTarget(
          host: 'example.invalid',
          port: 3306,
          database: 'synthetic_sync_test',
          user: 'test',
          password: '',
        ),
      );

  Future<PatientSyncSession> offlineSession({
    required bool Function() available,
    bool dropAfterCommit = false,
  }) async {
    final cache = await ReplicaDatabaseFactory(SyncTableRegistry.instance)
        .openExisting('${root.path}/mysql_cache/$uuid/cache_v1.sqlite');
    final store = ReconnectingPrimaryStore(
      databaseUuid: uuid,
      openStore: () async {
        if (!available()) throw const SocketException('synthetic outage');
        final opened = await SqlitePrimaryStore.open(
          path: '${root.path}/primary.sqlite',
          databaseUuid: uuid,
        );
        return dropAfterCommit ? _DropAfterCommitStore(opened) : opened;
      },
      closeStore: (value) async {
        if (value is SqlitePrimaryStore) await value.database.close();
      },
    );
    final session = PatientSyncSession(
      store: store,
      cache: cache,
      databaseUuid: uuid,
      deviceId: device,
      actorUserId: 1,
      registry: SyncTableRegistry.instance,
      reconnectSeconds: defaultReconnectIntervalSeconds,
      offline: true,
    );
    await session.restoreLocalState();
    SyncRuntime.instance.bindSession(session);
    return session;
  }

  Map<String, Object?> patientFields() => {
        'name': '合成离线患者',
        'gender': '男',
        'age': 31,
        'phone': null,
        'doctor': '会话医生',
        'address': null,
        'medical_record_number': 4401,
        'first_visit_date': '2026-10-01 09:00:00',
        'created_at': '2026-10-01 09:00:00',
        'updated_at': '2026-10-18 09:00:00',
        'total_cost': '12.50',
      };

  test('完整缓存断网启动后，每次探测重新调用连接器而不是永久占位对象', () async {
    var attempts = 0;
    final session = await SyncSessionFactory.openProfile(
      mysqlProfile(),
      openMysql: (_) async {
        attempts += 1;
        throw const SocketException('synthetic connection failure');
      },
    );
    SyncRuntime.instance.bindSession(session);
    expect(session.readyForRead, isTrue);
    expect(session.offline, isTrue);
    expect(attempts, 1);

    session.probe();
    await SyncRuntime.instance.enqueue(() async {});
    expect(attempts, 2);
    session.probe();
    await SyncRuntime.instance.enqueue(() async {});
    expect(attempts, 3);
    expect(session.offline, isTrue);
    expect(await session.cursor(), 1);
  });

  test('已有完整缓存也不能将身份错误伪装为离线启动', () async {
    await expectLater(
      SyncSessionFactory.openProfile(
        mysqlProfile(),
        openMysql: (_) async {
          throw SyncProtocolException(
              'identity_mismatch', 'synthetic mismatch');
        },
      ),
      throwsA(isA<SyncProtocolException>().having(
        (error) => error.code,
        'code',
        'identity_mismatch',
      )),
    );
    expect(SyncRuntime.instance.session, isNull);
  });

  test('登录后多次断网仍保留原任务，连接恢复后回传并映射同一患者', () async {
    var available = false;
    final session = await offlineSession(available: () => available);
    final temporaryId = await session.createPatient(patientFields());
    expect(temporaryId, lessThan(0));
    final original = (await session.pendingTasks()).single['operation_id'];
    final login = await session.recoverAfterAuthentication(1);
    expect(login.ok, isTrue);

    for (var attempt = 0; attempt < 2; attempt += 1) {
      session.probe();
      await SyncRuntime.instance.enqueue(() async {});
      expect(session.offline, isTrue);
      expect((await session.pendingTasks()).single['operation_id'], original);
      expect(SyncRuntime.instance.coordinator.reconnectProbe, isNotNull);
    }

    available = true;
    session.probe();
    await SyncRuntime.instance.enqueue(() async {});
    expect(session.offline, isFalse);
    expect(await session.pendingTasks(), isEmpty);
    final patient = await session.readPatient(temporaryId);
    expect(patient?['id'], greaterThan(0));
    expect(patient?['name'], '合成离线患者');
    final task = await session.cache.query('app_local_outbox');
    expect(task.single['operation_id'], original);
    expect(task.single['status'], 'acknowledged');
    expect(SyncRuntime.instance.coordinator.reconnectProbe, isNull);
  });

  test('连接恢复前未登录或登录其他账号，不自动代传原账号任务', () async {
    final session = await offlineSession(available: () => true);
    final temporaryId = await session.createPatient(patientFields());
    session.probe();
    session.probe();
    await SyncRuntime.instance.enqueue(() async {});
    expect(await session.pendingTasks(), hasLength(1));
    expect((await session.readPatient(temporaryId))?['id'], temporaryId);
    final wrongUser = await session.recoverAfterAuthentication(2);
    expect(wrongUser.ok, isFalse);
    expect(await session.pendingTasks(), hasLength(1));

    final login = await session.recoverAfterAuthentication(1);
    expect(login.ok, isTrue);
    expect(await session.pendingTasks(), isEmpty);
    expect((await session.readPatient(temporaryId))?['id'], greaterThan(0));
  });

  test('提交已确认但镜像时断线，不为同一输入生成第二个新增任务', () async {
    final session = await offlineSession(
      available: () => true,
      dropAfterCommit: true,
    );
    session.probe();
    await SyncRuntime.instance.enqueue(() async {});
    expect(session.offline, isFalse);
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
    final id = await session.createPatient(patientFields());
    expect(id, greaterThan(0));
    expect(session.offline, isTrue);
    final tasks = await session.cache.query('app_local_outbox');
    expect(tasks, hasLength(1));
    expect(tasks.single['status'], 'acknowledged');
    expect(await session.pendingTasks(), isEmpty);

    session.probe();
    await SyncRuntime.instance.enqueue(() async {});
    expect(session.offline, isFalse);
    expect((await session.readPatient(id))?['name'], '合成离线患者');
    expect(await session.cache.query('app_local_outbox'), hasLength(1));
  });
}

class _DropAfterCommitStore extends SqlitePrimaryStore {
  _DropAfterCommitStore(SqlitePrimaryStore inner)
      : super(
          database: inner.database,
          registry: inner.registry,
          databaseUuid: inner.databaseUuid,
        );

  bool _dropNextRead = false;

  @override
  Future<T> readCommitted<T>(
      Future<T> Function(PrimaryTransaction tx) action) async {
    if (_dropNextRead) {
      _dropNextRead = false;
      throw const SocketException('synthetic disconnect after commit');
    }
    final result = await super.readCommitted(action);
    if (result is SyncReceipt) _dropNextRead = true;
    return result;
  }
}
