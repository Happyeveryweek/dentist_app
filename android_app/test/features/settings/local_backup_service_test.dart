import 'dart:io';

import 'package:dentist_app/features/settings/services/local_backup_service.dart';
import 'package:dentist_app/features/patients/widgets/dental_cross_view.dart';
import 'package:dentist_app/features/patients/models/dental_chart_data.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Cache extends Fake implements Database {
  _Cache(this.path);
  @override
  final String path;
  int pending = 0;
  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async => [
    for (var i = 0; i < pending; i++)
      {'operation_id': 'op$i', 'status': 'pending'},
  ];
}

class _Session extends Fake implements PatientSyncSession {
  _Session(this.cache);
  @override
  final _Cache cache;
  set pending(int v) => cache.pending = v;
  @override
  int openConflicts = 0;
  @override
  bool repairPending = false;
  @override
  bool get authenticatedForMaintenance => true;
}

void main() {
  late Directory root;
  late String dbPath;
  var clock = DateTime(2026, 10, 21, 9);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('local_backup_test');
    dbPath = p.join(root.path, 'dentist.db');
    final db = await openDatabase(dbPath, singleInstance: false);
    await db.execute(
      'CREATE TABLE patients(id INTEGER PRIMARY KEY, name TEXT)',
    );
    await db.insert('patients', {'name': '张三'});
    await db.close();
    clock = DateTime(2026, 10, 21, 9);
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  });

  LocalBackupService service({PatientSyncSession? session}) =>
      LocalBackupService(
        rootDirectory: () async => p.join(root.path, 'backups'),
        standalonePath: () async => dbPath,
        session: () => session,
        now: () => clock,
      );

  Future<List<String>> names() async {
    final db = await openDatabase(dbPath, singleInstance: false);
    final rows = await db.query('patients', orderBy: 'id');
    await db.close();
    return [for (final r in rows) r['name'] as String];
  }

  test('手动备份生成快照与记录，列表最新在前且校验通过', () async {
    final s = service();
    final first = await s.backup(LocalBackupTarget.standalone);
    expect(p.basename(first.path), 'standalone_20261021_090000.sqlite');
    clock = clock.add(const Duration(hours: 1));
    await s.backup(LocalBackupTarget.standalone, auto: true);
    final list = await s.list(LocalBackupTarget.standalone, verify: true);
    expect(list, hasLength(2));
    expect(list.first.auto, isTrue);
    expect(list.last.path, first.path);
    expect(list.every((e) => e.verified), isTrue);
    final settings = await LocalBackupSettings.load(
      LocalBackupTarget.standalone,
    );
    expect(settings.lastBackupAt, clock);
    expect(settings.keep, 5);
    expect(settings.interval, AutoBackupInterval.daily);
  });

  test('保留份数 3/5/10，超出自动删除最旧的', () async {
    final s = service();
    await LocalBackupSettings.saveKeep(LocalBackupTarget.standalone, 3);
    for (var i = 0; i < 5; i++) {
      clock = clock.add(const Duration(minutes: 1));
      await s.backup(LocalBackupTarget.standalone);
    }
    final list = await s.list(LocalBackupTarget.standalone);
    expect(list, hasLength(3));
    expect(list.first.createdAt, clock);
    expect(
      () => LocalBackupSettings.saveKeep(LocalBackupTarget.standalone, 4),
      throwsArgumentError,
    );
  });
  test('新分组与旧平铺同时读取，旧备份仍可校验和还原', () async {
    final s = service();
    final first = await s.backup(LocalBackupTarget.standalone);
    final group = Directory(p.dirname(first.path));
    final flat = group.parent;
    await for (final file in group.list()) {
      if (file is File) {
        await file.copy(p.join(flat.path, p.basename(file.path)));
      }
    }
    await group.delete(recursive: true);
    clock = clock.add(const Duration(minutes: 1));
    final second = await s.backup(LocalBackupTarget.standalone);
    expect(
      p.basename(p.dirname(second.path)),
      p.basenameWithoutExtension(second.path),
    );
    final all = await s.list(LocalBackupTarget.standalone, verify: true);
    expect(all, hasLength(2));
    expect(all.every((entry) => entry.verified), isTrue);
    expect(p.dirname(all.last.path), flat.path);
    final db = await openDatabase(dbPath, singleInstance: false);
    await db.insert('patients', {'name': '新增数据'});
    await db.close();
    expect(await s.restore(all.last), contains('已还原'));
    expect(await names(), ['张三']);
  });

  test('同秒备份追加序号，旧随机文件名不进入列表，配套文件不覆盖', () async {
    final s = service();
    final first = await s.backup(LocalBackupTarget.standalone);
    final second = await s.backup(LocalBackupTarget.standalone);
    expect(p.basename(second.path), 'standalone_20261021_090000_01.sqlite');
    final dir = await s.directory(LocalBackupTarget.standalone);
    await File(
      p.join(dir, 'standalone_old123.sqlite'),
    ).writeAsBytes(await File(first.path).readAsBytes());
    await File(
      '${first.path}.meta.json',
    ).copy(p.join(dir, 'standalone_old123.sqlite.meta.json'));
    await File(
      p.join(dir, 'standalone_20261021_090000_02.sqlite.meta.json'),
    ).writeAsString('{}');
    final third = await s.backup(LocalBackupTarget.standalone);
    expect(p.basename(third.path), 'standalone_20261021_090000_03.sqlite');
    expect(await s.list(LocalBackupTarget.standalone), hasLength(3));
    expect(
      await File(p.join(dir, 'standalone_old123.sqlite')).exists(),
      isTrue,
    );
  });

  test('还原独立 SQLite：先备份当前文件，再替换为所选备份', () async {
    final s = service();
    final entry = await s.backup(LocalBackupTarget.standalone);
    final db = await openDatabase(dbPath, singleInstance: false);
    await db.insert('patients', {'name': '李四'});
    await db.close();
    expect(await names(), ['张三', '李四']);
    clock = clock.add(const Duration(minutes: 5));
    var closed = false;
    final message = await s.restore(
      entry,
      closeStandalone: () async => closed = true,
    );
    expect(message, contains('已还原'));
    expect(closed, isTrue);
    expect(await names(), ['张三']);
    final list = await s.list(LocalBackupTarget.standalone, verify: true);
    expect(list, hasLength(2), reason: '还原前自动备份了当前文件');
  });

  test('删除备份同时删除记录文件；被改动的备份拒绝还原', () async {
    final s = service();
    final a = await s.backup(LocalBackupTarget.standalone);
    clock = clock.add(const Duration(minutes: 1));
    final b = await s.backup(LocalBackupTarget.standalone);
    await s.delete(a);
    expect(File(a.path).existsSync(), isFalse);
    expect(File('${a.path}.meta.json').existsSync(), isFalse);
    await File(b.path).writeAsBytes([1, 2, 3], mode: FileMode.append);
    await expectLater(s.restore(b), throwsA(isA<LocalBackupException>()));
  });

  test('本地副本文件不能作为独立 SQLite 备份', () async {
    final db = await openDatabase(dbPath, singleInstance: false);
    await db.execute('CREATE TABLE app_local_outbox(id INTEGER)');
    await db.close();
    await expectLater(
      service().backup(LocalBackupTarget.standalone),
      throwsA(isA<LocalBackupException>()),
    );
  });

  test('本地副本有待上传、冲突或未完成恢复时禁止还原', () async {
    final session = _Session(_Cache(dbPath));
    final s = service(session: session);
    expect(await s.restoreBlocker(LocalBackupTarget.replica), isNull);
    session.pending = 3;
    session.openConflicts = 1;
    final reason = await s.restoreBlocker(LocalBackupTarget.replica);
    expect(reason, contains('3 条待上传'));
    expect(reason, contains('1 条冲突'));
    session
      ..pending = 0
      ..openConflicts = 0
      ..repairPending = true;
    expect(
      await s.restoreBlocker(LocalBackupTarget.replica),
      contains('未完成的恢复'),
    );
    expect(
      await service().restoreBlocker(LocalBackupTarget.replica),
      contains('未打开'),
    );
  });

  test('自动备份只在到期时执行，关闭后不执行，未配置对象跳过', () async {
    final s = service();
    var results = await s.runAutoBackupIfDue();
    expect(results.keys, [LocalBackupTarget.standalone]);
    clock = clock.add(const Duration(hours: 23));
    results = await s.runAutoBackupIfDue();
    expect(results, isEmpty);
    clock = clock.add(const Duration(hours: 1));
    results = await s.runAutoBackupIfDue();
    expect(results.keys, [LocalBackupTarget.standalone]);
    await LocalBackupSettings.saveInterval(
      LocalBackupTarget.standalone,
      AutoBackupInterval.weekly,
    );
    clock = clock.add(const Duration(days: 6));
    expect(await s.runAutoBackupIfDue(), isEmpty);
    clock = clock.add(const Duration(days: 1));
    expect(await s.runAutoBackupIfDue(), hasLength(1));
    await LocalBackupSettings.saveInterval(
      LocalBackupTarget.standalone,
      AutoBackupInterval.off,
    );
    clock = clock.add(const Duration(days: 30));
    expect(await s.runAutoBackupIfDue(), isEmpty);
    expect(
      (await s.list(LocalBackupTarget.standalone)).every((e) => e.auto),
      isTrue,
    );
  });

  testWidgets('十字图象限 8 颗牙一行显示完整，不省略', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final chart = DentalChartData(
      teeth: {for (final q in DentalQuadrant.values) q: '87654321'},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(child: DentalCrossView(chart: chart, compact: true)),
              const SizedBox(width: 12),
              Expanded(child: DentalCrossView(chart: chart, compact: true)),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final texts = tester.widgetList<Text>(find.text('87654321'));
    expect(texts, hasLength(8));
    for (final t in texts) {
      expect(t.overflow, isNot(TextOverflow.ellipsis));
    }
    expect(find.byType(FittedBox), findsNWidgets(8));
  });
}
