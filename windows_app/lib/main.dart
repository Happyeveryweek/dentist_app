import 'services/data_sync/sync_status_banner.dart';
import 'services/data_sync/target_backup_service.dart';
import 'services/data_sync/patient_sync_session.dart';
import 'services/data_sync/database_diagnostics_page.dart';
import 'services/data_sync/auto_sync_settings.dart';
import 'services/data_sync/snapshot_budget_settings.dart';
import 'services/data_sync/sync_runtime.dart';
import 'services/data_sync/replica_data_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:ui';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'dart:io';
import 'dart:async';
import 'package:intl/intl.dart';
import 'package:window_manager/window_manager.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

import 'theme/app_theme.dart';
import 'providers/database_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/app_state.dart';
import 'providers/material_provider.dart';
import 'providers/purchase_provider.dart';
import 'providers/financial_provider.dart';
import 'providers/user_provider.dart'; // Added import for UserProvider
import 'providers/appointment_provider.dart';
import 'providers/patient_provider.dart'; // Added import for PatientProvider
import 'providers/medical_record_provider.dart'; // Added import for MedicalRecordProvider
import 'screens/modern_dashboard_screen.dart';
import 'features/settings/services/config_storage_service.dart';
import 'screens/patients_screen.dart';
import 'screens/appointments_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/login_screen.dart';
import 'utils/app_paths.dart';
import 'services/data_sync/sync_session_factory.dart';
import 'utils/log_manager.dart';
import 'utils/single_instance.dart';
import 'utils/windows_foreground.dart';
import 'services/medical_template_service.dart';
import 'config/app_defaults.dart';
import 'models/data_source.dart';
import 'models/app_module.dart';
import 'widgets/app_startup.dart';

/// 保持引用，窗口恢复前台时触发同步。
// ignore: unused_element
AppLifecycleListener? _syncLifecycleListener;

void main() async {
  // 确保Flutter绑定初始化
  WidgetsFlutterBinding.ensureInitialized();

  // Windows平台单实例检测：优先激活已有主窗口，失败再显示紧凑提示页
  if (Platform.isWindows) {
    final instance = await SingleInstance.acquire();
    if (!instance.isPrimary) {
      final activated = WindowsForeground.activateExisting(
        hwnd: instance.existingHwnd,
        pid: instance.existingPid,
        windowTitle: defaultAppName,
      );
      if (activated) {
        // 静默成功：已将主窗口置于前台
        exit(0);
      }

      try {
        await windowManager.ensureInitialized();
        const duplicateSize = Size(520, 560);
        const duplicateWindowOptions = WindowOptions(
          size: duplicateSize,
          minimumSize: duplicateSize,
          maximumSize: duplicateSize,
          center: true,
          title: defaultAppName,
          titleBarStyle: TitleBarStyle.normal,
          windowButtonVisibility: true,
        );
        await windowManager.waitUntilReadyToShow(
          duplicateWindowOptions,
          () async {
            try {
              await windowManager.setResizable(false);
              await windowManager.setMaximizable(false);
            } catch (_) {}
            await windowManager.show();
            await windowManager.focus();
          },
        );
      } catch (_) {
        // 重复打开提示页属于兜底路径，窗口初始化失败时继续展示提示内容即可。
      }

      runApp(
        AlreadyRunningApp(
          existingPid: instance.existingPid,
          existingHwnd: instance.existingHwnd,
        ),
      );
      return;
    }
  }

  final startupTheme = await ConfigStorageService.readStartupTheme();
  runApp(AppStartup(
      initialize: (onStatus) => _initializeApplication(onStatus, startupTheme),
      themeVariant: startupTheme));
}

