import 'package:flutter/material.dart';

import '../config/app_defaults.dart';
import '../theme/app_theme.dart';
import '../theme/theme_context_extensions.dart';

/// 首帧后启动原有初始化流程，连接主库期间仍有可见的应用页面。
class AppStartup extends StatefulWidget {
  const AppStartup({super.key, required this.initialize});

  final Future<Widget> Function(ValueChanged<String> onStatus) initialize;

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  String _status = '正在准备启动…';
  Widget? _application;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initialize();
    });
  }

  Future<void> _initialize() async {
    try {
      final application = await widget.initialize((status) {
        if (mounted) setState(() => _status = status);
      });
      if (mounted) setState(() => _application = application);
    } catch (error, stackTrace) {
      debugPrint('启动流程异常: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      // 生产入口返回原有 ErrorApp；此处防止未捕获初始化异常留下空白页。
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final application = _application;
    if (application != null) return application;

    return MaterialApp(
      title: defaultAppName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.standardTheme(),
      home: Builder(builder: (context) {
        final tokens = context.tokens;
        return Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        _failed
                            ? Icons.error_outline
                            : Icons.medical_services_outlined,
                        color: _failed ? tokens.error : tokens.primaryAccent,
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(defaultAppName,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: tokens.textPrimary)),
                    const SizedBox(height: 26),
                    if (!_failed) ...[
                      LinearProgressIndicator(
                        color: tokens.primaryAccent,
                        backgroundColor:
                            tokens.primaryAccent.withValues(alpha: .1),
                        minHeight: 3,
                      ),
                      const SizedBox(height: 18),
                    ],
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _failed ? '应用初始化失败，请重新启动后重试' : _status,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14,
                            height: 1.6,
                            color: _failed ? tokens.error : tokens.textMuted),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(_failed ? '请检查启动日志或数据源配置' : '正在准备本地数据与工作环境',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(fontSize: 12, color: tokens.textMuted)),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
