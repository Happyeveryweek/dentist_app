import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/services/data_sync/sync_maintenance_widgets.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/mysql_replica_initializer.dart';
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
  String? reviewPath;
  @override
  String get path => reviewPath ?? 'data/mysql_cache/test/cache_v1.sqlite';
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
        if (invocation.positionalArguments.first.toString().contains(
          'COUNT(image_data)',
        )) {
          return Future<List<Map<String, Object?>>>.value([
            {'total': 45, 'cached': 45, 'bytes': 8703180},
          ]);
        }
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
  @override
  bool get readyForRead => true;
  @override
  bool get emergencyOfflineEnabled => false;
  @override
  int get emergencyPendingCount => 0;
  @override
  bool get replicaRefreshPending => false;
  @override
  void revokeWriteAuthentication() {}

  int inspections = 0;
  Completer<void>? inspectionCompletion;
  @override
  Future<void> inspectMissingRows() async {
    inspections++;
    await inspectionCompletion?.future;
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
  int initializations = 0;
  @override
  Future<ReplicaInitializationResult> initializeReplica({
    required bool confirmed,
  }) async {
    expect(confirmed, isTrue);
    initializations++;
    SyncRuntime.instance.configurationRequiresRestart = true;
    SyncRuntime.instance.session = null;
    return const ReplicaInitializationResult(
      'mysql_clinic_replica.sqlite',
      cleanupPending: false,
    );
  }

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
  final boundaryKey = GlobalKey();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await (FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'))).load();
    await (FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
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
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme.copyWith(
          primaryTextTheme: AppTheme.lightTheme.primaryTextTheme.apply(
            fontFamily: 'NotoSansSC',
          ),
          textTheme: AppTheme.lightTheme.textTheme.apply(
            fontFamily: 'NotoSansSC',
          ),
        ),
        builder:
            (context, child) => RepaintBoundary(
              key: boundaryKey,
              child: child ?? const SizedBox.shrink(),
            ),
        home: SyncMaintenancePage(session: session),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final target = text == '刷新状态' ? find.byTooltip(text) : find.text(text);
    if (target.evaluate().isEmpty) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 10000));
      await tester.pump();
    }
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        300,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<bool> enabled(WidgetTester tester, String text) async {
    if (text == '刷新状态') {
      return tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (widget) => widget is IconButton && widget.tooltip == text,
                ),
              )
              .onPressed !=
          null;
    }
    final listAction = find.ancestor(
      of: find.text(text),
      matching: find.byType(SyncMaintenanceListAction),
    );
    if (listAction.evaluate().isNotEmpty) {
      await tester.ensureVisible(listAction);
      return tester.widget<SyncMaintenanceListAction>(listAction).onPressed !=
          null;
    }
    final scroll = find.byType(Scrollable).first;
    if (find.text(text).evaluate().isEmpty) {
      await tester.drag(scroll, const Offset(0, 10000));
      await tester.pump();
      if (find.text(text).evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          find.text(text),
          300,
          scrollable: scroll,
        );
      }
    }
    await tester.ensureVisible(find.text(text).first);
    await tester.pump();
    return tester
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
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    const folder = String.fromEnvironment('maintenanceReviewDir');
    if (folder.isEmpty) return;
    await tester.runAsync(() async {
      final object = boundaryKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary) throw StateError('预览画布不可用');
      final picture = await object.toImage(pixelRatio: 2);
      final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('无法读取预览图片');
      final directory = await Directory(folder).create(recursive: true);
      await File(
        '${directory.path}/$name.png',
      ).writeAsBytes(bytes.buffer.asUint8List());
      picture.dispose();
    });
  }

  testWidgets('手机状态概览、独立设置和整行维护入口按设计稿排列', (tester) async {
    final session = _Session();
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('android-sync-review-'),
    );
    if (root == null) throw StateError('隔离预览目录不可用');
    final file = File('${root.path}/mysql_clinic_replica.sqlite');
    await tester.runAsync(() async {
      final handle = await file.open(mode: FileMode.write);
      await handle.truncate(12478054);
      await handle.close();
    });
    addTearDown(() async => root.delete(recursive: true));
    session.cache.reviewPath = file.path;
    await pumpPage(tester, session);
    expect(find.text('mysql_clinic_replica.sqlite'), findsOneWidget);
    expect(find.text('45 / 45 张已下载'), findsOneWidget);
    expect(find.text('11.9 MB'), findsOneWidget);
    expect(find.text('在线自动同步'), findsOneWidget);
    final rows = find.byType(SyncMaintenanceListAction).evaluate().toList();
    expect(rows, hasLength(3));
    final rects =
        rows
            .map((element) => tester.getRect(find.byWidget(element.widget)))
            .toList();
    expect(rects[0].bottom, lessThan(rects[1].top));
    expect(rects[1].bottom, lessThan(rects[2].top));
    for (final rect in rects) {
      expect(rect.height, greaterThanOrEqualTo(64));
    }
    await screenshot(tester, 'mobile-overview');
    await tester.ensureVisible(find.text('初始化本机副本'));
    await tester.pumpAndSettle();
    await screenshot(tester, 'mobile-maintenance');
    expect(tester.takeException(), isNull);
  });

  testWidgets('确认面板位于底部，大字体和窄屏中操作按钮不换行', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (width, scale) in [(320.0, 1.0), (400.0, 1.5), (400.0, 2.0)]) {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await pumpPage(tester, _Session(), width: width);
      await tap(tester, '初始化本机副本');
      final sheet = find.byKey(const ValueKey('sync_maintenance_sheet'));
      expect(sheet, findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(tester.getBottomRight(sheet).dy, lessThanOrEqualTo(850));
      for (final label in ['取消', '确认初始化']) {
        final field = find.descendant(of: sheet, matching: find.text(label));
        final text = tester.widget<Text>(field);
        expect(text.maxLines, 1);
        expect(text.softWrap, isFalse);
        expect(
          tester.renderObject<RenderParagraph>(field).didExceedMaxLines,
          isFalse,
        );
      }
      expect(tester.takeException(), isNull, reason: '$width / $scale');
      if (scale == 1) await screenshot(tester, 'mobile-initialize-sheet');
      await tap(tester, '取消');
    }
  });

  testWidgets('主库检查未完成时先显示本地统计并保持维护保护，刷新不清空已有数值', (tester) async {
    final pending = Completer<void>();
    final session = _Session()..inspectionCompletion = pending;
    await pumpPage(tester, session);
    expect(session.inspections, 1);
    expect(find.text('正在核对同步状态'), findsNothing);
    expect(find.text('正在更新'), findsOneWidget);
    expect(find.text('18:30'), findsOneWidget);
    expect(find.text('0 条'), findsOneWidget);
    expect(await enabled(tester, '立即同步'), isFalse);
    expect(await enabled(tester, '初始化本机副本'), isFalse);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('正在更新'), findsNothing);
    expect(await enabled(tester, '立即同步'), isTrue);
    final refreshPending = Completer<void>();
    session.inspectionCompletion = refreshPending;
    await tap(tester, '刷新状态');
    expect(find.text('18:30'), findsOneWidget);
    expect(find.text('正在更新'), findsOneWidget);
    expect(session.inspections, 2);
    expect(await enabled(tester, '立即同步'), isFalse);
    refreshPending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('初始化独立于普通下载保护，取消不执行，明确确认后提示完整重启', (tester) async {
    final session =
        _Session()
          ..repairPending = true
          ..blockedMessage = '存在本地冲突';
    session.cache.tasks = [
      {'operation_id': 'local', 'actor_user_id': 1, 'status': 'pending'},
    ];
    session.cache.conflicts = [
      {'operation_id': 'local', 'error_code': 'conflict'},
    ];
    await pumpPage(tester, session);
    expect(await enabled(tester, '重新下载副本'), isFalse);
    expect(await enabled(tester, '初始化本机副本'), isTrue);
    await tap(tester, '初始化本机副本');
    expect(find.textContaining('本机未上传修改、冲突记录及编辑／恢复草稿将永久丢弃'), findsOneWidget);
    expect(find.textContaining('MySQL 主库不会被修改'), findsOneWidget);
    await tap(tester, '取消');
    expect(session.initializations, 0);
    await tap(tester, '初始化本机副本');
    await tap(tester, '确认初始化');
    expect(session.initializations, 1);
    expect(session.downloads, 0);
    expect(SyncRuntime.instance.configurationRequiresRestart, isTrue);
    expect(find.textContaining('本机副本已初始化，请完整重启应用后使用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('初始化确认期间切换会话不得重建任一副本', (tester) async {
    final session = _Session();
    final other = _Session();
    await pumpPage(tester, session);
    await tap(tester, '初始化本机副本');
    SyncRuntime.instance.bindSession(other);
    await tester.pump();
    await tap(tester, '确认初始化');
    expect(session.initializations, 0);
    expect(other.initializations, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('本地状态读取失败仍能进入初始化确认，取消保留原副本', (tester) async {
    final session = _Session();
    session.cache.failRead = true;
    await pumpPage(tester, session);
    expect(await enabled(tester, '重新下载副本'), isFalse);
    expect(await enabled(tester, '初始化本机副本'), isTrue);
    await tap(tester, '初始化本机副本');
    await tap(tester, '取消');
    expect(session.initializations, 0);
    expect(tester.takeException(), isNull);
  });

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
    expect(await enabled(tester, '立即同步'), isFalse);
    expect(await enabled(tester, '重新下载副本'), isFalse);
    session.cache.failRead = false;
    await tap(tester, '刷新状态');
    expect(find.text('MySQL 在线'), findsOneWidget);
    expect(await enabled(tester, '重新下载副本'), isTrue);
    session.offline = true;
    session.changed();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 10000));
    await tester.pumpAndSettle();
    expect(find.text('离线使用中'), findsOneWidget);
    expect(await enabled(tester, '立即同步'), isFalse);
    expect(await enabled(tester, '刷新状态'), isTrue);
    final syncsBefore = session.syncs;
    final readsBefore = session.cache.reads;
    await tap(tester, '立即同步');
    expect(session.syncs, syncsBefore);
    await tap(tester, '刷新状态');
    expect(session.cache.reads, greaterThan(readsBefore));
    expect(session.syncs, syncsBefore);
    expect(await enabled(tester, '重新下载副本'), isFalse);
    session.offline = false;
    session.tasks = [
      {'operation_id': 'pending', 'status': 'pending'},
    ];
    session.changed();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('1 条'),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1 条'), findsOneWidget);
    expect(await enabled(tester, '立即同步'), isTrue);
    expect(await enabled(tester, '重新下载副本'), isFalse);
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
    expect(await enabled(tester, '立即同步'), isFalse);
    session.syncCompletion!.complete(SyncRunResult(ok: true, message: '同步完成'));
    await tester.pumpAndSettle();
    SyncRuntime.instance.configurationRequiresRestart = true;
    session.changed();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 10000));
    await tester.pumpAndSettle();
    expect(find.text('等待重启'), findsOneWidget);
    expect(await enabled(tester, '立即同步'), isFalse);
    expect(await enabled(tester, '重新下载副本'), isFalse);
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
    expect(await enabled(tester, '保留输入，修改后重新提交'), isFalse);
    expect(await enabled(tester, '继续未完成恢复'), isTrue);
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
    expect(await enabled(tester, '立即同步'), isFalse);
    expect(await enabled(tester, '重新下载副本'), isFalse);
    expect(find.text('正常'), findsNothing);
    session.authenticatedForMaintenance = true;
    session.repairPending = true;
    session.changed();
    await tester.pumpAndSettle();
    expect(await enabled(tester, '立即同步'), isFalse);
    expect(await enabled(tester, '重新下载副本'), isFalse);
    expect(await enabled(tester, '保留输入，修改后重新提交'), isFalse);
    expect(await enabled(tester, '继续未完成恢复'), isTrue);
  });
}
