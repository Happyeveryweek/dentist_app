import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dentist_app/features/settings/services/local_backup_service.dart';
import 'package:dentist_app/features/settings/widgets/backup_restore_section.dart';
import 'package:dentist_app/features/settings/widgets/settings_header.dart';
import 'package:dentist_app/features/settings/widgets/system_settings_section.dart';
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/settings_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/services/data_sync/sync_configuration.dart';
import 'package:dentist_app/services/data_sync/sync_configuration_page.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/theme/app_theme.dart';

class _Store extends SyncConfigurationStore {
  _Store() : super('unused');
  @override
  Future<Map<String, Object?>?> read() async => {
    'selected_source': 'mysql_primary',
    'mysql_reconnect_interval_seconds': 30,
    'mysql': {
      'host': 'db.example.test',
      'port': 3306,
      'database': 'clinic_demo',
      'user': 'clinic_user',
      'password_ref': 'fixture',
    },
    'standalone_sqlite_path': 'fixture.sqlite',
  };
}

class _Reminder extends SettingsProvider {
  bool value = true;
  @override
  bool get appointmentReminder => value;
  @override
  Future<void> updateAppointmentReminder(bool next) async {
    value = next;
    notifyListeners();
  }
}

class _Backups extends LocalBackupService {
  _Backups(this.fixture);
  final String fixture;
  int restored = 0;
  int deleted = 0;
  bool verified = true;
  String? blocker;
  @override
  Future<String?> sourcePath(LocalBackupTarget target) async => fixture;
  @override
  Future<String> directoryDescription(LocalBackupTarget target) async =>
      '内部共享存储/Documents/牙科诊所备份/dentist_app_backups/${target.name}';
  @override
  Future<List<LocalBackupEntry>> list(
    LocalBackupTarget target, {
    bool verify = false,
  }) async =>
      deleted > 0
          ? []
          : [
            LocalBackupEntry(
              path: fixture,
              target: target,
              createdAt: DateTime(2026, 11, 7, 10, 30),
              sizeBytes: 24700000,
              sha256: '',
              auto: false,
              verified: verified,
              documentName: 'replica_20261107_103000.sqlite',
              grouped: true,
            ),
          ];
  @override
  Future<String?> restoreBlocker(LocalBackupTarget target) async => blocker;
  @override
  Future<String> restore(
    LocalBackupEntry entry, {
    Future<void> Function()? closeStandalone,
  }) async {
    restored++;
    return '测试还原完成';
  }

  @override
  Future<void> delete(LocalBackupEntry entry) async {
    deleted++;
  }
}

