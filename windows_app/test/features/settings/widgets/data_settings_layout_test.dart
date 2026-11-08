import 'dart:io';
import 'dart:async';

import 'package:dentist_app_windows/features/settings/widgets/auto_backup_settings.dart';
import 'package:dentist_app_windows/features/settings/widgets/about_section.dart';
import 'package:dentist_app_windows/features/settings/widgets/backup_restore_card.dart';
import 'package:dentist_app_windows/features/settings/widgets/backup_settings_panel.dart';
import 'package:dentist_app_windows/features/settings/widgets/data_settings_widgets.dart';
import 'package:dentist_app_windows/features/settings/widgets/backup_info_display.dart';
import 'package:dentist_app_windows/providers/settings_provider.dart';
import 'package:dentist_app_windows/providers/database_provider.dart';
import 'package:dentist_app_windows/screens/settings_screen.dart';
import 'package:dentist_app_windows/services/data_sync/database_targets.dart';
import 'package:dentist_app_windows/services/data_sync/sync_configuration.dart';
import 'package:dentist_app_windows/services/data_sync/sync_configuration_page.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/theme/app_theme.dart';
import 'package:dentist_app_windows/utils/app_paths.dart';
import 'package:dentist_app_windows/widgets/compact_dropdown_form_field.dart';
import 'package:flutter/material.dart';
import 'package:dentist_app_windows/features/settings/widgets/backup_summary_card.dart';
import 'package:dentist_app_windows/features/settings/widgets/about_summary_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

const _uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

class _MemoryStore extends SyncConfigurationStore {
  _MemoryStore() : super('unused');
  final values = <String, Object?>{
    'profile_version': 2,
    'selected_source': 'mysql_primary',
    'mysql_reconnect_interval_seconds': 30,
    'mysql': <String, Object?>{
      'host': 'database.test',
      'port': 3306,
      'database': 'clinic_test',
      'user': 'test_user',
      'password_ref': 'test',
    },
    'standalone_sqlite_path': '',
  };
  @override
  Future<Map<String, Object?>?> read() async => values;
}

class _Configuration extends SyncConfigurationService {
  _Configuration()
      : super(
            store: _MemoryStore(),
            readCredential: (_) async => 'demo-password',
            writeCredential: (reference, password) async {});
  int? savedInterval;
  int mysqlSaves = 0;
  int connectionTests = 0;
  SyncMysqlTarget? savedTarget;
  bool rejectSave = false;

  @override
  Future<void> setReconnectInterval(int seconds) async =>
      savedInterval = seconds;

  @override
  Future<String> testMysqlConnection(SyncMysqlTarget target) async {
    connectionTests++;
    return '连接检查通过，尚未保存或切换数据源。';
  }

  @override
  Future<void> selectMysql(
      {required SyncMysqlTarget target,
      required String dataDirectory,
      required String standalonePath,
      int? reconnectSeconds}) async {
    if (rejectSave) throw SyncProtocolException('not_ready', '仍有待处理操作，禁止换库');
    mysqlSaves++;
    savedTarget = target;
  }
}

class _Settings extends SettingsProvider {
  _Settings() {
    backupTargetV2 = BackupTarget.mysqlPrimary;
  }
  String first = 'D:/backup';
  String second = 'E:/backup';
  bool automatic = false;
  int interval = 5;
  @override
  String get dataSourceType => 'mysql';
  @override
  String get sqliteDbPath => '';
  @override
  String get backupPath => first;
  @override
  String get backupPath2 => second;
  @override
  bool get autoBackup => automatic;
  @override
  int get backupInterval => interval;
  @override
  Future<void> confirmBackupTarget(BackupTarget target) async {
    backupTargetV2 = target;
    notifyListeners();
  }

  @override
  Future<void> setBackupPath(String value) async {
    first = value;
    notifyListeners();
  }

  @override
  Future<void> setBackupPath2(String value) async {
    second = value;
    notifyListeners();
  }

  @override
  Future<void> setAutoBackup(bool value) async {
    automatic = value;
    notifyListeners();
  }

