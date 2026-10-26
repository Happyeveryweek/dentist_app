import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app_windows/services/data_sync/sync_configuration.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory root;
  late SyncConfigurationService service;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('standalone-allow-create-');
    service = SyncConfigurationService(
      store: SyncConfigurationStore(p.join(root.path, 'config')),
      readCredential: (_) async => '',
      writeCredential: (_, __) async {},
    );
    SyncRuntime.instance.session = null;
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncRuntime.instance.requiresConfiguredSession = false;
  });

  tearDown(() async {
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncRuntime.instance.requiresConfiguredSession = false;
    await root.delete(recursive: true);
  });

  test('首次独立库允许创建默认空库后再保存', () async {
    final target = p.join(root.path, 'data', 'clinic_standalone.sqlite');
    expect(await File(target).exists(), isFalse);
    await service.selectStandaloneAllowCreate(target);
    expect(await File(target).exists(), isTrue);
    final raw = await service.store.read();
    expect(raw?['selected_source'], 'sqlite_standalone');
    final saved = raw?['standalone_sqlite_path'];
    expect(saved, isA<String>());
    expect(await File(saved as String).exists(), isTrue);
    final db =
        await openDatabase(saved, readOnly: true, singleInstance: false);
    final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('users','patients')");
    expect(tables.length, 2);
    await db.close();
  });
}
