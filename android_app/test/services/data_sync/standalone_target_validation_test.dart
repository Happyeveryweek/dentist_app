import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/services/data_sync/sync_configuration.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory root;
  late SyncConfigurationService service;
  late String file;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('standalone-target-');
    file = '${root.path}/clinic.sqlite';
    service = SyncConfigurationService(
      store: SyncConfigurationStore('${root.path}/config'),
      readCredential: (_) async => '',
      writeCredential: (_, __) async {},
    );
  });
  tearDown(() async {
    final runtime = SyncRuntime.instance;
    runtime.configurationRequiresRestart = false;
    runtime.requiresConfiguredSession = false;
    await root.delete(recursive: true);
  });

  test('独立库测试与保存不以完整业务结构或默认值差异为前提', () async {
    final db = await openDatabase(file, singleInstance: false);
    await db.execute(
      'CREATE TABLE users (id INTEGER PRIMARY KEY, username TEXT)',
    );
    await db.execute(
      'CREATE TABLE patients (id INTEGER PRIMARY KEY, '
      'name VARCHAR(100), first_visit_date DATETIME, '
      'extra_note TEXT DEFAULT \'legacy\')',
    );
    final before = await db.rawQuery(
      'SELECT sql FROM sqlite_master ORDER BY name',
    );
    await db.close();
    expect(await service.inspectStandaloneTarget(file), isEmpty);
    await service.selectStandalone(file);
    expect((await service.store.read())?['standalone_sqlite_path'], file);
    final after = await openDatabase(
      file,
      readOnly: true,
      singleInstance: false,
    );
    expect(
      await after.rawQuery('SELECT sql FROM sqlite_master ORDER BY name'),
      before,
    );
    await after.close();
  });

  test('改名后的专属副本仍拒绝作为独立库且保留原配置', () async {
    final db = await openDatabase(file, singleInstance: false);
    await db.execute('CREATE TABLE users (id INTEGER PRIMARY KEY)');
    await db.execute('CREATE TABLE patients (id INTEGER PRIMARY KEY)');
    await db.execute('CREATE TABLE app_local_id_allocators (id INTEGER)');
    await db.close();
    expect(await service.inspectStandaloneTarget(file), isNotEmpty);
    await expectLater(
      service.selectStandalone(file),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await service.store.read(), isNull);
  });

  test('非数据库文件和不存在的文件不能保存或被自动创建', () async {
    await expectLater(service.inspectStandaloneTarget(file), throwsA(anything));
    expect(await File(file).exists(), isFalse);
    await File(file).writeAsString('this is not sqlite');
    await expectLater(service.selectStandalone(file), throwsA(anything));
    expect(await service.store.read(), isNull);
    expect(await File(file).readAsString(), 'this is not sqlite');
  });
}