Future<Widget> _initializeApplication(
    ValueChanged<String> onStatus, WindowsThemeVariant startupTheme) async {
  try {
    onStatus('正在准备本地文件…');
    // 初始化应用路径管理（日志落盘前必须先初始化）
    await AppPaths.initialize();
    await AppPaths.initializeAllDirectories();

    // 初始化日志管理器
    await LogManager.initialize();

    // 设置全局错误处理（必须在日志管理器初始化之后）
    FlutterError.onError = (FlutterErrorDetails details) {
      LogManager.e(
        'Global',
        'Flutter UI错误',
        error: details.exception,
        stackTrace: details.stack,
      );
      FlutterError.dumpErrorToConsole(details, forceReport: true);
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      LogManager.e(
        'Global',
        '异步错误',
        error: error,
        stackTrace: stack,
      );
      return true; // 已处理
    };

    LogManager.i('Main', 'main(): 应用启动开始');

    // 初始化医疗模板服务（如果没有模板数据则创建默认模板）
    onStatus('正在加载诊疗模板…');
    try {
      final hasV2Profile =
          await File('${AppPaths.configDirectory}/${SyncProfileV2.fileName}')
              .exists();
      final hasTemplateData =
          hasV2Profile || await MedicalTemplateService.hasTemplateData();
      if (!hasTemplateData) {
        LogManager.i('Main', 'main(): 初始化默认医疗模板...');
        await MedicalTemplateService.initializeDefaultTemplates();
        LogManager.i('Main', '默认医疗模板初始化完成');
      }
    } catch (e, stackTrace) {
      LogManager.e('Main', '医疗模板初始化失败', error: e, stackTrace: stackTrace);
      // 继续，不阻止应用启动
    }

    // 设置Windows应用窗口
    onStatus('正在准备应用窗口…');
    if (Platform.isWindows) {
      try {
        LogManager.i('Main', 'main(): 初始化Windows窗口...');
        await windowManager.ensureInitialized();
        WindowOptions windowOptions = const WindowOptions(
          title: defaultAppName,
          titleBarStyle: TitleBarStyle.normal,
          windowButtonVisibility: true,
        );
        await windowManager.waitUntilReadyToShow(windowOptions, () async {
          await windowManager.show();
          await windowManager.focus();
        });
        // 将真实 HWND 写入锁文件，供二次启动激活
        // ignore: unawaited_futures
        SingleInstance.captureAndStoreHwnd(windowTitle: defaultAppName);
        LogManager.i('Main', 'Windows窗口初始化成功');
      } catch (e, stackTrace) {
        LogManager.e('Main', 'Windows窗口初始化失败',
            error: e, stackTrace: stackTrace);
        // 继续运行，窗口初始化失败不应该阻止应用启动
      }
    }

    // 初始化intl日期格式
    onStatus('正在加载日期与界面资源…');
    try {
      LogManager.i('Main', 'main(): 初始化日期格式...');
      Intl.defaultLocale = 'zh_CN';
      await initializeDateFormatting('zh_CN', null);
      LogManager.i('Main', '日期格式初始化成功');
    } catch (e, stackTrace) {
      LogManager.e('Main', '日期格式初始化失败', error: e, stackTrace: stackTrace);
    }

    // 在Windows和Linux平台上初始化sqflite
    if (Platform.isWindows || Platform.isLinux) {
      try {
        LogManager.i('Main', 'main(): 初始化数据库工厂...');
        // 初始化FFI
        sqfliteFfiInit();
        // 设置全局databaseFactory为databaseFactoryFfi
        databaseFactory = databaseFactoryFfi;
        LogManager.i('Main', '数据库工厂初始化成功: $databaseFactory');
        SyncSessionFactory.readCredential = (_) async =>
            (await SharedPreferences.getInstance())
                .getString('mysqlPassword') ??
            '';
        try {
          onStatus('正在连接数据源并检查本地副本…');
          await SyncSessionFactory.attachFromConfigDirectory(
            AppPaths.configDirectory,
            openMysql: SyncSessionFactory.connectExplicitMysql,
          );
        } catch (_) {
          SyncSessionFactory.diagnosticRequired = true;
          SyncRuntime.instance.requiresConfiguredSession = true;
          SyncSessionFactory.configurationWarning =
              '当前 MySQL 专属副本或连接无法打开。请先诊断，不会切到旧 SQLite 继续录入。';
        }
      } catch (e, stackTrace) {
        LogManager.e('Main', '数据库工厂初始化失败', error: e, stackTrace: stackTrace);
        rethrow;
      }
    }

    // 确保所有平台都正确设置了数据库工厂

    // 在线时按保存的周期（默认 1 分钟）自动增量同步，窗口回到前台时立即同步一次。
    unawaited(AutoSyncSettings.loadAndApply());
    unawaited(SnapshotBudgetSettings.load());
    _syncLifecycleListener = AppLifecycleListener(
      onResume: () => unawaited(SyncRuntime.instance.onForeground()),
    );

    LogManager.i('Main', 'main(): 准备启动应用...');
    return DentistApp(initialTheme: startupTheme);
  } catch (e, stackTrace) {
    // 日志系统可能尚未初始化，使用 debugPrint 作为最后兜底
    debugPrint('应用启动失败: $e');
    debugPrint('堆栈: $stackTrace');
    // 交由启动登录页展示失败状态并允许重试。
    rethrow;
  }
}

