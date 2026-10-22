import 'dart:convert';
import 'dart:io';

import 'package:dentist_app/features/users/services/password_service.dart';
import 'package:dentist_app/models/database_models.dart' show Patient;
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('同一操作号再次保存不新增患者，也不覆盖第一次的内容', () async {
    final root = await Directory.systemTemp.createTemp('ai-operation-retry-');
    const uuid = 'cccccccccccccccccccccccccccccccc';
    const device = 'dddddddddddddddddddddddddddddddd';
    SyncRuntime.instance.configurationRequiresRestart = false;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.update(
      'users',
      {'password': PasswordService().hashPassword('replica-test-password')},
      where: 'id = ?',
      whereArgs: [1],
    );
    await primary.database.close();
    final config = Directory('${root.path}/config');
    await config.create();
    await File('${config.path}/sync_profile_v2.json').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': device,
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': 300,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': '${root.path}/primary.sqlite',
        'data_directory': '${root.path}/data',
      }),
    );
    final attached = await SyncSessionFactory.attachFromConfigDirectory(
      config.path,
    );
    final session = attached!;
    try {
      await session.recoverAfterAuthentication(1);
      session.markOffline('ai-operation-test');
      final now = DateTime(2026, 10, 19, 9);
      final operationId = newSyncHexId();
      final first = SavedOperationCapture();
      final firstId = await session.saveAggregate(
        type: CommandType.patientSave,
        operationId: operationId,
        capture: first,
        fields: replicaFields(
          session,
          'patients',
          Patient(
            name: '第一次',
            age: 30,
            gender: '男',
            phone: '',
            createdAt: now,
            updatedAt: now,
          ).toMap(),
        ),
      );
      final second = SavedOperationCapture();
      final secondId = await session.saveAggregate(
        type: CommandType.patientSave,
        operationId: operationId,
        capture: second,
        fields: replicaFields(
          session,
          'patients',
          Patient(
            name: '第二次不应写入',
            age: 31,
            gender: '女',
            phone: '',
            createdAt: now,
            updatedAt: now,
          ).toMap(),
        ),
      );
      expect(secondId, firstId);
      expect(second.operationId, operationId);
      expect(await session.cache.query('patients'), hasLength(1));
      expect((await session.cache.query('patients')).single['name'], '第一次');
      expect(await session.pendingTasks(), hasLength(1));
    } finally {
      await SyncRuntime.instance.releaseSession();
      await root.delete(recursive: true);
    }
  });
}
