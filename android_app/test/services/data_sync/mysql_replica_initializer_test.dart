import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app/services/data_sync/mysql_replica_initializer.dart';
import 'package:dentist_app/services/data_sync/mysql_replica_path.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/primary_store.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/replica_initialization_files.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';

const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const device = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const stamp = '2026-11-07 09:00:00';

class _Primary extends MemoryPrimaryStore {
  _Primary() : super(databaseUuid: uuid);
  bool failDownload = false;
  bool failRead = false;
  @override
  Future<T> readCommitted<T>(Future<T> Function(PrimaryTransaction tx) action) {
    if (failRead) throw const SocketException('synthetic disconnected');
    return super.readCommitted(action);
  }

  @override
  Future<T> repeatableRead<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    if (failDownload) throw const SocketException('synthetic download failure');
    return super.repeatableRead(action);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String source;
  late File config;
  late _Primary primary;
  late PatientSyncSession session;
  final runtime = SyncRuntime.instance;
  final registry = SyncTableRegistry.instance;
  final factory = ReplicaDatabaseFactory(registry);
  Map<String, Object?> patient(String name) => {
    'name': name,
    'gender': '男',
    'age': 30,
    'first_visit_date': stamp,
    'created_at': stamp,
    'updated_at': stamp,
  };
  Future<void> open(String file) async {
    final db =
        await File(file).exists()
            ? await factory.openExisting(file)
            : await factory.createEmpty(file);
    session = PatientSyncSession(
      store: primary,
      cache: db,
      databaseUuid: uuid,
      deviceId: device,
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    runtime.bindSession(session);
    await session.restoreLocalState();
    if (!session.snapshotComplete) await session.publishInitialSnapshot();
    await session.recoverAfterAuthentication(1);
  }

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    await runtime.releaseSession();
    runtime.stopAutoSync();
    runtime.configurationRequiresRestart = false;
    root = await Directory.systemTemp.createTemp('replica-initialize-');
    primary = _Primary();
    primary.putRow('users', 1, {
      for (final column in registry.require('users').columns) column.name: null,
      'username': 'test',
      'email': 'test@example.com',
      'password': 'synthetic',
      'role': 'admin',
      'doctor': '测试医生',
      'created_at': stamp,
      'updated_at': stamp,
    });
    primary.putRow('patients', 1, {
      for (final column in registry.require('patients').columns)
        column.name: null,
      ...patient('主库患者'),
    });
    source = p.join(root.path, 'mysql_cache', uuid, 'cache_v1.sqlite');
    config = File(p.join(root.path, 'config', SyncProfileV2.fileName));
    await config.parent.create();
    await config.writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'primary_kind': 'mysql',
        'mysql_database_uuid': uuid,
        'device_id': device,
        'data_directory': root.path,
        'mysql': {'database': 'dental_clinic'},
      }),
    );
    SyncSessionFactory.configDirectory = config.parent.path;
    await open(source);
  });
  tearDown(() async {
    await runtime.releaseSession();
    await session.close();
    runtime.configurationRequiresRestart = false;
    SyncSessionFactory.configDirectory = null;
    await root.delete(recursive: true);
  });

  Future<void> seedLocalWork() async {
    primary.failRead = true;
    session.markOffline('synthetic offline');
    await session.enableEmergencyOffline();
    await session.createPatient(patient('本机未上传'));
    primary.failRead = false;
    await session.cache.insert('app_local_conflicts', {
      'operation_id': 'cccccccccccccccccccccccccccccccc',
      'error_code': 'conflict',
      'base_json': '{}',
      'local_json': '{}',
      'remote_json': '{}',
      'detected_at': stamp,
    });
    await session.cache.insert('app_local_repairs', {
      'repair_id': 'dddddddddddddddddddddddddddddddd',
      'database_uuid': uuid,
      'actor_user_id': 1,
      'phase': 'rebuilding',
      'action': 'reedit',
      'frozen_operations_json': '[]',
      'drafts_json': '{}',
      'replacement_map_json': '{}',
      'created_at': stamp,
      'updated_at': stamp,
    });
    session.repairPending = true;
    session.openConflicts = 1;
    session.blockedMessage = '存在待处理恢复';
  }

  for (final newStyle in [false, true]) {
    test('${newStyle ? '新命名' : '旧命名'}副本初始化丢弃本机任务而不上传主库，保留无关文件', () async {
      if (newStyle) {
        final next = newMysqlReplicaPath(root.path, uuid, 'dental_clinic');
        await session.close();
        await File(next).parent.create(recursive: true);
        await File(source).rename(next);
        source = next;
        await open(source);
      }
      final unrelated = File(p.join(File(source).parent.path, 'unrelated.txt'));
      await unrelated.writeAsString('keep');
      final independent = File(p.join(root.path, 'independent.sqlite'));
      await independent.writeAsString('independent');
      final otherReplica = File(
        p.join(
          root.path,
          'mysql_cache',
          'mysql_dental_clinic__cccccccccccccccccccccccccccccccc',
          'mysql_dental_clinic_replica.sqlite',
        ),
      );
      await otherReplica.parent.create();
      await otherReplica.writeAsString('other primary');
      await seedLocalWork();
      await session.cache.update('app_local_sync_state', {
        'last_pulled_revision': 999,
      });
      final before = {
        for (final table in primary.rows.entries)
          table.key: {
            for (final row in table.value.entries)
              row.key: Map<String, Object?>.from(row.value),
          },
      };
      final revision = primary.currentRevision;
      final receipts = primary.receipts.length;
      final result = await session.initializeReplica(confirmed: true);
      expect(
        result.path,
        newMysqlReplicaPath(root.path, uuid, 'dental_clinic'),
      );
      expect(result.cleanupPending, isFalse);
      expect(
        await File('$source$replicaBeforeInitializationSuffix').exists(),
        isFalse,
      );
      if (!newStyle) expect(await File(source).exists(), isFalse);
      expect(await unrelated.readAsString(), 'keep');
      expect(await independent.readAsString(), 'independent');
      expect(await otherReplica.readAsString(), 'other primary');
      expect(primary.rows, before);
      expect(primary.currentRevision, revision);
      expect(primary.receipts.length, receipts);
      final db = await factory.openExisting(result.path);
      try {
        expect((await db.query('patients')).single['name'], '主库患者');
        for (final table in ReplicaDatabaseFactory.localTables) {
          if (table == 'app_local_sync_state' ||
              table == 'app_local_row_state') {
            continue;
          }
          expect(await db.query(table), isEmpty, reason: table);
        }
      } finally {
        await db.close();
      }
      expect(runtime.configurationRequiresRestart, isTrue);
      expect(runtime.session, isNull);
      expect(
        await resolveMysqlReplicaPath(
          dataDirectory: root.path,
          databaseUuid: uuid,
          databaseName: 'dental_clinic',
        ),
        result.path,
      );
    });
  }
  test('启动仅清理本主库遗留的初始化临时目录', () async {
    final stage = Directory(
      p.join(root.path, 'mysql_cache', '.initialize_${uuid}_abandoned'),
    );
    await stage.create();
    await File(
      p.join(stage.path, 'candidate.sqlite'),
    ).writeAsString('synthetic');
    final other = Directory(
      p.join(
        root.path,
        'mysql_cache',
        '.initialize_cccccccccccccccccccccccccccccccc_abandoned',
      ),
    );
    await other.create();
    await recoverReplicaInitialization(root.path, uuid, deviceId: device);
    expect(await stage.exists(), isFalse);
    expect(await other.exists(), isTrue);
    expect(await File(source).exists(), isTrue);
  });
  test('已发布副本设备身份不符，不清理原文件', () async {
    await session.close();
    final previous = await File(
      source,
    ).copy('$source$replicaBeforeInitializationSuffix');
    final db = await factory.openExisting(source);
    await db.update('app_local_sync_state', {
      'device_id': 'cccccccccccccccccccccccccccccccc',
    });
    await db.close();
    await expectLater(
      recoverReplicaInitialization(root.path, uuid, deviceId: device),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await previous.exists(), isTrue);
  });
  for (final change in ['identity', 'standalone', 'logout']) {
    test('初始化前 $change 校验失败，不关闭或替换副本', () async {
      if (change == 'logout') {
        session.revokeWriteAuthentication();
      } else {
        final raw =
            jsonDecode(await config.readAsString()) as Map<String, dynamic>;
        raw[change == 'identity' ? 'mysql_database_uuid' : 'selected_source'] =
            change == 'identity'
                ? 'cccccccccccccccccccccccccccccccc'
                : 'sqlite_standalone';
        await config.writeAsString(jsonEncode(raw));
      }
      await expectLater(
        session.initializeReplica(confirmed: true),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(session.cache.isOpen, isTrue);
      expect(await File(source).exists(), isTrue);
    });
  }

  test('未确认不得下载或删除，原副本保持打开', () async {
    await expectLater(
      session.initializeReplica(confirmed: false),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(session.cache.isOpen, isTrue);
    expect(await File(source).exists(), isTrue);
    expect(runtime.configurationRequiresRestart, isFalse);
  });
  test('下载失败保留所有旧数据和任务，清理本次临时目录', () async {
    await seedLocalWork();
    final tasks = await session.cache.query('app_local_outbox');
    primary.failDownload = true;
    await expectLater(
      session.initializeReplica(confirmed: true),
      throwsA(isA<SocketException>()),
    );
    expect(await session.cache.query('app_local_outbox'), tasks);
    expect(await session.cache.query('app_local_repairs'), isNotEmpty);
    expect(session.cache.isOpen, isTrue);
    expect(runtime.configurationRequiresRestart, isFalse);
    final entries =
        await Directory(p.dirname(File(source).parent.path)).list().toList();
    expect(
      entries.where((e) => p.basename(e.path).startsWith('.initialize_')),
      isEmpty,
    );
  });
  test('主库身份／协议不符不替换原文件', () async {
    primary.schema = schemaVersion + 1;
    await expectLater(
      session.initializeReplica(confirmed: true),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await File(source).exists(), isTrue);
    expect(session.cache.isOpen, isTrue);
  });
  for (final change in ['configuration', 'authentication', 'session']) {
    test('下载期间 $change 变化拒绝切换', () async {
      final initializer = MysqlReplicaInitializer(
        onPhase: (phase) async {
          if (phase != 'candidate_ready') return;
          if (change == 'configuration') {
            final raw =
                jsonDecode(await config.readAsString()) as Map<String, dynamic>;
            raw['selected_source'] = 'sqlite_standalone';
            await config.writeAsString(jsonEncode(raw));
          } else if (change == 'authentication') {
            session.revokeWriteAuthentication();
          } else {
            runtime.session = null;
          }
        },
      );
      await expectLater(
        initializer.initialize(session, confirmed: true),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(await File(source).exists(), isTrue);
      expect(session.cache.isOpen, isTrue);
    });
  }
  for (final phase in ['before_install', 'after_install']) {
    test('$phase 文件切换异常恢复原副本并要求重启', () async {
      final initializer = MysqlReplicaInitializer(
        onPhase: (name) async {
          if (name == phase) throw StateError('synthetic install failure');
        },
      );
      await expectLater(
        initializer.initialize(session, confirmed: true),
        throwsStateError,
      );
      expect(await File(source).exists(), isTrue);
      expect(
        await File('$source$replicaBeforeInitializationSuffix').exists(),
        isFalse,
      );
      final db = await factory.openExisting(source);
      expect((await db.query('patients')).single['name'], '主库患者');
      await db.close();
      expect(runtime.configurationRequiresRestart, isTrue);
      expect(
        await File(
          newMysqlReplicaPath(root.path, uuid, 'dental_clinic'),
        ).exists(),
        isFalse,
      );
    });
  }
  test('切换前中断：启动恢复旧文件，不创建空副本', () async {
    await session.close();
    await File(source).rename('$source$replicaBeforeInitializationSuffix');
    await recoverReplicaInitialization(root.path, uuid);
    expect(await File(source).exists(), isTrue);
    expect(
      await resolveMysqlReplicaPath(
        dataDirectory: root.path,
        databaseUuid: uuid,
        databaseName: 'dental_clinic',
      ),
      source,
    );
  });
  test('新副本已发布但旧文件未清理：校验后清理原文件及空旧目录', () async {
    final before = await File(source).readAsBytes();
    final result = await session.initializeReplica(confirmed: true);
    final previous = File('$source$replicaBeforeInitializationSuffix');
    await previous.parent.create(recursive: true);
    await previous.writeAsBytes(before);
    await recoverReplicaInitialization(root.path, uuid);
    expect(await previous.exists(), isFalse);
    expect(await previous.parent.exists(), isFalse);
    expect(await File(result.path).exists(), isTrue);
  });
  test('已发布文件损坏：不得清理中断时保留的原副本', () async {
    await session.close();
    final previous = await File(
      source,
    ).rename('$source$replicaBeforeInitializationSuffix');
    final broken = File(newMysqlReplicaPath(root.path, uuid, 'dental_clinic'));
    await broken.parent.create(recursive: true);
    await broken.writeAsString('not a database');
    await expectLater(
      recoverReplicaInitialization(root.path, uuid),
      throwsA(isA<DatabaseException>()),
    );
    expect(await previous.exists(), isTrue);
  });
}