// 错误应用 - 当main()出现未捕获的异常时显示
class ErrorApp extends StatelessWidget {
  final String error;

  const ErrorApp({Key? key, required this.error}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: context.tokens.errorContainer,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline,
                    color: context.tokens.error, size: 64),
                const SizedBox(height: 20),
                const Text('应用启动失败',
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 20),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      error,
                      style: TextStyle(
                          fontSize: 14, color: context.colors.onSurface),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// 应用已运行提示界面
class AlreadyRunningApp extends StatelessWidget {
  const AlreadyRunningApp({
    Key? key,
    this.existingPid,
    this.existingHwnd,
  }) : super(key: key);

  final int? existingPid;
  final int? existingHwnd;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.standardTheme(),
      home: AlreadyRunningScreen(
        existingPid: existingPid,
        existingHwnd: existingHwnd,
      ),
    );
  }
}

class AlreadyRunningScreen extends StatefulWidget {
  const AlreadyRunningScreen({
    Key? key,
    this.existingPid,
    this.existingHwnd,
  }) : super(key: key);

  final int? existingPid;
  final int? existingHwnd;

  @override
  State<AlreadyRunningScreen> createState() => _AlreadyRunningScreenState();
}

class _AlreadyRunningScreenState extends State<AlreadyRunningScreen> {
  static const Color _clinicGreen = Color(0xFF2F9E6E);
  static const int _initialSeconds = 5;

