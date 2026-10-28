import 'dart:async';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_maintenance_page.dart';
import 'package:dentist_app/services/data_sync/sync_status_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class _Cache extends Fake implements Database {
  bool failRead = false;
  List<Map<String, Object?>> missingRows = [];
  int reads = 0;
  List<Map<String, Object?>> tasks = [];
  List<Map<String, Object?>> conflicts = [];
  List<Map<String, Object?>> rejected = [];
  List<Map<String, Object?>> repairs = [];
  @override
  String get path => 'data/mysql_cache/test/cache_v1.sqlite';
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #query || invocation.memberName == #rawQuery) {
      reads++;
      if (failRead) {
        return Future<List<Map<String, Object?>>>.error(
          StateError('read failed'),
        );
      }
      if (invocation.memberName == #rawQuery) {
        return Future<List<Map<String, Object?>>>.value(conflicts);
      }
      final table = invocation.positionalArguments.first;
      if (table == 'app_local_row_state') {
        return Future<List<Map<String, Object?>>>.value(missingRows);
      }
      if (table == 'users') {
        return Future<List<Map<String, Object?>>>.value([
          {'role': 'admin'},
        ]);
      }
      final rows =
          table == 'app_local_outbox'
              ? (invocation.namedArguments[#where].toString().contains(
                        "local_applied = 0",
                      ) ||
                      invocation.namedArguments[#where].toString().contains(
                        "local_applied=0",
                      )
                  ? rejected
                  : tasks)
              : table == 'app_local_repairs'
              ? repairs
                  .where(
                    (r) =>
                        invocation.namedArguments[#where] !=
                            "phase != 'completed'" ||
                        r['phase'] != 'completed',
                  )
                  .toList()
              : table == 'app_local_sync_state'
              ? <Map<String, Object?>>[
                {'last_success_at': '2026-10-20 18:30:00'},
              ]
              : <Map<String, Object?>>[];
      return Future<List<Map<String, Object?>>>.value(rows);
    }
    return super.noSuchMethod(invocation);
  }
}

class _Session extends Fake implements PatientSyncSession {
  int inspections = 0;
  @override
  Future<void> inspectMissingRows() async {
    inspections++;
  }

  @override
  int get actorUserId => 1;
  @override
  final _Cache cache = _Cache();
  @override
  final databaseUuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  @override
  final deviceId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  @override
  bool offline = false;
  @override
  bool repairPending = false;
  @override
  String? blockedMessage;
  @override
  int openConflicts = 0;
  @override
  bool authenticatedForMaintenance = true;
  List<Map<String, Object?>> get tasks => cache.tasks;
  set tasks(List<Map<String, Object?>> value) {
    cache.tasks = value;
  }

  Completer<SyncRunResult>? syncCompletion;
  int downloads = 0;
  void changed() {
    for (final listener in listeners.toList()) {
      listener();
    }
  }

  final listeners = <VoidCallback>{};
  int syncs = 0;
  @override
  void addStateListener(VoidCallback listener) => listeners.add(listener);
  @override
  void removeStateListener(VoidCallback listener) => listeners.remove(listener);
  @override
  Future<SyncRunResult> synchronize() async {
    syncs++;
    if (syncCompletion != null) return syncCompletion!.future;
    return SyncRunResult(ok: true, message: '同步完成');
  }

  @override
  Future<void> downloadPrimarySnapshot() async {
    downloads++;
  }
}

