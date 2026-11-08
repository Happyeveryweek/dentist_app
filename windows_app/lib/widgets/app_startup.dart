import 'package:flutter/material.dart';

import '../config/app_defaults.dart';
import '../screens/login_screen.dart';
import '../theme/app_theme.dart';

/// 首帧后启动原有初始化流程，连接主库期间仍有可见的应用页面。
class AppStartup extends StatefulWidget {
  const AppStartup(
      {super.key,
      required this.initialize,
      this.themeVariant = WindowsThemeVariant.medicalBlue});

  final Future<Widget> Function(ValueChanged<String> onStatus) initialize;
  final WindowsThemeVariant themeVariant;

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  String _status = '正在准备启动…';
  Widget? _application;
  bool _failed = false;
  bool _initializing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initialize();
    });
  }

  Future<void> _initialize() async {
    if (_initializing) return;
    _initializing = true;
    setState(() {
      _failed = false;
      _status = '正在准备启动…';
    });
    try {
      final application = await widget.initialize((status) {
        if (mounted) setState(() => _status = status);
      });
      if (mounted) setState(() => _application = application);
    } catch (error, stackTrace) {
      debugPrint('启动流程异常: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      // 初始化失败仍留在登录页，允许用户明确重试。
      if (mounted) setState(() => _failed = true);
    } finally {
      _initializing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final application = _application;
    if (application != null) return application;

    return MaterialApp(
      title: defaultAppName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(widget.themeVariant),
      home: LoginScreen(
        startupStatus: _failed ? '应用初始化失败，请检查数据源或启动日志后重试' : _status,
        startupFailed: _failed,
        onRetryStartup: _initialize,
      ),
    );
  }
}