  int _secondsRemaining = _initialSeconds;
  Timer? _countdownTimer;
  bool _activating = false;
  String _statusText = '未能自动切换到已打开窗口';
  bool _statusOk = false;

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        _exitApp();
        return;
      }
      setState(() {
        _secondsRemaining -= 1;
      });
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _switchToExisting() async {
    if (_activating) return;
    setState(() => _activating = true);
    try {
      final ok = WindowsForeground.activateExisting(
        hwnd: widget.existingHwnd,
        pid: widget.existingPid,
        windowTitle: defaultAppName,
      );
      if (!mounted) return;
      setState(() {
        _statusOk = ok;
        _statusText = ok ? '已将主窗口置于前台' : '未能切换，请手动点击任务栏图标';
        _activating = false;
      });
      if (ok) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        await _exitApp();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusOk = false;
        _statusText = '切换失败，请手动点击任务栏图标';
        _activating = false;
      });
    }
  }

  Future<void> _exitApp() async {
    _countdownTimer?.cancel();
    try {
      if (Platform.isWindows) {
        await windowManager.close();
      }
    } catch (_) {
      // ignore and fall back to process exit
    }
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 132,
                  width: double.infinity,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topCenter,
                    children: [
                      Container(
                        height: 108,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: _clinicGreen,
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.10),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.filter_none_rounded,
                            color: _clinicGreen,
                            size: 32,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  '应用已在运行',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1A2B3A),
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '检测到本机已有$defaultAppName在运行。为避免数据冲突，请使用已打开的窗口。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.55,
                    color: Color(0xFF5B6B7C),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _statusOk
                        ? _clinicGreen.withValues(alpha: 0.12)
                        : const Color(0xFFFFF4E5),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _statusOk
                            ? Icons.check_circle_rounded
                            : Icons.info_outline_rounded,
                        size: 16,
                        color:
                            _statusOk ? _clinicGreen : const Color(0xFFB26A00),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _statusText,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _statusOk
                                ? _clinicGreen
                                : const Color(0xFF8A5A00),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        color: Color(0xFF3B82F6),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '此提示将在 $_secondsRemaining 秒后自动关闭',
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: Color(0xFF5B6B7C),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: _activating ? null : _switchToExisting,
                    icon: _activating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.open_in_new_rounded, size: 20),
                    label: Text(_activating ? '正在切换…' : '切换到已打开窗口'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _clinicGreen,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor:
                          _clinicGreen.withValues(alpha: 0.6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton(
                    onPressed: _exitApp,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF1A2B3A),
                      side: const BorderSide(color: Color(0xFFD0D7DE)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('立即退出'),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '关闭后可继续在已打开的主窗口中操作',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: Color(0xFF8A97A5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DentistApp extends StatelessWidget {
  const DentistApp(
      {Key? key, this.initialTheme = WindowsThemeVariant.medicalBlue})
      : super(key: key);
  final WindowsThemeVariant initialTheme;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()),
        ChangeNotifierProvider(
            create: (_) => SettingsProvider(initialTheme: initialTheme)),
        ChangeNotifierProvider(create: (_) => DatabaseProvider()),
        ChangeNotifierProxyProvider<DatabaseProvider, UserProvider>(
          create: (_) => UserProvider(),
          update: (_, dbProvider, userProvider) {
            userProvider ??= UserProvider();

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 智能初始化：根据配置模式决定数据源类型
            userProvider.initializeFromDatabase(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
            );

            return userProvider;
          },
        ),
        ChangeNotifierProxyProvider2<DatabaseProvider, UserProvider,
            FinancialProvider>(
          create: (_) => FinancialProvider(),
          update: (_, dbProvider, userProvider, financialProvider) {
            financialProvider ??= FinancialProvider();

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 使用initializeFromDatabase方法，传递模块配置和用户权限提供者
            financialProvider.initializeFromDatabase(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
              userProvider: userProvider,
            );

            return financialProvider;
          },
        ),
        ChangeNotifierProxyProvider<DatabaseProvider, MaterialProvider>(
          create: (_) => MaterialProvider(),
          update: (_, dbProvider, materialProvider) {
            materialProvider ??= MaterialProvider();

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 智能初始化：根据配置模式决定数据源类型
            materialProvider.initializeFromDatabase(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
            );

            return materialProvider;
          },
        ),
        ChangeNotifierProxyProvider2<DatabaseProvider, UserProvider,
            PurchaseProvider>(
          create: (_) => PurchaseProvider(),
          update: (_, dbProvider, userProvider, purchaseProvider) {
            purchaseProvider ??= PurchaseProvider();

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 使用initializeFromDatabase方法，传递模块配置和用户权限提供者
            purchaseProvider.initializeFromDatabase(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
              userProvider: userProvider,
            );

            return purchaseProvider;
          },
        ),
        ChangeNotifierProxyProvider2<DatabaseProvider, UserProvider,
            PatientProvider>(
          create: (_) => PatientProvider(),
          update: (_, dbProvider, userProvider, patientProvider) {
            patientProvider ??= PatientProvider();

            patientProvider.setUserProvider(userProvider);

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 智能初始化：根据配置模式决定数据源类型
            patientProvider.initializeFromDatabase(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
              userProvider: userProvider,
            );

            return patientProvider;
          },
        ),
        ChangeNotifierProxyProvider3<DatabaseProvider, PatientProvider,
            UserProvider, AppointmentProvider>(
          create: (_) => AppointmentProvider(),
          update: (_, dbProvider, patientProvider, userProvider,
              appointmentProvider) {
            appointmentProvider ??= AppointmentProvider();

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 智能初始化：根据配置模式决定数据源类型，并传递PatientProvider
            appointmentProvider.initializeFromDatabase(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
              patientProvider: patientProvider,
              userProvider: userProvider,
            );

            return appointmentProvider;
          },
        ),
        ChangeNotifierProxyProvider2<DatabaseProvider, UserProvider,
            MedicalRecordProvider>(
          create: (_) => MedicalRecordProvider(),
          update: (_, dbProvider, userProvider, medicalRecordProvider) {
            medicalRecordProvider ??= MedicalRecordProvider();

            // 获取设置提供者以获取模块配置
            final settings = Provider.of<SettingsProvider>(_, listen: false);
            final dataSourceMode = settings.dataSourceMode;
            final moduleDataSources = settings.moduleDataSources;

            // 立即同步初始化数据源
            medicalRecordProvider.initializeFromDatabaseSync(
              dbProvider,
              moduleDataSources: moduleDataSources,
              dataSourceMode: dataSourceMode,
              userProvider: userProvider,
            );

            return medicalRecordProvider;
          },
        ),
      ],
      child: const AppWithProviders(),
    );
  }
}

class AppWithProviders extends StatefulWidget {
  const AppWithProviders({Key? key}) : super(key: key);

  @override
  State<AppWithProviders> createState() => _AppWithProvidersState();
}

