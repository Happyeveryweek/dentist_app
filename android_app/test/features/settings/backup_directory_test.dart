import 'dart:io';
import 'dart:convert';

import 'package:dentist_app/features/settings/services/backup_directory.dart';
import 'package:dentist_app/features/settings/services/local_backup_service.dart';
import 'package:dentist_app/features/settings/widgets/backup_restore_section.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// 模拟系统授权目录协议；数据库快照、校验、还原均使用真实 SQLite 和文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dentist_app/backup_directory');
  const target = LocalBackupTarget.standalone;
  const firstTree = 'content://test/tree/first';
  const secondTree = 'content://test/tree/second';
  late Directory root;
  late String source;
  late LocalBackupService service;
  late DateTime now;
  String? picked;
  var denied = false;
  var failUpload = false;
  var invalidMetadata = false;
  Future<Directory> remote(String tree, String type) async =>
      Directory(p.join(root.path, tree == firstTree ? 'first' : 'second', type))
        ..createSync(recursive: true);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('backup_directory_test_');
    source = p.join(root.path, 'clinic.sqlite');
    final db = await openDatabase(source, singleInstance: false);
    await db.execute(
      'CREATE TABLE patients(id INTEGER PRIMARY KEY, name TEXT)',
    );
    await db.insert('patients', {'name': '原数据'});
    await db.close();
    now = DateTime(2026, 10, 21, 10);
    picked = firstTree;
    denied = false;
    failUpload = false;
    invalidMetadata = false;
    service = LocalBackupService(
      rootDirectory: () async => p.join(root.path, 'internal'),
      standalonePath: () async => source,
      temporaryDirectory: () async => root,
      now: () => now,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'choose') {
            return picked == null
                ? null
                : {
                  'uri': picked,
                  'label': picked == firstTree ? '文件夹一' : '文件夹二',
                };
          }
          if (denied) {
            throw PlatformException(
              code: 'permission_lost',
              message: '备份文件夹授权已失效，请重新选择文件夹',
            );
          }
          final args = Map<String, Object?>.from(call.arguments as Map);
          if (call.method == 'check') return '文件夹一';
          final dir = await remote(
            args['tree'] as String,
            args['target'] as String,
          );
          final name = args['name'];
          if (call.method == 'upload' || call.method == 'download') {
            if (call.method == 'upload' && failUpload) {
              throw PlatformException(code: 'storage_error', message: '存储空间不足');
            }
            final local = args['directory'] as String;
            for (final suffix in [
              '',
              '.meta.json',
              if (args['target'] == 'replica') '.manifest.json',
            ]) {
              final filename = '$name$suffix';
              final from = p.join(
                call.method == 'upload' ? local : dir.path,
                filename,
              );
              final to = p.join(
                call.method == 'upload' ? dir.path : local,
                filename,
              );
              if (!await File(from).exists()) {
                throw PlatformException(
                  code: 'storage_error',
                  message: '缺少完整备份文件',
                );
              }
              await File(from).copy(to);
            }
            return call.method == 'upload' ? '${args['tree']}/$name' : null;
          }
          if (call.method == 'list') {
            if (invalidMetadata) {
              return [
                {'name': '../clinic.sqlite', 'metadata': '{}'},
                {'name': 'standalone_1.sqlite', 'metadata': '{'},
                {
                  'name': 'standalone_2.sqlite',
                  'metadata': '{"target":"replica"}',
                },
              ];
            }
            final rows = <Map<String, Object?>>[];
            await for (final file in dir.list()) {
              if (file is! File || !file.path.endsWith('.meta.json')) continue;
              final backup = File(
                file.path.replaceFirst(RegExp(r'\.meta\.json$'), ''),
              );
              rows.add({
                'name': p.basename(backup.path),
                'metadata': await file.readAsString(),
                'uri':
                    await backup.exists()
                        ? '${args['tree']}/${p.basename(backup.path)}'
                        : null,
                'size': await backup.exists() ? await backup.length() : null,
                'manifest': await File('${backup.path}.manifest.json').exists(),
              });
            }
            return rows;
          }
          if (call.method == 'delete') {
            for (final suffix in ['', '.meta.json', '.manifest.json']) {
              final file = File(p.join(dir.path, '$name$suffix'));
              if (await file.exists()) await file.delete();
            }
            return null;
          }
          throw UnimplementedError(call.method);
        });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  test('选择、取消、切换及恢复默认保留原备份，重建服务仍使用所选目录', () async {
    final internal = await service.backup(target);
    await service.chooseDirectory(target);
    expect((await LocalBackupSettings.load(target)).directoryUri, firstTree);
    expect((await LocalBackupSettings.load(target)).lastBackupAt, isNull);
    expect(
      await service.directoryDescription(target),
      contains('文件夹一/dentist_app_backups/standalone'),
    );
    now = now.add(const Duration(minutes: 1));
    final entry = await service.backup(target);
    expect(entry.documentName, 'standalone_20261021_100100.sqlite');
    final sameSecond = await service.backup(target);
    expect(sameSecond.documentName, 'standalone_20261021_100100_01.sqlite');
    await service.delete(sameSecond);
    expect(entry.directoryUri, firstTree);
    expect((await service.list(target, verify: true)).single.verified, isTrue);
    expect(File(internal.path).existsSync(), isTrue);
    picked = null;
    await service.chooseDirectory(target);
    expect((await LocalBackupSettings.load(target)).directoryUri, firstTree);
    picked = secondTree;
    await service.chooseDirectory(target);
    expect(await service.list(target), isEmpty);
    expect(
      (await (await remote(firstTree, target.name)).list().toList()).length,
      2,
    );
    await service.useDefaultDirectory(target);
    expect((await service.list(target)).single.path, internal.path);
    picked = firstTree;
    await service.chooseDirectory(target);
    final restarted = LocalBackupService(
      rootDirectory: () async => p.join(root.path, 'internal'),
      standalonePath: () async => source,
      temporaryDirectory: () async => root,
      now: () => now,
    );
    expect(
      (await restarted.list(target)).single.documentName,
      entry.documentName,
    );
    expect(
      (await LocalBackupSettings.load(LocalBackupTarget.replica)).directoryUri,
      isNull,
    );
  });

  test('手动和自动备份写入同一目录，保留份数只清理当前目录', () async {
    final internal = await service.backup(target);
    await service.chooseDirectory(target);
    await LocalBackupSettings.saveKeep(target, 3);
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(days: 1));
      expect((await service.runAutoBackupIfDue())[target], contains('自动备份完成'));
    }
    final entries = await service.list(target, verify: true);
    expect(entries, hasLength(3));
    expect(entries.every((entry) => entry.auto && entry.verified), isTrue);
    expect(File(internal.path).existsSync(), isTrue);
    await service.delete(entries.first);
    expect(await service.list(target), hasLength(2));
  });

  test('授权或写入失败不回退、不更新成功时间，临时快照清理', () async {
    await service.chooseDirectory(target);
    denied = true;
    await expectLater(
      service.backup(target),
      throwsA(isA<BackupDirectoryException>()),
    );
    await expectLater(
      service.list(target),
      throwsA(isA<BackupDirectoryException>()),
    );
    expect((await service.runAutoBackupIfDue())[target], contains('授权已失效'));
    denied = false;
    failUpload = true;
    await expectLater(
      service.backup(target),
      throwsA(isA<BackupDirectoryException>()),
    );
    expect((await LocalBackupSettings.load(target)).lastBackupAt, isNull);
    expect(await service.list(target), isEmpty);
    expect(await Directory(p.join(root.path, 'internal')).exists(), isFalse);
    expect(
      (await root.list().toList()).where(
        (file) => p.basename(file.path).startsWith('backup_transfer_'),
      ),
      isEmpty,
    );
  });

  test('外部备份还原真实 SQLite，篡改哈希时拒绝且不改原数据', () async {
    await service.chooseDirectory(target);
    final entry = await service.backup(target);
    var db = await openDatabase(source, singleInstance: false);
    await db.insert('patients', {'name': '新数据'});
    await db.close();
    now = now.add(const Duration(minutes: 1));
    expect(await service.restore(entry), contains('已还原'));
    db = await openDatabase(source, singleInstance: false);
    expect((await db.query('patients')).map((row) => row['name']), ['原数据']);
    await db.close();
    expect(await service.list(target), hasLength(2));
    final data = File(
      p.join((await remote(firstTree, target.name)).path, entry.documentName),
    );
    final bytes = await data.readAsBytes();
    bytes[bytes.length - 1] ^= 1;
    await data.writeAsBytes(bytes);
    expect((await service.list(target, verify: true)).last.verified, isFalse);
    await expectLater(
      service.restore(entry),
      throwsA(isA<LocalBackupException>()),
    );
    db = await openDatabase(source, singleInstance: false);
    expect(await db.query('patients'), hasLength(1));
    await db.close();
  });

  test('外部输入损坏、错误类型和路径穿越记录不进入备份列表', () async {
    await service.chooseDirectory(target);
    invalidMetadata = true;
    expect(await service.list(target), isEmpty);
  });

  test('MySQL 副本完整传输 manifest，缺失时不可还原，完整备份可真实恢复', () async {
    const uuid = 'abababababababababababababababab';
    const device = 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd';
    final primaryPath = p.join(root.path, 'primary.sqlite');
    final primary = await SqlitePrimaryStore.open(
      path: primaryPath,
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.close();
    final config = await Directory(p.join(root.path, 'config')).create();
    await File(p.join(config.path, 'sync_profile_v2.json')).writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': device,
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': 30,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': primaryPath,
        'data_directory': p.join(root.path, 'data'),
      }),
    );
    final runtime = SyncRuntime.instance;
    final oldRestart = runtime.configurationRequiresRestart;
    runtime.configurationRequiresRestart = false;
    try {
      final session =
          (await SyncSessionFactory.attachFromConfigDirectory(config.path))!;
      await session.recoverAfterAuthentication(1);
      final replica = LocalBackupService(
        session: () => session,
        rootDirectory: () async => p.join(root.path, 'internal'),
        temporaryDirectory: () async => root,
      );
      await replica.chooseDirectory(LocalBackupTarget.replica);
      final entry = await replica.backup(LocalBackupTarget.replica);
      expect(entry.documentName, matches(r'^replica_\d{8}_\d{6}\.sqlite$'));
      final externalDir = await remote(firstTree, 'replica');
      final manifest = File(
        p.join(externalDir.path, '${entry.documentName}.manifest.json'),
      );
      final original = await manifest.readAsBytes();
      expect(
        (await replica.list(
          LocalBackupTarget.replica,
          verify: true,
        )).single.verified,
        isTrue,
      );
      await manifest.delete();
      expect(
        (await replica.list(LocalBackupTarget.replica)).single.verified,
        isFalse,
      );
      await expectLater(
        replica.restore(entry),
        throwsA(isA<BackupDirectoryException>()),
      );
      expect(await session.cache.query('users'), isNotEmpty);
      await manifest.writeAsBytes(original);
      final cachePath = session.cache.path;
      expect(await replica.restore(entry), contains('本地副本已还原'));
      final restored = await openDatabase(
        cachePath,
        readOnly: true,
        singleInstance: false,
      );
      expect(await restored.query('users'), isNotEmpty);
      await restored.close();
    } finally {
      await runtime.releaseSession();
      runtime.configurationRequiresRestart = oldRestart;
    }
  });

  testWidgets('备份位置显示与授权失效提示，可恢复默认，窄屏无溢出', (tester) async {
    Future<void> waitFor(String text) async {
      for (var i = 0; i < 200 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    await service.chooseDirectory(target);
    denied = true;
    await tester.binding.setSurfaceSize(const Size(320, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BackupRestoreSection(service: service))),
    );
    await waitFor('备份文件夹授权已失效，请重新选择文件夹');
    expect(find.text('备份位置'), findsOneWidget);
    expect(find.text('备份文件夹授权已失效，请重新选择文件夹'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('恢复默认'));
    await tester.tap(find.text('恢复默认'));
    await waitFor('应用内部目录（默认）');
    expect((await LocalBackupSettings.load(target)).directoryUri, isNull);
    expect(find.text('应用内部目录（默认）'), findsOneWidget);
  });
}
