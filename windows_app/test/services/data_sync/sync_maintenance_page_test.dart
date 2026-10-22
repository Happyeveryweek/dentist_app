import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:dentist_app_windows/features/settings/widgets/data_settings_widgets.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/sync_maintenance_page.dart';
import 'package:dentist_app_windows/services/data_sync/sync_status_banner.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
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
            StateError('read failed'));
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
          {'role': 'admin'}
        ]);
      }
      final rows = table == 'app_local_outbox'
          ? (invocation.namedArguments[#where]
                      .toString()
                      .contains("local_applied = 0") ||
                  invocation.namedArguments[#where]
                      .toString()
                      .contains("local_applied=0")
              ? rejected
              : tasks)
          : table == 'app_local_repairs'
              ? repairs
                  .where((r) =>
                      invocation.namedArguments[#where] !=
                          "phase != 'completed'" ||
                      r['phase'] != 'completed')
                  .toList()
              : table == 'app_local_sync_state'
                  ? <Map<String, Object?>>[
                      {'last_success_at': '2026-10-20 18:30:00'}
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
  bool get authenticatedForMaintenance => true;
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  final boundaryKey = GlobalKey();
  Future<void> pumpPage(WidgetTester tester, _Session session,
      {WindowsThemeVariant variant = WindowsThemeVariant.purplePinkGray,
      double width = 1440}) async {
    final runtime = SyncRuntime.instance;
    final old = runtime.session;
    final oldRestart = runtime.configurationRequiresRestart;
    runtime.configurationRequiresRestart = false;
    runtime.bindSession(session);
    addTearDown(() {
      runtime.session = old;
      runtime.configurationRequiresRestart = oldRestart;
      tester.binding.setSurfaceSize(null);
    });
    await tester.binding.setSurfaceSize(Size(width, 1250));
    final theme = AppTheme.resolve(variant);
    await tester.pumpWidget(RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
            theme: theme.copyWith(
                textTheme: theme.textTheme.apply(fontFamily: 'NotoSansSC'),
                primaryTextTheme:
                    theme.primaryTextTheme.apply(fontFamily: 'NotoSansSC'),
                appBarTheme: theme.appBarTheme.copyWith(
                    titleTextStyle: theme.appBarTheme.titleTextStyle
                        ?.copyWith(fontFamily: 'NotoSansSC'))),
            debugShowCheckedModeBanner: false,
            home: SyncMaintenancePage(session: session))));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    if (find.text(label).evaluate().isEmpty) {
      await tester.scrollUntilVisible(find.text(label), 300,
          scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  bool enabled(WidgetTester tester, String label) =>
      tester
          .widget<ButtonStyleButton>(find
              .ancestor(
                  of: find.text(label),
                  matching:
                      find.byWidgetPredicate((w) => w is ButtonStyleButton))
              .first)
          .onPressed !=
      null;
  Future<void> screenshot(WidgetTester tester, String name) async {
    const folder = String.fromEnvironment('maintenanceReviewDir');
    if (folder.isEmpty) return;
    await tester.runAsync(() async {
      final boundary = boundaryKey.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final picture = await boundary.toImage();
      final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
      final directory = await Directory(folder).create(recursive: true);
      await File('${directory.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      picture.dispose();
    });
  }

  testWidgets('缺失行仅在设置处理，保留下载入口、确认框和真正受阻的保护', (tester) async {
    final session = _Session()..blockedMessage = legacyMissingRowMessage;
    session.cache.missingRows = [
      for (var id = 1; id <= 500; id++)
        {
          'table_name': 'materials',
          'record_id': id,
          'revision': 3,
          'is_deleted': localMissingRowState,
        }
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
            of: dialog, matching: find.textContaining('500 条无业务行的版本索引')),
        findsOneWidget);
    expect(
        find.descendant(of: dialog, matching: find.textContaining('业务表对应行：缺失')),
        findsNothing);
    expect(find.descendant(of: dialog, matching: find.text('删除')).hitTestable(),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, '取消');
    expect(find.text('一切正常，没有需要处理的冲突'), findsNothing);
    await tap(tester, '重新下载副本');
    await tap(tester, '确认重新下载');
    expect(session.downloads, 1);
    await tester.pumpWidget(
        const MaterialApp(home: SyncStatusBanner(child: Text('业务内容'))));
    await tester.pumpAndSettle();
    expect(find.text(legacyMissingRowMessage), findsNothing);
    expect(find.text('业务内容'), findsOneWidget);
    session.blockedMessage = '主库协议或结构版本不符';
    session.changed();
    await tester.pumpAndSettle();
    expect(find.text('主库协议或结构版本不符'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('在线正常为绿色，离线为警告色，冲突与读取失败为错误色', (tester) async {
    final session = _Session();
    await pumpPage(tester, session);
    void expectColor(String label, Color background, Color foreground) {
      final badge = find.ancestor(
          of: find.text(label), matching: find.byType(DataSettingsBadge));
      final container = tester.widget<Container>(
          find.descendant(of: badge, matching: find.byType(Container)).first);
      expect((container.decoration as BoxDecoration).color, background);
      expect(tester.widget<Text>(find.text(label)).style?.color, foreground);
    }

    final tokens = tester.element(find.text('MySQL 在线')).tokens;
    expectColor('MySQL 在线', tokens.successContainer, tokens.success);
    session.offline = true;
    session.changed();
    await tester.pumpAndSettle();
    expectColor('离线使用中', tokens.warningContainer, tokens.warning);
    session.offline = false;
    session.blockedMessage = '其他原因暂停';
    session.changed();
    await tester.pumpAndSettle();
    expectColor('同步受阻', tokens.errorContainer, tokens.error);
    session.cache.failRead = true;
    await tap(tester, '刷新状态');
    expectColor('状态不可用', tokens.errorContainer, tokens.error);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧页面不能对新绑定的数据源执行同步', (tester) async {
    final runtime = SyncRuntime.instance;
    final old = runtime.session;
    final oldRestart = runtime.configurationRequiresRestart;
    final pageSession = _Session();
    final other = _Session();
    runtime.configurationRequiresRestart = false;
    runtime.bindSession(other);
    addTearDown(() {
      runtime.session = old;
      runtime.configurationRequiresRestart = oldRestart;
    });
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: SyncMaintenancePage(session: pageSession)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('立即同步'));
    await tester.pumpAndSettle();
    expect(other.syncs, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('刷新只读取状态，立即同步防重复提交，完整路径按需查看', (tester) async {
    final session = _Session();
    await pumpPage(tester, session);
    expect(find.text('高级工具'), findsNothing);
    expect(find.text('旧文本模板 JSON 导入'), findsNothing);
    expect(find.text(session.cache.path).hitTestable(), findsNothing);
    await screenshot(tester, 'online');
    final reads = session.cache.reads;
    expect(session.inspections, 1);
    await tap(tester, '刷新状态');
    expect(session.inspections, 2);
    expect(session.cache.reads, greaterThan(reads));
    expect(session.syncs, 0);
    await tap(tester, '查看文件位置');
    expect(find.text(session.cache.path).hitTestable(), findsOneWidget);
    session.syncCompletion = Completer<SyncRunResult>();
    await tester.ensureVisible(find.text('立即同步'));
    await tester.tap(find.text('立即同步'));
    await tester.pump();
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '刷新状态'), isFalse);
    expect(session.syncs, 1);
    session.syncCompletion!.complete(SyncRunResult(ok: true, message: '同步完成'));
    await tester.pumpAndSettle();
    expect(enabled(tester, '立即同步'), isTrue);
    expect(find.text('同步完成'), findsOneWidget);
    await tap(tester, '技术信息（排查用）');
    await tap(tester, '查看同步诊断信息');
    await tap(tester, '读取完整诊断报告');
    // 诊断报告为中文摘要，不再显示 JSON。
    expect(find.textContaining('待回传 0 条'), findsOneWidget);
    expect(find.textContaining('rejected_history'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('读取失败、等待重启和恢复中禁止不安全操作，刷新失败后可重试', (tester) async {
    final session = _Session()..cache.failRead = true;
    await pumpPage(tester, session);
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '重新下载副本'), isFalse);
    expect(find.text('状态不可用'), findsOneWidget);
    session.cache.failRead = false;
    await tap(tester, '刷新状态');
    expect(enabled(tester, '立即同步'), isTrue);
    SyncRuntime.instance.configurationRequiresRestart = true;
    SyncRuntime.instance.notifyStatusChanged();
    await tester.pumpAndSettle();
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '重新下载副本'), isFalse);
    SyncRuntime.instance.configurationRequiresRestart = false;
    session.repairPending = true;
    session.cache.repairs = [
      {'repair_id': 'cccccccccccccccccccccccccccccccc', 'phase': 'fencing'}
    ];
    session.changed();
    await tester.pumpAndSettle();
    await tap(tester, '技术信息（排查用）');
    expect(enabled(tester, '立即同步'), isFalse);
    expect(enabled(tester, '放弃本批本地修改，重新获取主库数据'), isFalse);
    expect(enabled(tester, '继续上次未完成的处理'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('副本下载需要确认，待回传和离线时不能覆盖', (tester) async {
    final session = _Session();
    await pumpPage(tester, session);
    await tap(tester, '重新下载副本');
    await tap(tester, '取消');
    expect(session.downloads, 0);
    await tap(tester, '重新下载副本');
    await tap(tester, '确认重新下载');
    expect(session.downloads, 1);
    session.tasks = [
      {'operation_id': 'cccccccccccccccccccccccccccccccc', 'status': 'pending'}
    ];
    session.changed();
    await tester.pumpAndSettle();
    expect(enabled(tester, '重新下载副本'), isFalse);
    session.tasks = [];
    session.offline = true;
    session.changed();
    await tester.pumpAndSettle();
    expect(enabled(tester, '重新下载副本'), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('冲突整批处理先确认范围，取消不执行；普通失败草稿有独立选择入口', (tester) async {
    final session = _Session();
    session.tasks = [
      {
        'operation_id': 'cccccccccccccccccccccccccccccccc',
        'command_type': 'patient.save',
        'status': 'blocked'
      }
    ];
    session.cache.conflicts = [
      {
        'operation_id': 'cccccccccccccccccccccccccccccccc',
        'command_type': 'patient.save',
        'error_code': 'version_conflict',
        'detected_at': '2026-10-20 18:30:00'
      }
    ];
    await pumpPage(tester, session);
    await screenshot(tester, 'conflict');
    await tap(tester, '技术信息（排查用）');
    await tap(tester, '放弃本批本地修改，重新获取主库数据');
    expect(find.textContaining('共 1 条'), findsOneWidget);
    await tap(tester, '取消');
    expect(session.tasks, hasLength(1));
    session.tasks = [];
    session.cache.conflicts = [];
    session.cache.rejected = [
      {
        'operation_id': 'dddddddddddddddddddddddddddddddd',
        'command_type': 'patient.save',
        'error_code': 'validation'
      }
    ];
    session.changed();
    await tester.pumpAndSettle();
    expect(enabled(tester, '选择需要保留的失败草稿'), isTrue);
    await tap(tester, '选择需要保留的失败草稿');
    await tester.tap(find.byType(CheckboxListTile));
    await tap(tester, '确认选择');
    expect(enabled(tester, '保留输入，修改后重新提交'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('下载确认期间切换会话，确认后仍不得操作旧会话或新会话', (tester) async {
    final session = _Session();
    await pumpPage(tester, session);
    await tap(tester, '重新下载副本');
    final other = _Session();
    SyncRuntime.instance.bindSession(other);
    await tester.pump();
    await tap(tester, '确认重新下载');
    expect(session.downloads, 0);
    expect(other.downloads, 0);
    expect(enabled(tester, '立即同步'), isFalse);
    expect(find.textContaining('当前连接已改变'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('五套主题在宽窄窗口不溢出，共用备份卡片网格', (tester) async {
    for (final variant in WindowsThemeVariant.values) {
      for (final width in [400.0, 800.0, 1440.0]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpPage(tester, _Session(), variant: variant, width: width);
        expect(tester.takeException(), isNull, reason: '$variant / $width');
        final rect = tester.getRect(find.byType(DataSettingsCard).first);
        expect(
            rect.width,
            lessThanOrEqualTo(DataSettingsMetrics.maxWidth -
                DataSettingsMetrics.padding * 2));
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