class _AppWithProvidersState extends State<AppWithProviders> {
  Timer? _backupTimer;
  UserProvider? _backupUser;
  SettingsProvider? _backupSettings;
  void _scheduleBackupCheck() {
    Future<void>(() async {
      if (!mounted || _backupUser?.currentUser == null) return;
      final session = SyncRuntime.instance.session;
      if (session is PatientSyncSession &&
          !session.authenticatedForMaintenance) {
        return;
      }
      final settings = _backupSettings;
      if (settings == null) return;
      try {
        await TargetBackupService.checkDue(settings);
      } catch (_) {
        LogManager.w('Main', '自动备份未完成，请在备份设置检查目标与目录');
      }
    });
  }

  void _startBackupSchedule(SettingsProvider settings) {
    if (_backupTimer != null) return;
    _backupSettings = settings;
    _backupUser = context.read<UserProvider>();
    _backupUser?.addListener(_scheduleBackupCheck);
    settings.addListener(_scheduleBackupCheck);
    _backupTimer = Timer.periodic(
        const Duration(minutes: 1), (_) => _scheduleBackupCheck());
    _scheduleBackupCheck();
  }

  @override
  void dispose() {
    _backupTimer?.cancel();
    _backupUser?.removeListener(_scheduleBackupCheck);
    _backupSettings?.removeListener(_scheduleBackupCheck);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    LogManager.i('Main', 'AppWithProviders initState: 开始初始化Provider');
    // 首帧渲染完成后再执行初始化，避免 build 阶段 notifyListeners
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeProviders();
    });
  }

  Future<void> _initializeProviders() async {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final dbProvider = Provider.of<DatabaseProvider>(context, listen: false);
    final appState = Provider.of<AppState>(context, listen: false);

    appState.setInitializing(true, status: '系统初始化中...');

    try {
      // 初始化设置
      await settings.init();
      _startBackupSchedule(settings);
      if (SyncSessionFactory.diagnosticRequired) return;
      if (boundReplicaSession != null) {
        dbProvider.adoptReplicaSession();
        await _initializeDataProviders(
            dbProvider: dbProvider,
            moduleDataSources: const {},
            dataSourceMode: 'global');
        return;
      }

      final standalone = SyncSessionFactory.standaloneSqlitePath;
      if (standalone != null) {
        await dbProvider.setDataSourceType('sqlite',
            customSqlitePath: standalone);
        await _initializeDataProviders(
            dbProvider: dbProvider,
            moduleDataSources: const {},
            dataSourceMode: 'global');
        return;
      }
      // 设置数据源类型 - 确保有默认值
      String dataSourceType = settings.dataSourceType;
      if (dataSourceType.isEmpty) {
        LogManager.w('Main', '数据源类型为空，使用默认SQLite');
        dataSourceType = DataSourceType.sqlite.storageValue;
        await settings.setDataSourceType(DataSourceType.sqlite.storageValue);
      }
      LogManager.i('Main', '初始化数据源类型: $dataSourceType');

      // 检查数据源模式
      final dataSourceMode = settings.dataSourceMode;
      var runtimeModuleDataSources = settings.moduleDataSources;
      LogManager.i('Main', '数据源模式: $dataSourceMode');

      if (dataSourceType == DataSourceType.sqlite.storageValue) {
        // 如果是SQLite，检查是否有自定义数据库路径
        String? sqliteDbPath = settings.sqliteDbPath;
        LogManager.i('Main', 'SQLite数据库路径: $sqliteDbPath');

        // 直接在切换数据源时传递自定义路径
        await dbProvider.setDataSourceType(
          dataSourceType,
          customSqlitePath: sqliteDbPath,
        );
        // 主动选择SQLite，不是MySQL失败，所以 isFailure = false
        appState.setMySQLConnectionStatus(false, isFailure: false);
      } else if (dataSourceType == DataSourceType.mysql.storageValue) {
        // 如果是MySQL，设置连接参数
        Map<String, dynamic> mysqlSettings = {
          'host': settings.mysqlHost,
          'port': int.tryParse(settings.mysqlPort) ??
              MySqlConnectionPolicy.defaultPort,
          'database': settings.mysqlDatabase,
          'username': settings.mysqlUsername,
          'password': settings.mysqlPassword,
        };

        LogManager.i('Main', 'MySQL设置: $mysqlSettings');

        try {
          // 尝试初始化MySQL连接
          await dbProvider.setDataSourceType(
            dataSourceType,
            mysqlSettings: mysqlSettings,
          );
          // MySQL连接成功
          appState.setMySQLConnectionStatus(true, isFailure: false);
        } catch (mysqlError) {
          LogManager.e('Main', 'MySQL连接失败，自动回退到SQLite', error: mysqlError);
          // 自动回退到SQLite
          await dbProvider
              .setDataSourceType(DataSourceType.sqlite.storageValue);
          // 更新设置中的数据源类型
          await settings.setDataSourceType(DataSourceType.sqlite.storageValue);
          // MySQL连接失败，设置 isFailure = true
          appState.setMySQLConnectionStatus(false, isFailure: true);
        }
      } else {
        LogManager.w('Main', '未知的数据源类型，使用默认SQLite');
        // 默认使用SQLite，并确保设置被保存
        await dbProvider.setDataSourceType(DataSourceType.sqlite.storageValue);
        await settings.setDataSourceType(DataSourceType.sqlite.storageValue);
        // 主动选择SQLite，不是MySQL失败
        appState.setMySQLConnectionStatus(false, isFailure: false);
      }

      // 如果是模块化模式，检查是否需要额外初始化MySQL连接
      if (dataSourceMode == DataSourceMode.modular.storageValue) {
        final moduleDataSources = settings.moduleDataSources;
        final affectedModules = moduleDataSources.entries
            .where((entry) => entry.value == DataSourceType.mysql.storageValue)
            .map((entry) => entry.key)
            .toList();
        final hasMySQLModules = affectedModules.isNotEmpty;

        if (hasMySQLModules &&
            dataSourceType != DataSourceType.mysql.storageValue) {
          LogManager.i('Main', '检测到模块化模式中有MySQL模块，初始化MySQL连接...');

          // 初始化MySQL连接
          Map<String, dynamic> mysqlSettings = {
            'host': settings.mysqlHost,
            'port': int.tryParse(settings.mysqlPort) ??
                MySqlConnectionPolicy.defaultPort,
            'database': settings.mysqlDatabase,
            'username': settings.mysqlUsername,
            'password': settings.mysqlPassword,
          };

          // 初始化MySQL连接（不改变当前数据源类型）
          try {
            // 添加5秒的主级超时保险，防止长时间等待
            await dbProvider.initializeMySQLConnection(mysqlSettings).timeout(
              MySqlConnectionPolicy.modularInitializationTimeout,
              onTimeout: () {
                LogManager.w('Main', 'MySQL连接初始化超时，自动降级到SQLite');
                throw TimeoutException('MySQL连接超时');
              },
            );
            // MySQL连接成功
            appState.setMySQLConnectionStatus(true,
                affectedModules: affectedModules, isFailure: false);
          } catch (mysqlError) {
            LogManager.e('Main', '模块化模式下MySQL连接失败', error: mysqlError);
            // MySQL连接失败，设置 isFailure = true
            appState.setMySQLConnectionStatus(false,
                affectedModules: affectedModules, isFailure: true);

            // 当MySQL连接失败时，临时将受影响的模块数据源切换到SQLite（仅运行时，不保存）
            LogManager.w('Main', '临时将受影响的模块数据源切换到SQLite（仅运行时）...');
            final temporaryModuleDataSources =
                Map<String, String>.from(settings.moduleDataSources);
            for (final module in affectedModules) {
              temporaryModuleDataSources[module] =
                  DataSourceType.sqlite.storageValue;
              LogManager.w('Main', '临时切换 $module 模块到SQLite（不保存设置）');
            }
            runtimeModuleDataSources = temporaryModuleDataSources;

            // 更新各个Provider的模块数据源配置（仅运行时）
            if (!mounted) return;
            if (affectedModules
                .contains(AppModule.purchase.dataSourceConfigKey)) {
              final purchaseProvider =
                  Provider.of<PurchaseProvider>(context, listen: false);
              purchaseProvider
                  .updateModuleDataSources(temporaryModuleDataSources);
            }
            if (affectedModules
                .contains(AppModule.financial.dataSourceConfigKey)) {
              final financialProvider =
                  Provider.of<FinancialProvider>(context, listen: false);
              financialProvider
                  .updateModuleDataSources(temporaryModuleDataSources);
            }
            if (affectedModules
                .contains(AppModule.patients.dataSourceConfigKey)) {
              final patientProvider =
                  Provider.of<PatientProvider>(context, listen: false);
              patientProvider
                  .updateModuleDataSources(temporaryModuleDataSources);
            }
            if (affectedModules.contains(AppModule.users.dataSourceConfigKey)) {
              final userProvider =
                  Provider.of<UserProvider>(context, listen: false);
              userProvider.updateModuleDataSources(temporaryModuleDataSources);
            }
            if (affectedModules
                .contains(AppModule.appointments.dataSourceConfigKey)) {
              final appointmentProvider =
                  Provider.of<AppointmentProvider>(context, listen: false);
              appointmentProvider
                  .updateModuleDataSources(temporaryModuleDataSources);
            }
            if (affectedModules
                .contains(AppModule.materials.dataSourceConfigKey)) {
              final materialProvider =
                  Provider.of<MaterialProvider>(context, listen: false);
              materialProvider
                  .updateModuleDataSources(temporaryModuleDataSources);
            }
            if (affectedModules
                .contains(AppModule.medicalRecords.dataSourceConfigKey)) {
              final medicalRecordProvider =
                  Provider.of<MedicalRecordProvider>(context, listen: false);
              medicalRecordProvider
                  .updateModuleDataSources(temporaryModuleDataSources);
            }
          }
        }
      }

      if (!mounted) return;
      appState.setInitializing(true, status: '系统初始化中...');
      await _initializeDataProviders(
        dbProvider: dbProvider,
        moduleDataSources: runtimeModuleDataSources,
        dataSourceMode: dataSourceMode,
      );

      if (!mounted) return;
      // 在数据库初始化后检查是否需要执行自动备份
      _scheduleBackupCheck();
    } catch (e, stackTrace) {
      LogManager.e('Main', '初始化时发生错误', error: e, stackTrace: stackTrace);
      if (SyncRuntime.instance.requiresConfiguredSession) {
        return;
      }
      try {
        // 发生错误时，尝试使用默认SQLite
        LogManager.w('Main', '尝试使用默认SQLite初始化...');
        await dbProvider.setDataSourceType(DataSourceType.sqlite.storageValue);
        // 确保设置被保存
        await settings.setDataSourceType(DataSourceType.sqlite.storageValue);
        LogManager.i('Main', '默认SQLite初始化成功');
      } catch (fallbackError, fallbackStackTrace) {
        LogManager.e('Main', '默认SQLite初始化也失败',
            error: fallbackError, stackTrace: fallbackStackTrace);
        // 最后的兜底：创建最基本的SQLite数据库
        try {
          LogManager.w('Main', '尝试创建最基本的SQLite数据库...');
          await _createEmergencyDatabase(dbProvider, settings);
          LogManager.i('Main', '紧急数据库创建成功');
        } catch (emergencyError, emergencyStackTrace) {
          LogManager.e('Main', '紧急数据库创建失败',
              error: emergencyError, stackTrace: emergencyStackTrace);
        }
      }
    } finally {
      if (mounted) {
        appState.setInitializing(false,
            status: SyncRuntime.instance.requiresConfiguredSession &&
                    SyncRuntime.instance.session == null
                ? '主库会话未就绪，请检查全局数据源配置'
                : '系统就绪');
      }
    }
  }

  Future<void> _initializeDataProviders({
    required DatabaseProvider dbProvider,
    required Map<String, String> moduleDataSources,
    required String dataSourceMode,
  }) async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final patientProvider =
        Provider.of<PatientProvider>(context, listen: false);
    final financialProvider =
        Provider.of<FinancialProvider>(context, listen: false);
    final materialProvider =
        Provider.of<MaterialProvider>(context, listen: false);
    final purchaseProvider =
        Provider.of<PurchaseProvider>(context, listen: false);
    final appointmentProvider =
        Provider.of<AppointmentProvider>(context, listen: false);
    final medicalRecordProvider =
        Provider.of<MedicalRecordProvider>(context, listen: false);

    await userProvider.initializeFromDatabase(
      dbProvider,
      moduleDataSources: moduleDataSources,
      dataSourceMode: dataSourceMode,
    );
    await patientProvider.initializeFromDatabase(
      dbProvider,
      moduleDataSources: moduleDataSources,
      dataSourceMode: dataSourceMode,
      userProvider: userProvider,
    );
    await Future.wait([
      financialProvider.initializeFromDatabase(
        dbProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: dataSourceMode,
        patientProvider: patientProvider,
        userProvider: userProvider,
      ),
      materialProvider.initializeFromDatabase(
        dbProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: dataSourceMode,
      ),
      purchaseProvider.initializeFromDatabase(
        dbProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: dataSourceMode,
        userProvider: userProvider,
      ),
      appointmentProvider.initializeFromDatabase(
        dbProvider,
        moduleDataSources: moduleDataSources,
        dataSourceMode: dataSourceMode,
        patientProvider: patientProvider,
        userProvider: userProvider,
      ),
    ]);
    medicalRecordProvider.initializeFromDatabaseSync(
      dbProvider,
      moduleDataSources: moduleDataSources,
      dataSourceMode: dataSourceMode,
      userProvider: userProvider,
    );
  }

  // 紧急数据库创建方法 - 当所有其他方法都失败时使用
  Future<void> _createEmergencyDatabase(
      DatabaseProvider dbProvider, SettingsProvider settings) async {
    LogManager.i('Main', '开始创建紧急SQLite数据库...');

    try {
      // 强制使用默认路径创建SQLite数据库
      await dbProvider.setDataSourceType(DataSourceType.sqlite.storageValue,
          customSqlitePath: null);

      // 确保设置被保存
      await settings.setDataSourceType(DataSourceType.sqlite.storageValue);

      LogManager.i('Main', '紧急SQLite数据库创建成功');
    } catch (e) {
      LogManager.e('Main', '紧急数据库创建失败', error: e);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    try {
      final appState = Provider.of<AppState>(context);
      final settings = Provider.of<SettingsProvider>(context);

      return MaterialApp(
        title: settings.appName,
        navigatorKey: appState.navigatorKey,
        theme: AppTheme.resolve(settings.windowsThemeVariant),
        builder: (context, child) {
          final content = child;
          if (content == null) return const SizedBox.shrink();
          return SyncStatusBanner(
              navigatorKey: appState.navigatorKey, child: content);
        },
        debugShowCheckedModeBanner: false,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('zh', 'CN'),
          Locale('en', 'US'),
        ],
        routes: {
          '/login': (context) => const LoginScreen(),
        },
        home: SyncSessionFactory.diagnosticRequired
            ? const DatabaseDiagnosticsPage()
            : const LoginScreen(),
      );
    } catch (e) {
      LogManager.e('Main', 'AppWithProviders build错误', error: e);
      return MaterialApp(
        home: Scaffold(
          backgroundColor: context.tokens.errorContainer,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline,
                      color: context.tokens.error, size: 64),
                  const SizedBox(height: 20),
                  const Text('应用界面加载失败',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 20),
                  Expanded(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        '$e',
                        style: TextStyle(
                            fontSize: 14, color: context.colors.onSurface),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({Key? key}) : super(key: key);

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;

  // 不再自动执行数据库结构检测，只在用户主动点击时才执行

  // 页面列表
  final List<Widget> _pages = [
    const ModernDashboardScreen(),
    const PatientsScreen(),
    const AppointmentsScreen(),
    const SettingsScreen(),
  ];

  // 侧边导航项
  List<NavigationRailDestination> get _navItems => [
        const NavigationRailDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard),
          label: Text('仪表盘'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people),
          label: Text('患者管理'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month),
          label: Text('预约管理'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: Text('系统设置'),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          // 侧边导航栏 - Windows风格
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (int index) {
              setState(() {
                _selectedIndex = index;
              });
            },
            labelType: NavigationRailLabelType.all,
            destinations: _navItems,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32.0),
              child: Column(
                children: [
                  Container(
                    height: 60,
                    width: 60,
                    decoration: BoxDecoration(
                      color: context.tokens.primaryAccent,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        Icons.medical_services,
                        color: context.tokens.cardBackground,
                        size: 30,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '牙科诊所',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
            ),
            backgroundColor: context.tokens.cardBackground,
            elevation: 3,
          ),

          // 分隔线
          const VerticalDivider(thickness: 1, width: 1),

          // 主内容区域
          Expanded(child: _pages[_selectedIndex]),
        ],
      ),
    );
  }
}

// 获取当前主题的ThemeData
ThemeData getThemeData(BuildContext context) {
  final settings = Provider.of<SettingsProvider>(context, listen: false);
  return AppTheme.resolve(settings.windowsThemeVariant);
}
