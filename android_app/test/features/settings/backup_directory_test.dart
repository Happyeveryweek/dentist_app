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
          var dir = await remote(
            args['tree'] as String,
            args['target'] as String,
          );
          final name = args['name'];
          if (args['grouped'] == true &&
              name is String &&
              call.method != 'list') {
            dir = Directory(p.join(dir.path, p.basenameWithoutExtension(name)));
            if (call.method == 'upload') await dir.create();
          }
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
            await for (final file in dir.list(
              recursive: true,
              followLinks: false,
            )) {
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
                'grouped': p.dirname(backup.path) != dir.path,
              });
            }
            return rows;
          }
          if (call.method == 'delete') {
            for (final suffix in ['', '.meta.json', '.manifest.json']) {
              final file = File(p.join(dir.path, '$name$suffix'));
              if (await file.exists()) await file.delete();
            }
            if (args['grouped'] == true && await dir.list().isEmpty) {
              await dir.delete();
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
      '文件夹一（content://test/tree/first）/dentist_app_backups/standalone',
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
      1,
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
  test('旧的末级目录标签也显示完整内部存储层级，不改授权和备份设置', () async {
    const uri =
        'content://com.android.externalstorage.documents/tree/primary%3AAlarms%2Fdentist_app_backups%2Freplica';
    await LocalBackupSettings.saveDirectory(target, uri, 'replica');
    await LocalBackupSettings.saveLast(target, now);
    expect(
      await service.directoryDescription(target),
      '内部共享存储/Alarms/dentist_app_backups/replica/dentist_app_backups/standalone',
    );
    final settings = await LocalBackupSettings.load(target);
    expect(settings.directoryUri, uri);
    expect(settings.lastBackupAt, now);
  });
  test('同名目录在外部存储和内部存储能明确区分', () async {
    const uri =
        'content://com.android.externalstorage.documents/tree/0000-0000%3AAlarms%2Fdentist_app_backups%2Freplica';
    await LocalBackupSettings.saveDirectory(target, uri, 'replica');
    expect(
      await service.directoryDescription(target),
      '外部存储（0000-0000）/Alarms/dentist_app_backups/replica/dentist_app_backups/standalone',
    );
  });
  test('完整展示根目录、中文空格和其他提供方的 URI，不猜测物理路径', () {
    expect(
      BackupDirectory.displayTreePath(
        'content://com.android.externalstorage.documents/tree/primary%3A',
      ),
      '内部共享存储',
    );
    expect(
      BackupDirectory.displayTreePath(
        'content://com.android.externalstorage.documents/tree/primary%3A%E5%A4%87%E4%BB%BD%20%E7%9B%AE%E5%BD%95%2F2026',
      ),
      '内部共享存储/备份 目录/2026',
    );
    const cloud = 'content://cloud.example/tree/opaque%3A12';
    expect(BackupDirectory.displayTreePath(cloud, label: '云备份'), '云备份（$cloud）');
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
  test('授权目录旧平铺与新文件夹兼容列表和还原', () async {
    await service.chooseDirectory(target);
    final first = await service.backup(target);
    final folder = await remote(firstTree, target.name);
    final group = Directory(
      p.join(folder.path, p.basenameWithoutExtension(first.documentName!)),
    );
    await for (final file in group.list()) {
      if (file is File) {
        await file.copy(p.join(folder.path, p.basename(file.path)));
      }
    }
    await group.delete(recursive: true);
    now = now.add(const Duration(minutes: 1));
    final second = await service.backup(target);
    expect(second.grouped, isTrue);
    final list = await service.list(target, verify: true);
    expect(list, hasLength(2));
    expect(list.first.grouped, isTrue);
    expect(list.last.grouped, isFalse);
    expect(list.every((entry) => entry.verified), isTrue);
    expect(await service.restore(list.last), contains('已还原'));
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
      p.join(
        (await remote(firstTree, target.name)).path,
        p.basenameWithoutExtension(entry.documentName!),
        entry.documentName,
      ),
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
        p.join(
          externalDir.path,
          p.basenameWithoutExtension(entry.documentName!),
          '${entry.documentName}.manifest.json',
        ),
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
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认').last);
    await waitFor('应用内部目录（默认）');
    expect((await LocalBackupSettings.load(target)).directoryUri, isNull);
    expect(find.text('应用内部目录（默认）'), findsOneWidget);
  });
  testWidgets('窄屏大字体展示完整长路径，可选择复制且不会省略', (tester) async {
    const selected =
        'content://com.android.externalstorage.documents/tree/primary%3AAlarms%2Fdentist_app_backups%2Freplica';
    await LocalBackupSettings.saveDirectory(target, selected, 'replica');
    const expected =
        '内部共享存储/Alarms/dentist_app_backups/replica/dentist_app_backups/standalone';
    await tester.binding.setSurfaceSize(const Size(320, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child ?? const SizedBox.shrink(),
            ),
        home: Scaffold(body: BackupRestoreSection(service: service)),
      ),
    );
    final path = find.byKey(const ValueKey('backup-directory-full-path'));
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (path.evaluate().isNotEmpty &&
          tester.widget<SelectableText>(path).data == expected) {
        break;
      }
    }
    await tester.pumpAndSettle();
    expect(tester.widget<SelectableText>(path).data, expected);
    expect(tester.widget<SelectableText>(path).maxLines, isNull);
    expect(tester.getSize(path).height, greaterThan(40));
    expect(tester.takeException(), isNull);
  });
}