void main() {
  final boundary = GlobalKey();
  late Directory temporary;
  late _Backups backups;
  setUpAll(() async {
    await (FontLoader('NotoSansSC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.ttf'))).load();
    await (FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temporary = await Directory.systemTemp.createTemp('settings_layout_');
    final fixture = File('${temporary.path}/mysql_clinic_demo_replica.sqlite');
    final file = await fixture.open(mode: FileMode.write);
    await file.truncate(12400000);
    await file.close();
    backups = _Backups(fixture.path);
    SyncRuntime.instance.configurationRequiresRestart = false;
  });
  tearDown(() async {
    await temporary.delete(recursive: true);
  });

  Future<void> settleIo(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double width = 400,
    double scale = 1,
    bool dark = false,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'NotoSansSC'),
          primaryTextTheme: base.primaryTextTheme.apply(
            fontFamily: 'NotoSansSC',
          ),
        ),
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: RepaintBoundary(
                key: boundary,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
        home: Scaffold(body: page),
      ),
    );
    await settleIo(tester);
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    const directory = String.fromEnvironment('settingsReviewDir');
    if (directory.isEmpty) return;
    await tester.runAsync(() async {
      final render = boundary.currentContext?.findRenderObject();
      if (render is! RenderRepaintBoundary) throw StateError('缺少渲染边界');
      final picture = await render.toImage(pixelRatio: 2);
      final data = await picture.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('无法生成页面截图');
      await Directory(directory).create(recursive: true);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(data.buffer.asUint8List());
      picture.dispose();
    });
  }

  Widget sourcePage() => SyncConfigurationPage(
    service: SyncConfigurationService(
      store: _Store(),
      readCredential: (_) async => 'fixture-only',
      writeCredential: (_, _) async {},
    ),
    dataDirectory: temporary.path,
    standalonePath: 'fixture.sqlite',
  );

  Widget systemPage(
    _Reminder reminder, {
    String role = UserRole.admin,
    required VoidCallback logout,
  }) => MultiProvider(
    providers: [
      ChangeNotifierProvider<SettingsProvider>.value(value: reminder),
      ChangeNotifierProvider(
        create:
            (_) => UserProvider(
              currentUser: User(
                username: '林医生',
                password: 'fixture-only',
                role: role,
              ),
            ),
      ),
    ],
    child: DefaultTabController(
      length: 3,
      initialIndex: 2,
      child: Column(
        children: [
          const SettingsHeader(),
          Expanded(child: SystemSettingsSection(onLogout: logout)),
        ],
      ),
    ),
  );

  testWidgets('数据源只保留同步维护入口，外置标签与窄屏大字号不溢出', (tester) async {
    for (final (width, scale) in [(400.0, 1.0), (320.0, 1.5), (400.0, 2.0)]) {
      await pump(tester, sourcePage(), width: width, scale: scale);
      expect(find.text('数据从哪里来'), findsOneWidget);
      expect(find.text('从主库重新下载完整副本'), findsNothing);
      expect(find.text('同步与本地副本'), findsOneWidget);
      if (scale == 1) await screenshot(tester, 'data-source');
      await tester.ensureVisible(find.text('编辑'));
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('sync-field-MySQL 密码')),
            )
            .controller
            ?.text,
        isEmpty,
      );
      for (final label in ['主机地址', '端口', '数据库名', 'MySQL 账号', 'MySQL 密码']) {
        final field = find.byKey(ValueKey('sync-field-$label'));
        await tester.ensureVisible(field);
        expect(tester.widget<TextField>(field).decoration?.labelText, isNull);
      }
      if (scale == 1) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
        await tester.pumpAndSettle();
        await screenshot(tester, 'data-source-edit');
      }
      expect(tester.takeException(), isNull, reason: '$width / $scale');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('备份列表取消不还原不删除，明确确认才调用服务', (tester) async {
    await pump(tester, BackupRestoreSection(service: backups));
    await screenshot(tester, 'backup-overview');
    final restore = find.text('还原此备份');
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await screenshot(tester, 'backup-records');
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await screenshot(tester, 'backup-restore-sheet');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(backups.restored, 0);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认还原'));
    await settleIo(tester);
    expect(backups.restored, 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.ensureVisible(find.text('删除'));
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(backups.deleted, 0);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除备份'));
    await settleIo(tester);
    expect(backups.deleted, 1);
  });

  testWidgets('损坏备份禁用还原，服务阻止时不开确认面板', (tester) async {
    backups.verified = false;
    await pump(tester, BackupRestoreSection(service: backups));
    final action = find.widgetWithText(OutlinedButton, '还原此备份');
    expect(tester.widget<OutlinedButton>(action).onPressed, isNull);
    backups.verified = true;
    backups.blocker = '存在待上传修改';
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, BackupRestoreSection(service: backups));
    await tester.ensureVisible(find.text('还原此备份'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('还原此备份'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(backups.restored, 0);
    expect(find.text('不能还原：存在待上传修改'), findsOneWidget);
  });

  testWidgets('备份长路径与操作在窄屏大字号和深色主题内可用', (tester) async {
    for (final (scale, dark) in [(1.5, false), (2.0, false), (1.0, true)]) {
      await pump(
        tester,
        BackupRestoreSection(service: backups),
        width: 320,
        scale: scale,
        dark: dark,
      );
      final path = find.byKey(const ValueKey('backup-directory-full-path'));
      expect(tester.widget<SelectableText>(path).maxLines, isNull);
      await tester.ensureVisible(find.text('还原此备份'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$scale / $dark');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('系统页角色、预约开关与退出回调保留，手机布局和大字号不溢出', (tester) async {
    final reminder = _Reminder();
    var logout = 0;
    await pump(tester, systemPage(reminder, logout: () => logout++));
    expect(find.text('管理员'), findsOneWidget);
    await screenshot(tester, 'system-settings');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(reminder.value, isFalse);
    await tester.ensureVisible(find.text('退出登录'));
    await tester.tap(find.text('退出登录'));
    expect(logout, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(
      tester,
      systemPage(reminder, role: UserRole.doctor, logout: () {}),
      width: 320,
      scale: 2,
    );
    expect(find.text('用户管理'), findsNothing);
    expect(find.text('医生'), findsOneWidget);
    await tester.ensureVisible(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
