import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('新离线任务和编辑上下文记录操作时间，不使用历史固定日期', () async {
    final root = await Directory.systemTemp.createTemp(
      'session-time-contract-',
    );
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final registry = SyncTableRegistry.instance;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    final cache = await ReplicaDatabaseFactory(
      registry,
    ).createEmpty('${root.path}/cache.sqlite');
    final session = PatientSyncSession(
      store: primary,
      cache: cache,
      databaseUuid: uuid,
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      registry: registry,
      reconnectSeconds: 30,
    );
    SyncRuntime.instance.configurationRequiresRestart = false;
    try {
      await session.publishInitialSnapshot();
      session.markOffline('isolated regression');
      final before = DateTime.now().subtract(const Duration(seconds: 1));
      await session.createPatient({
        'name': '测试患者',
        'gender': '男',
        'first_visit_date': '2026-10-01 09:00:00',
        'created_at': '2026-10-01 09:00:00',
        'updated_at': '2026-10-01 09:00:00',
      });
      final task = (await cache.query('app_local_outbox')).single;
      final context = (await cache.query('app_local_edit_contexts')).single;
      for (final stamp in [
        task['created_at'],
        task['updated_at'],
        context['created_at'],
      ]) {
        expect(
          DateTime.parse(stamp as String).isAfter(before),
          isTrue,
          reason: '本次操作的任务元数据时间必须为操作发生时间',
        );
      }
      expect(
        (await cache.query('patients')).single['first_visit_date'],
        '2026-10-01 09:00:00',
      );
    } finally {
      await session.close();
      if (cache.isOpen) await cache.close();
      if (primary.database.isOpen) await primary.database.close();
      await root.delete(recursive: true);
    }
  });
}