void main() {
  Future<void> pumpPage(
    WidgetTester tester,
    _Session session, {
    double width = 400,
  }) async {
    final runtime = SyncRuntime.instance;
    final old = runtime.session;
    final restart = runtime.configurationRequiresRestart;
    runtime.configurationRequiresRestart = false;
    runtime.bindSession(session);
    addTearDown(() {
      runtime.session = old;
      runtime.configurationRequiresRestart = restart;
      tester.binding.setSurfaceSize(null);
    });
    await tester.binding.setSurfaceSize(Size(width, 850));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: SyncMaintenancePage(session: session),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(text),
        300,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool enabled(WidgetTester tester, String text) =>
      tester
          .widget<ButtonStyleButton>(
            find
                .ancestor(
                  of: find.text(text),
                  matching: find.byWidgetPredicate(
                    (w) => w is ButtonStyleButton,
                  ),
                )
                .first,
          )
          .onPressed !=
      null;

  testWidgets('缺失行仅在设置处理，保留下载入口、确认框和真正受阻的保护', (tester) async {
    final session = _Session()..blockedMessage = legacyMissingRowMessage;
    session.cache.missingRows = [
      for (var id = 1; id <= 500; id++)
        {
          'table_name': 'materials',
          'record_id': id,
          'revision': 3,
          'is_deleted': localMissingRowState,
        },
    ];
    await pumpPage(tester, session);
    expect(find.textContaining('同步版本表 app_sync_row_state'), findsOneWidget);
    expect(find.textContaining('业务表对应行：缺失'), findsWidgets);
    expect(find.textContaining('不是本机修改与主库修改冲突'), findsOneWidget);
    await tap(tester, '删除无业务行的版本索引');
    expect(find.text('确认删除无业务行的版本索引？'), findsOneWidget);
    final dialog = find.byType(Dialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('500 条无业务行的版本索引'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('业务表对应行：缺失')),
      findsNothing,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('删除')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tap(tester, '取消');
    expect(find.text('一切正常，没有需要处理的冲突'), findsNothing);
    await tap(tester, '重新下载副本');
    await tap(tester, '确认重新下载');
    expect(session.downloads, 1);
    await tester.pumpWidget(
      const MaterialApp(home: SyncStatusBanner(child: Text('业务内容'))),
    );
    await tester.pumpAndSettle();
    expect(find.text(legacyMissingRowMessage), findsNothing);
    expect(find.text('业务内容'), findsOneWidget);
    session.blockedMessage = '主库协议或结构版本不符';
    session.changed();
    await tester.pumpAndSettle();
    expect(find.text('主库协议或结构版本不符'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('下载需确认，取消不下载，确认期间换会话不能写入', (tester) async {
    final session = _Session();
    await pumpPage(tester, session);
    await tap(tester, '重新下载副本');
    expect(find.text('重新下载完整副本？'), findsOneWidget);
    expect(session.downloads, 0);
    await tap(tester, '取消');
    expect(session.downloads, 0);
    await tap(tester, '重新下载副本');
    await tap(tester, '确认重新下载');
    expect(session.downloads, 1);
    await tap(tester, '重新下载副本');
    session.tasks = [
      {'operation_id': 'pending', 'status': 'pending'},
    ];
    await tap(tester, '确认重新下载');
    expect(session.downloads, 1);
    session.tasks = [];
    session.changed();
    await tester.pumpAndSettle();
    await tap(tester, '重新下载副本');
    final next = _Session();
    SyncRuntime.instance.bindSession(next);
    await tester.pump();
    await tap(tester, '确认重新下载');
    expect(session.downloads, 1);
    expect(next.downloads, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('读取失败显示待确认并可重试，离线及待回传禁止覆盖', (tester) async {
    final session = _Session()..cache.failRead = true;
    await pumpPage(tester, session);
    expect(find.text('状态不可用'), findsOneWidget);
    expect(find.text('正常'), findsNothing);
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '重新下载副本'), isFalse);
    session.cache.failRead = false;
    await tap(tester, '刷新状态');
    expect(find.text('MySQL 在线'), findsOneWidget);
    expect(enabled(tester, '重新下载副本'), isTrue);
    session.offline = true;
    session.changed();
    await tester.pumpAndSettle();
    expect(find.text('离线使用中'), findsOneWidget);
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '刷新状态'), isTrue);
    final syncsBefore = session.syncs;
    final readsBefore = session.cache.reads;
    await tap(tester, '立即同步');
    expect(session.syncs, syncsBefore);
    await tap(tester, '刷新状态');
    expect(session.cache.reads, greaterThan(readsBefore));
    expect(session.syncs, syncsBefore);
    expect(enabled(tester, '重新下载副本'), isFalse);
    session.offline = false;
    session.tasks = [
      {'operation_id': 'pending', 'status': 'pending'},
    ];
    session.changed();
    await tester.pumpAndSettle();
    expect(find.text('1 条'), findsOneWidget);
    expect(enabled(tester, '立即同步'), isTrue);
    expect(enabled(tester, '重新下载副本'), isFalse);
  });

  testWidgets('立即同步防重复，刷新只读取，等待重启禁止写操作', (tester) async {
    final session = _Session()..syncCompletion = Completer<SyncRunResult>();
    await pumpPage(tester, session);
    expect(session.inspections, 1);
    await tap(tester, '刷新状态');
    expect(session.inspections, 2);
    expect(session.syncs, 0);
    await tap(tester, '立即同步');
    expect(session.syncs, 1);
    expect(enabled(tester, '立即同步'), isFalse);
    session.syncCompletion!.complete(SyncRunResult(ok: true, message: '同步完成'));
    await tester.pumpAndSettle();
    SyncRuntime.instance.configurationRequiresRestart = true;
    session.changed();
    await tester.pumpAndSettle();
    expect(find.text('等待重启'), findsOneWidget);
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '重新下载副本'), isFalse);
  });

  testWidgets('冲突显示原因和时间，整批放弃与重新编辑均需确认', (tester) async {
    final session = _Session();
    session.tasks = [
      {
        'operation_id': 'task',
        'command_type': 'patient.update',
        'status': 'blocked',
      },
    ];
    session.cache.conflicts = [
      {
        'command_type': 'patient.update',
        'error_code': 'version_conflict',
        'detected_at': '2026-10-20 18:30:00',
      },
    ];
    await pumpPage(tester, session);
    await tap(tester, '技术信息（排查用）');
    expect(find.text('需要处理'), findsWidgets);
    await tap(tester, '放弃本批本地修改');
    expect(find.text('确认放弃本批本地修改？'), findsOneWidget);
    await tap(tester, '取消');
    await tap(tester, '保留输入，修改后重新提交');
    expect(find.text('确认冻结整批并重新编辑？'), findsOneWidget);
    await tap(tester, '取消');
    session.repairPending = true;
    session.changed();
    await tester.pumpAndSettle();
    expect(enabled(tester, '保留输入，修改后重新提交'), isFalse);
    expect(enabled(tester, '继续未完成恢复'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('普通失败草稿可选择，320至800宽度无溢出', (tester) async {
    final session = _Session();
    session.cache.rejected = [
      {
        'operation_id': 'draft',
        'command_type': 'patient.create',
        'error_code': 'validation',
      },
    ];
    await pumpPage(tester, session);
    await tap(tester, '技术信息（排查用）');
    expect(find.text('正常'), findsNothing);
    await tap(tester, '选择需要保留的失败草稿');
    expect(find.text('选择加入整批恢复的失败草稿'), findsOneWidget);
    await tap(tester, '取消');
    for (final width in [320.0, 400.0, 800.0]) {
      await tester.binding.setSurfaceSize(Size(width, 850));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width=$width');
    }
  });

  testWidgets('未登录禁止操作，恢复中只允许继续已有恢复', (tester) async {
    final session = _Session()..authenticatedForMaintenance = false;
    await pumpPage(tester, session);
    await tap(tester, '技术信息（排查用）');
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '重新下载副本'), isFalse);
    expect(find.text('正常'), findsNothing);
    session.authenticatedForMaintenance = true;
    session.repairPending = true;
    session.changed();
    await tester.pumpAndSettle();
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '重新下载副本'), isFalse);
    expect(enabled(tester, '保留输入，修改后重新提交'), isFalse);
    expect(enabled(tester, '继续未完成恢复'), isTrue);
  });
}