  @override
  Future<void> setBackupInterval(int days) async {
    interval = days;
    notifyListeners();
  }
}

void main() {
  late Directory temporary;
  late TextEditingController first;
  late TextEditingController second;
  late _Settings settings;

  setUp(() async {
    temporary =
        await Directory.systemTemp.createTemp('dental_settings_layout_');
    await File(path.join(temporary.path, '.dental_sync_test'))
        .writeAsString('dental_clinic_test');
    await AppPaths.initializeIsolatedSyncTest(temporary.path);
    await SyncConfigurationStore(AppPaths.configDirectory).write({
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': _uuid,
      'data_directory': AppPaths.dataDirectory,
      'mysql': {
        'host': 'database.test',
        'port': 3306,
        'database': 'clinic_test',
        'user': 'test_user'
      },
    });
    final replica = File(path.join(
        AppPaths.dataDirectory, 'mysql_cache', _uuid, 'cache_v1.sqlite'));
    await replica.parent.create(recursive: true);
    await replica
        .writeAsString('UI existence fixture; not opened as a database');
    first = TextEditingController(text: 'D:/backup');
    second = TextEditingController(text: 'E:/backup');
    settings = _Settings();
  });

  tearDown(() async {
    first.dispose();
    second.dispose();
    settings.dispose();
    try {
      await temporary.delete(recursive: true);
    } on PathAccessException {
      // Windows 偶发文件锁，不影响断言。
    }
  });

  Widget source(_Configuration service,
          {WindowsThemeVariant variant = WindowsThemeVariant.purplePinkGray}) =>
      MaterialApp(
          theme: AppTheme.resolve(variant),
          home: SyncConfigurationPage(
            service: service,
            dataDirectory: temporary.path,
            standalonePath: '',
          ));

  Widget backup(
          {WindowsThemeVariant variant = WindowsThemeVariant.purplePinkGray,
          VoidCallback? onBackup,
          Future<String?> Function(bool)? onBrowse,
          bool busy = false}) =>
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settings,
        child: MaterialApp(
            theme: AppTheme.resolve(variant),
            home: Scaffold(
              body: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: BackupSettingsPanel(
                    backupPathController: first,
                    backupPath2Controller: second,
                    onSelectDirectory: onBrowse ?? (_) async => null,
                    onBackup: onBackup ?? () {},
                    onOpenLogs: () {},
                    isBackingUp: busy,
                  )),
            )),
      );

  Finder field(int index) => find.descendant(
      of: find.byKey(ValueKey('source-field-$index')),
      matching: find.byType(TextField));

  Future<void> settle(WidgetTester tester) async {
    // Let real fixture I/O complete, then advance animations on the test clock.
    for (var frame = 0; frame < 100; frame++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump(const Duration(milliseconds: 50));
      if (!tester.binding.hasScheduledFrame) return;
    }
    throw TestFailure('The settings page did not finish loading or animating.');
  }

  Future<void> pump(WidgetTester tester, Widget app) async {
    await tester.pumpWidget(app);
    await settle(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  void window(WidgetTester tester, double width) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('编辑不改变当前连接，单独保存重连不保存表单，取消可还原', (tester) async {
    window(tester, 1280);
    final service = _Configuration();
    await pump(tester, source(service));
    expect(find.text('应用登录用户名'), findsNothing);
    final effective = tester
        .widget<Text>(find.byKey(const ValueKey('effective-source')))
        .data;
    expect(tester.widget<TextField>(field(0)).enabled, isFalse);
    await tapVisible(tester, find.byKey(const ValueKey('edit-connection')));
    await tester.enterText(field(0), 'unsaved.test');
    await tester.pump();
    expect(find.text('有未保存修改'), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('effective-source')))
            .data,
        effective);
    await tapVisible(tester, find.byKey(const ValueKey('edit-reconnect')));
    await tapVisible(tester, find.text('15 秒'));
    await tapVisible(tester, find.text('单独保存'));
    expect(service.savedInterval, 15);
    expect(service.mysqlSaves, 0);
    expect(tester.widget<TextField>(field(0)).controller?.text, 'unsaved.test');
    await tapVisible(tester, find.text('取消修改'));
    expect(
        tester.widget<TextField>(field(0)).controller?.text, 'database.test');
    expect(find.text('有未保存修改'), findsNothing);
    expect(tester.widget<TextField>(field(0)).enabled, isFalse);
  });

  testWidgets('五套主题的重连选项在编辑和只读状态都明确高亮当前值', (tester) async {
    window(tester, 1280);
    Color? background(WidgetTester tester, String label) => tester
        .widget<Material>(find
            .ancestor(of: find.text(label), matching: find.byType(Material))
            .first)
        .color;
    for (final variant in WindowsThemeVariant.values) {
      final service = _Configuration();
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(tester, source(service, variant: variant));
      await tester.ensureVisible(find.text('30 秒'));
      await settle(tester);
      final selectedColor = background(tester, '30 秒');
      expect(selectedColor, isNot(background(tester, '15 秒')),
          reason: '$variant：只读状态应区分选中项');
      await tester.tap(find.text('15 秒'));
      await settle(tester);
      expect(
          tester
              .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
              .selected,
          {30});
      await tapVisible(tester, find.byKey(const ValueKey('edit-reconnect')));
      expect(background(tester, '30 秒'), selectedColor);
      await tapVisible(tester, find.text('15 秒'));
      expect(background(tester, '15 秒'), selectedColor);
      expect(background(tester, '30 秒'), isNot(selectedColor));
      await tapVisible(tester, find.text('单独保存'));
      expect(service.savedInterval, 15);
      expect(background(tester, '15 秒'), selectedColor);
      expect(background(tester, '30 秒'), isNot(selectedColor));
      expect(
          tester
              .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
              .onSelectionChanged,
          isNull);
    }
  });

  testWidgets('连接测试不保存配置，密码可切换显隐', (tester) async {
    window(tester, 1280);
    final service = _Configuration();
    await pump(tester, source(service));
    expect(tester.widget<TextField>(field(4)).obscureText, isTrue);
    await tapVisible(tester, find.byKey(const ValueKey('edit-connection')));
    await tapVisible(tester, find.byTooltip('显示密码'));
    expect(tester.widget<TextField>(field(4)).obscureText, isFalse);
    await tapVisible(tester, find.byTooltip('隐藏密码'));
    await tapVisible(tester, find.text('测试连接'));
    expect(service.connectionTests, 1);
    expect(service.mysqlSaves, 0);
    expect(find.text('连接成功：连接检查通过，尚未保存或切换数据源。'), findsOneWidget);
  });

  testWidgets('独立模式不显示 MySQL 和重连字段，完整路径默认折叠', (tester) async {
    window(tester, 1280);
    await pump(tester, source(_Configuration()));
    final location = path.join(
        AppPaths.dataDirectory, 'mysql_cache', _uuid, 'cache_v1.sqlite');
    expect(find.text(location).hitTestable(), findsNothing);
    await tapVisible(tester, find.text('查看文件位置'));
    expect(find.text(location).hitTestable(), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('edit-connection')));
    await tapVisible(
        tester, find.widgetWithText(DataSettingsChoice, '独立 SQLite'));
    expect(find.text('独立 SQLite 文件路径'), findsOneWidget);
    expect(find.text('MySQL 连接密码'), findsNothing);
    expect(find.text('断线重连'), findsNothing);
  });

  testWidgets('保存守卫失败保留输入，重试成功后禁用编辑并提示重启', (tester) async {
    window(tester, 1280);
    final service = _Configuration()..rejectSave = true;
    await pump(tester, source(service));
    await tapVisible(tester, find.byKey(const ValueKey('edit-connection')));
    await tester.enterText(field(0), 'edited.test');
    await tapVisible(tester, find.text('保存配置'));
    expect(find.text('仍有待处理操作，禁止换库'), findsOneWidget);
    expect(find.byKey(const ValueKey('connection-save-error')), findsOneWidget);
    expect(find.text('保存失败：仍有待处理操作，禁止换库'), findsOneWidget);
    expect(tester.widget<TextField>(field(0)).controller?.text, 'edited.test');
    expect(tester.widget<TextField>(field(0)).enabled, isTrue);
    service.rejectSave = false;
    await tapVisible(tester, find.text('保存配置'));
    expect(service.savedTarget?.host, 'edited.test');
    expect(tester.widget<TextField>(field(0)).enabled, isFalse);
    expect(find.text('待重启生效'), findsWidgets);
    expect(find.byKey(const ValueKey('connection-save-error')), findsNothing);
    expect(find.text('有未保存修改'), findsNothing);
    expect(find.textContaining('edited.test:3306/clinic_test'), findsOneWidget);
  });

  testWidgets('备份对象独立切换，最近成功时间按对象区分，完整路径按需查看', (tester) async {
    window(tester, 1280);
    settings.backupLastSuccessV2['mysql_primary:$_uuid'] =
        DateTime(2026, 10, 18, 12, 30);
    await pump(tester, backup());
    expect(find.text('2026-10-18 12:30'), findsOneWidget);
    await tapVisible(
        tester, find.byKey(const ValueKey('backup-target-mysql_replica')));
    expect(settings.backupTargetV2, BackupTarget.mysqlReplica);
    expect(settings.dataSourceType, 'mysql');
    expect(find.text('暂无记录'), findsOneWidget);
    final location = path.join(
        AppPaths.dataDirectory, 'mysql_cache', _uuid, 'cache_v1.sqlite');
    expect(find.text(location).hitTestable(), findsNothing);
    await tapVisible(tester, find.text('查看详情'));
    expect(find.text(location), findsOneWidget);
    await tapVisible(tester, find.text('知道了'));
    expect(find.text('仅限同一数据库、同一设备'), findsOneWidget);
    expect(
        tester
            .widget<BackupRestoreCard>(find.byType(BackupRestoreCard))
            .onRestore,
        isNull);
  });

  testWidgets('目录 2 修改与清空不影响目录 1', (tester) async {
    window(tester, 1280);
    await pump(tester, backup());
    await tapVisible(
        tester, find.byKey(const ValueKey('edit-backup-directory-2')));
    await tester.enterText(find.byType(TextFormField), 'F:/new-backup');
    await tapVisible(tester, find.text('保存目录'));
    expect(settings.backupPath, 'D:/backup');
    expect(settings.backupPath2, 'F:/new-backup');
    expect(second.text, 'F:/new-backup');
    await tapVisible(
        tester, find.byKey(const ValueKey('edit-backup-directory-2')));
    await tester.enterText(find.byType(TextFormField), '');
    await tapVisible(tester, find.text('保存目录'));
    expect(settings.backupPath, 'D:/backup');
    expect(settings.backupPath2, isEmpty);
    expect(find.text('未设置'), findsOneWidget);
  });

  testWidgets('浏览目录保留编辑弹窗，回填后保存才生效', (tester) async {
    window(tester, 1280);
    final picked = Completer<String?>();
    await pump(tester, backup(onBrowse: (_) => picked.future));
    await tapVisible(
        tester, find.byKey(const ValueKey('edit-backup-directory-2')));
    await tester.enterText(find.byType(TextFormField), 'F:/typed-path');
    await tester.tap(find.text('浏览'));
    await tester.pump();
    expect(find.text('更改备份目录 2'), findsOneWidget);
    expect(find.text('选择中…'), findsOneWidget);
    expect(settings.backupPath2, 'E:/backup');
    picked.complete('F:/picked-path');
    await tester.pumpAndSettle();
    expect(find.text('更改备份目录 2'), findsOneWidget);
    expect(find.text('F:/picked-path'), findsOneWidget);
    expect(settings.backupPath2, 'E:/backup');
    await tester.tap(find.text('保存目录'));
    await tester.pumpAndSettle();
    expect(settings.backupPath2, 'F:/picked-path');
    expect(settings.backupPath, 'D:/backup');
  });

  testWidgets('取消目录浏览保留手动输入，取消编辑不保存', (tester) async {
    window(tester, 1280);
    await pump(tester, backup(onBrowse: (_) async => null));
    await tapVisible(
        tester, find.byKey(const ValueKey('edit-backup-directory-2')));
    await tester.enterText(find.byType(TextFormField), 'F:/typed-path');
    await tester.tap(find.text('浏览'));
    await tester.pumpAndSettle();
    expect(find.text('更改备份目录 2'), findsOneWidget);
    expect(find.text('F:/typed-path'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(settings.backupPath2, 'E:/backup');
    expect(second.text, 'E:/backup');
  });

  testWidgets('自动备份关闭时禁用周期，未确认对象时禁止启动与备份', (tester) async {
    window(tester, 1280);
    await pump(tester, backup());
    expect(
        tester
            .widget<CompactDropdownFormField<int>>(
                find.byType(CompactDropdownFormField<int>))
            .enabled,
        isFalse);
    await tapVisible(tester, find.byType(Switch));
    expect(settings.autoBackup, isTrue);
    expect(
        tester
            .widget<CompactDropdownFormField<int>>(
                find.byType(CompactDropdownFormField<int>))
            .enabled,
        isTrue);
    settings.backupTargetV2 = null;
    settings.automatic = false;
    settings.notifyListeners();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '立即备份'))
            .onPressed,
        isNull);
    expect(find.text('确认使用此备份对象'), findsOneWidget);
  });

  testWidgets('设置页单屏网格：桌面填满且两列对齐，色条与状态标签可见，更多设置打开备份抽屉', (tester) async {
    window(tester, 1080);
    final database = DatabaseProvider();
    addTearDown(database.dispose);
    Widget page(WindowsThemeVariant variant) => MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<DatabaseProvider>.value(value: database),
          ],
          child: MaterialApp(
            theme: AppTheme.resolve(variant),
            home: const SettingsScreen(),
          ),
        );
    for (final variant in WindowsThemeVariant.values) {
      for (final size in [
        // 含外观主题后，填满布局需要更高窗口；744 走滚动避免溢出。
        const Size(1080, 900),
        const Size(1440, 900),
        const Size(800, 600),
        const Size(420, 800),
      ]) {
        tester.view.physicalSize = size;
        await pump(tester, page(variant));
        expect(tester.takeException(), isNull,
            reason: 'settings: $variant / $size');
        expect(find.byType(BackupSummaryCard), findsOneWidget);
        expect(find.byType(AboutSummaryCard), findsOneWidget);
        expect(find.byType(BackupSettingsPanel), findsNothing);
        expect(find.text('患者同步日志'), findsNothing);
        if (size.width >= 1080) {
          final theme =
              tester.getRect(find.byKey(const ValueKey('settings-theme-card')));
          final data =
              tester.getRect(find.byKey(const ValueKey('settings-data-card')));
          final summary = tester
              .getRect(find.byKey(const ValueKey('settings-backup-summary')));
          final about =
              tester.getRect(find.byKey(const ValueKey('settings-about-card')));
          expect(data.top, closeTo(summary.top, 0.01));
          expect(data.left, closeTo(theme.left, 0.01));
          expect(summary.right, closeTo(theme.right, 0.01));
          expect(about.top, greaterThan(summary.bottom));
          // 左右两列顶部、底部对齐，并填满可视区域。
          expect(data.bottom, closeTo(about.bottom, 0.01));
          final itemCenters = [
            '数据源配置',
            '同步与本地副本',
            '数据库结构检测',
            '结构检测日志',
          ].map((title) => tester.getCenter(find.text(title)).dy).toList();
          final itemGap = itemCenters[1] - itemCenters[0];
          expect(itemGap, greaterThan(60));
          for (var i = 2; i < itemCenters.length; i++) {
            expect(itemCenters[i] - itemCenters[i - 1], closeTo(itemGap, 0.01));
          }
          // 数据管理行故意不拉满 Expanded，底部可留白；只要求末项仍在卡片内。
          expect(itemCenters.last, lessThan(data.bottom));
          expect(itemCenters.first, greaterThan(data.top));
          expect(about.right, closeTo(theme.right, 0.01));
          expect(about.bottom, lessThanOrEqualTo(size.height));
          // 外观主题横跨顶栏，位于左右两列之上；间距与备份/关于间距一致。
          expect(theme.bottom, lessThan(data.top));
          expect(theme.bottom, lessThan(summary.top));
          expect(data.top - theme.bottom,
              closeTo(about.top - summary.bottom, 0.01));
          for (final themeVariant in WindowsThemeVariant.values) {
            final bar =
                find.byKey(ValueKey('theme-swatch-bar-${themeVariant.name}'));
            expect(bar, findsOneWidget);
            final segments = find.descendant(
                of: bar,
                matching: find.byKey(const ValueKey('theme-swatch-segment')));
            final tokens = themeVariant.tokens;
            expect(
                tester
                    .widgetList<ColoredBox>(segments)
                    .map((box) => box.color)
                    .toList(),
                [
                  tokens.primaryAccent,
                  tokens.secondaryAccent,
                  tokens.pageBackground
                ]);
            for (final segment in segments.evaluate()) {
              final box = segment.renderObject as RenderBox;
              expect(box.size.height, greaterThan(20));
              expect(box.size.width, greaterThan(20));
            }
          }
          expect(find.byKey(const ValueKey('settings-status-chips')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('settings-data-source-chip')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('settings-auto-backup-chip')),
              findsOneWidget);
          expect(find.textContaining('上次备份'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
    tester.view.physicalSize = const Size(1080, 900);
    await pump(tester, page(WindowsThemeVariant.purplePinkGray));
    await tapVisible(
        tester, find.byKey(const ValueKey('settings-backup-more')));
    expect(
        find.byKey(const ValueKey('settings-backup-drawer')), findsOneWidget);
    expect(find.byType(BackupSettingsPanel), findsOneWidget);
    expect(find.byType(BackupInfoDisplay), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapVisible(tester, find.byTooltip('关闭'));
    expect(find.byType(BackupSettingsPanel), findsNothing);
  });

  testWidgets('短桌面窗口设置页无溢出（滚动回退）', (tester) async {
    window(tester, 1080);
    final database = DatabaseProvider();
    addTearDown(database.dispose);
    tester.view.physicalSize = const Size(1080, 744);
    await pump(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<DatabaseProvider>.value(value: database),
          ],
          child: MaterialApp(
            theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
            home: const SettingsScreen(),
          ),
        ));
    expect(tester.takeException(), isNull);
    expect(find.byType(AboutSummaryCard), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-theme-card')), findsOneWidget);
  });

  testWidgets('关于在窄窗口改为单列且操作保持可用', (tester) async {
    window(tester, 420);
    var edits = 0;
    var opens = 0;
    var resets = 0;
    await pump(
        tester,
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.resolve(WindowsThemeVariant.purplePinkGray),
            home: Scaffold(
                body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: AboutSection(
                onEditAppName: () => edits++,
                onOpenDataStorageLocation: () => opens++,
                onResetAppData: () => resets++,
                getDataStorageLocation: (_) => 'test-data',
              ),
            )),
          ),
        ));
    expect(tester.getTopLeft(find.text('应用版本')).dy,
        greaterThan(tester.getTopLeft(find.text('应用名称')).dy));
    await tapVisible(tester, find.text('修改'));
    await tapVisible(tester, find.text('打开'));
    await tapVisible(tester, find.text('重置'));
    expect([edits, opens, resets], [1, 1, 1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('五套主题与宽窄窗口均无布局溢出', (tester) async {
    window(tester, 1280);
    for (final variant in WindowsThemeVariant.values) {
      for (final width in [420.0, 1024.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 1100);
        await pump(tester, source(_Configuration(), variant: variant));
        expect(tester.takeException(), isNull,
            reason: 'source: $variant / $width');
        await pump(tester, backup(variant: variant));
        expect(tester.takeException(), isNull,
            reason: 'backup: $variant / $width');
        expect(find.byType(AutoBackupSettings), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });
}
