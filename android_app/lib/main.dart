import 'services/data_sync/sync_status_banner.dart';
import 'services/data_sync/auto_sync_settings.dart';
import 'services/data_sync/snapshot_budget_settings.dart';
import 'services/data_sync/sync_credentials.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'theme/app_theme.dart';
import 'providers/database_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/app_state.dart';
import 'providers/financial_provider.dart';
import 'providers/material_provider.dart';
import 'providers/purchase_provider.dart';
import 'providers/user_provider.dart';
import 'providers/patient_provider.dart';
import 'providers/patient_image_provider.dart';
import 'providers/medical_record_provider.dart';
import 'providers/appointments_provider.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/settings_screen.dart';
import 'utils/app_lifecycle_manager.dart';
import 'utils/connection_manager.dart';
import 'utils/app_logger.dart';
import 'utils/app_paths.dart';
import 'services/data_sync/sync_session_factory.dart';
import 'services/data_sync/sync_runtime.dart';
import 'services/data_sync/first_run_datasource_page.dart';
import 'services/data_sync/database_diagnostics_page.dart';

// 临时声明的加载和错误页面
class SplashScreen extends StatelessWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 冷启动占位：浅色底，避免 MySQL 未就绪时出现黑屏。
    return const Scaffold(
      backgroundColor: Color(0xFFF8F9FA),
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

class ErrorScreen extends StatelessWidget {
  final String error;

  const ErrorScreen({Key? key, required this.error}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            const Text('出错了！', style: TextStyle(fontSize: 24)),
            const SizedBox(height: 8),
            Text(error, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                Provider.of<DatabaseProvider>(
                  context,
                  listen: false,
                ).initDatabase();
              },
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

// 主应用类，集成增强的生命周期管理
class MyApp extends StatefulWidget {
  final DatabaseProvider databaseProvider;
  final SettingsProvider settingsProvider;
  final AppState appState;

  const MyApp({
    Key? key,
    required this.databaseProvider,
    required this.settingsProvider,
    required this.appState,
  }) : super(key: key);

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _connectionManagerStarted = false;

  @override
  void initState() {
    super.initState();

    // 监听数据库提供者的初始化状态
    widget.databaseProvider.addListener(_onDatabaseProviderChanged);
    _onDatabaseProviderChanged();

    AppLogger.info('🚀 应用启动完成，等待数据库初始化后启动连接管理器');
  }

  @override
  void dispose() {
    widget.databaseProvider.removeListener(_onDatabaseProviderChanged);
    // 停止连接管理器
    ConnectionManager.instance.stopMonitoring();
    super.dispose();
  }

  /// 监听数据库提供者状态变化
  void _onDatabaseProviderChanged() {
    // 只有在数据库初始化完成且连接管理器还未启动时才启动
    if (widget.databaseProvider.isInitialized && !_connectionManagerStarted) {
      _connectionManagerStarted = true;

      AppLogger.info(
        '📊 数据库初始化完成，最终数据源: ${widget.databaseProvider.dataSourceLabel}',
      );

      // 延迟启动连接管理器，确保数据库类型已经确定
      Future.delayed(const Duration(milliseconds: 100), () {
        if (!mounted) return;
        AppLogger.info(
          '🔧 延迟启动连接管理器，当前数据源: ${widget.databaseProvider.dataSourceLabel}',
        );

        // 根据最终确定的数据库类型启动连接管理器
        ConnectionManager.instance.startMonitoring(widget.databaseProvider);

        AppLogger.info('🔧 连接管理器启动流程已完成');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = Provider.of<AppState>(context);

    return Consumer<SettingsProvider>(
      builder: (context, settings, _) {
        return AppLifecycleManager(
          child: MaterialApp(
            builder:
                (context, child) => SyncStatusBanner(
                  navigatorKey: appState.navigatorKey,
                  child: child ?? const SizedBox.shrink(),
                ),
            navigatorKey: appState.navigatorKey,
            debugShowCheckedModeBanner: false,
            title: '牙科诊所管理系统',
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: settings.themeMode,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            // 添加命名路由
            initialRoute: '/',
            routes: {
              '/':
                  (context) =>
                      SyncSessionFactory.firstRunRequired
                          ? const FirstRunDatasourcePage()
                          : SyncSessionFactory.diagnosticRequired
                          ? const DatabaseDiagnosticsPage()
                          : const LoginScreen(),
              '/home': (context) => const HomeScreen(),
              '/login':
                  (context) =>
                      SyncSessionFactory.firstRunRequired
                          ? const FirstRunDatasourcePage()
                          : SyncSessionFactory.diagnosticRequired
                          ? const DatabaseDiagnosticsPage()
                          : const LoginScreen(),
              '/settings': (context) => const SettingsScreen(),
            },
            // 移除home属性，使用initialRoute和routes
          ),
        );
      },
    );
  }
}

void main() async {
  // 确保Flutter绑定初始化
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // 初始化中文日期格式
  await initializeDateFormatting('zh_CN', null);

  final databaseProvider = DatabaseProvider();

  // 立即初始化设置提供者（不依赖数据库）
  final settingsProvider = SettingsProvider();
  await settingsProvider.init();
  SyncSessionFactory.readCredential = readMysqlSyncCredential;

  // 仅探测配置文件是否存在，不连接 MySQL，避免冷启动黑屏。
  try {
    await SyncSessionFactory.probeConfigPresence(
      await AppPaths.configDirectory,
    );
  } catch (_) {
    SyncSessionFactory.firstRunRequired = false;
    SyncSessionFactory.diagnosticRequired = true;
    SyncRuntime.instance.requiresConfiguredSession = true;
    SyncSessionFactory.configurationWarning =
        '所选数据源无法打开。请检查数据源配置；原数据库和副本保留，不会自动切换旧库。';
    SyncRuntime.instance.failSessionInitialization();
  }

  final appState = AppState();

  // 先画出登录/引导页，再在后台连接主库。
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: databaseProvider),
        ChangeNotifierProvider.value(value: settingsProvider),
        ChangeNotifierProvider.value(value: appState),
        // UserProvider must come first since other providers depend on it
        ChangeNotifierProxyProvider<DatabaseProvider, UserProvider>(
          create: (_) => UserProvider(),
          update: (_, dbProvider, userProvider) {
            userProvider ??= UserProvider();
            if (dbProvider.isInitialized &&
                (!userProvider.initialized ||
                    userProvider.dataSourceType != dbProvider.dbType)) {
              userProvider.initializeFromDatabase(dbProvider);
            }
            return userProvider;
          },
        ),
        ChangeNotifierProxyProvider2<
          DatabaseProvider,
          UserProvider,
          AppointmentsProvider
        >(
          create: (_) => AppointmentsProvider(),
          update: (_, dbProvider, userProvider, appointmentsProvider) {
            appointmentsProvider ??= AppointmentsProvider();
            if (dbProvider.isInitialized && !appointmentsProvider.initialized) {
              appointmentsProvider.initializeFromDatabase(dbProvider);
            }
            // 设置用户提供者用于权限控制
            appointmentsProvider.setUserProvider(userProvider);
            return appointmentsProvider;
          },
        ),
        ChangeNotifierProxyProvider2<
          DatabaseProvider,
          UserProvider,
          FinancialProvider
        >(
          create: (_) => FinancialProvider(),
          update: (_, dbProvider, userProvider, financialProvider) {
            financialProvider ??= FinancialProvider();
            if (dbProvider.isInitialized && !financialProvider.initialized) {
              financialProvider.initializeFromDatabase(dbProvider);
            }
            // 设置用户提供者用于权限控制
            financialProvider.setUserProvider(userProvider);
            return financialProvider;
          },
        ),
        ChangeNotifierProxyProvider2<
          DatabaseProvider,
          UserProvider,
          PatientProvider
        >(
          create: (_) => PatientProvider(),
          update: (_, dbProvider, userProvider, patientProvider) {
            patientProvider ??= PatientProvider();
            if (dbProvider.isInitialized && !patientProvider.initialized) {
              patientProvider.initializeFromDatabase(dbProvider);
            }
            // 设置用户提供者用于权限控制
            patientProvider.setUserProvider(userProvider);
            return patientProvider;
          },
        ),
        ChangeNotifierProxyProvider<DatabaseProvider, MaterialProvider>(
          create: (_) => MaterialProvider(),
          update: (_, dbProvider, materialProvider) {
            materialProvider ??= MaterialProvider();
            if (dbProvider.isInitialized && !materialProvider.initialized) {
              materialProvider.initializeFromDatabase(dbProvider);
            }
            return materialProvider;
          },
        ),
        ChangeNotifierProxyProvider2<
          DatabaseProvider,
          UserProvider,
          PurchaseProvider
        >(
          create: (_) => PurchaseProvider(),
          update: (_, dbProvider, userProvider, purchaseProvider) {
            purchaseProvider ??= PurchaseProvider();
            // 先绑定用户提供者，避免采购Provider初始化时权限服务捕获空引用。
            purchaseProvider.setUserProvider(userProvider);
            if (dbProvider.isInitialized && !purchaseProvider.initialized) {
              purchaseProvider.initializeFromDatabase(dbProvider);
            }
            return purchaseProvider;
          },
        ),
        ChangeNotifierProxyProvider<DatabaseProvider, PatientImageProvider>(
          create: (_) => PatientImageProvider(databaseProvider),
          update: (_, dbProvider, imageProvider) {
            imageProvider ??= PatientImageProvider(dbProvider);
            if (dbProvider.isInitialized && !imageProvider.initialized) {
              imageProvider.initializeFromDatabase(dbProvider);
            }
            return imageProvider;
          },
        ),
        ChangeNotifierProxyProvider<DatabaseProvider, MedicalRecordProvider>(
          create: (_) => MedicalRecordProvider(),
          update: (_, dbProvider, medicalRecordProvider) {
            medicalRecordProvider ??= MedicalRecordProvider();
            if (dbProvider.isInitialized &&
                !medicalRecordProvider.initialized) {
              medicalRecordProvider.initializeFromDatabase(dbProvider);
            }
            return medicalRecordProvider;
          },
        ),
      ],
      child: MyApp(
        databaseProvider: databaseProvider,
        settingsProvider: settingsProvider,
        appState: appState,
      ),
    ),
  );

  unawaited(_bootstrapDataSource(databaseProvider, appState));
}

/// 首帧后再连接 MySQL / 打开副本，失败也要尽快落到登录或诊断页。
Future<void> _bootstrapDataSource(
  DatabaseProvider databaseProvider,
  AppState appState,
) async {
  if (SyncSessionFactory.firstRunRequired) {
    unawaited(AutoSyncSettings.loadAndApply());
    unawaited(SnapshotBudgetSettings.load());
    return;
  }

  try {
    await SyncSessionFactory.attachFromConfigDirectory(
      await AppPaths.configDirectory,
      openMysql: SyncSessionFactory.connectExplicitMysql,
    );
  } catch (_) {
    SyncSessionFactory.firstRunRequired = false;
    SyncSessionFactory.diagnosticRequired = true;
    SyncRuntime.instance.requiresConfiguredSession = true;
    SyncSessionFactory.configurationWarning =
        '所选数据源无法打开。请检查数据源配置；原数据库和副本保留，不会自动切换旧库。';
    SyncRuntime.instance.failSessionInitialization();
  }

  if (!SyncSessionFactory.diagnosticRequired &&
      !SyncSessionFactory.firstRunRequired) {
    try {
      await databaseProvider.initDatabase();
    } catch (_) {
      SyncSessionFactory.firstRunRequired = false;
      SyncSessionFactory.diagnosticRequired = true;
      SyncRuntime.instance.requiresConfiguredSession = true;
      SyncSessionFactory.configurationWarning =
          '所选数据源初始化失败。请检查数据源配置；未切换到默认 SQLite，也未创建应急数据库。';
      SyncRuntime.instance.failSessionInitialization();
    }
  }

  // 在线时按保存的周期（默认 1 分钟）自动增量同步；回到前台由生命周期管理器触发。
  unawaited(AutoSyncSettings.loadAndApply());
  unawaited(SnapshotBudgetSettings.load());

  if (SyncSessionFactory.diagnosticRequired) {
    // 路由工厂会按新标志构建诊断页；替换当前入口避免停在未就绪的登录等待态。
    unawaited(() async {
      for (var i = 0; i < 40; i++) {
        final nav = appState.navigatorKey.currentState;
        if (nav != null) {
          nav.pushReplacementNamed('/login');
          return;
        }
        await Future.delayed(const Duration(milliseconds: 50));
      }
    }());
  }
}
