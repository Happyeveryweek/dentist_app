import 'package:flutter/material.dart';
import '../utils/message_toast_helper.dart';
import '../features/users/widgets/login_header.dart';
import '../features/users/widgets/login_form.dart';
import '../features/users/widgets/login_bottom_decorations.dart';
import '../features/users/widgets/database_error_dialog.dart';
import '../features/users/services/login_credentials_service.dart';
import '../features/users/services/login_database_switch_service.dart';
import '../features/users/services/login_initialization_service.dart';
import '../features/users/services/login_handler.dart';
import '../features/users/services/database_connection_service.dart';

/// 登录界面
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isInitializing = true;
  bool _isLoggingIn = false;
  bool _rememberPassword = false;
  bool _isRestoringCredentials = false;
  bool _initializationFailed = false;
  bool _initializationRunning = false;

  @override
  void initState() {
    super.initState();

    _usernameController.addListener(_handleCredentialsDraftChanged);
    _passwordController.addListener(_handleCredentialsDraftChanged);

    // 加载保存的登录信息
    _loadSavedCredentials();

    // 监听数据库切换
    LoginDatabaseSwitchService.setupDatabaseSwitchListener(context);

    // 等待数据库初始化完成
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _waitForInitialization();
    });
  }

  /// 加载保存的登录信息
  Future<void> _loadSavedCredentials() async {
    _isRestoringCredentials = true;
    final credentials = await LoginCredentialsService.loadSavedCredentials();
    if (!mounted) {
      _isRestoringCredentials = false;
      return;
    }
    setState(() {
      _usernameController.text = credentials.username;
      _passwordController.text = credentials.password;
      _rememberPassword = credentials.rememberPassword;
    });
    _isRestoringCredentials = false;
  }

  Future<void> _handleCredentialsDraftChanged() async {
    if (_isRestoringCredentials || !_rememberPassword) {
      return;
    }

    await LoginCredentialsService.saveCredentials(
      _usernameController.text.trim(),
      _passwordController.text,
      true,
    );
  }

  Future<void> _handleRememberPasswordChanged(bool value) async {
    setState(() {
      _rememberPassword = value;
    });

    if (value) {
      await LoginCredentialsService.saveCredentials(
        _usernameController.text.trim(),
        _passwordController.text,
        true,
      );
      return;
    }

    await LoginCredentialsService.clearSavedCredentials();
  }

  // 等待数据库和用户表初始化完成
  Future<void> _waitForInitialization() async {
    if (_initializationRunning) return;
    _initializationRunning = true;
    setState(() {
      _isInitializing = true;
      _initializationFailed = false;
    });
    var initialized = false;
    try {
      initialized = await LoginInitializationService.waitForInitialization(
        context,
        (_) {},
      );
    } finally {
      _initializationRunning = false;
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _initializationFailed = !initialized;
        });
      }
    }
  }

  @override
  void dispose() {
    _usernameController.removeListener(_handleCredentialsDraftChanged);
    _passwordController.removeListener(_handleCredentialsDraftChanged);
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 添加安全区域检查
    if (!mounted) return const SizedBox.shrink();

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      resizeToAvoidBottomInset: true, // 允许键盘弹出时调整布局
      body: LayoutBuilder(
        builder: (context, constraints) {
          // 根据屏幕高度调整间距和内容大小
          final screenHeight = constraints.maxHeight;
          final isSmallScreen = screenHeight < 600;
          final verticalSpacing = isSmallScreen ? 16.0 : 28.0;
          final logoSize = isSmallScreen ? 80.0 : 100.0;
          final fontSize = isSmallScreen ? 24.0 : 28.0;
          final bottomArtworkClearance = screenHeight * 0.14;

          return Stack(
            children: [
              // 背景图片层
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    image: DecorationImage(
                      image: const AssetImage(
                        'assets/images/login_clinical_console.png',
                      ),
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      colorFilter: ColorFilter.mode(
                        Colors.black.withValues(alpha: 0.15),
                        BlendMode.darken,
                      ),
                    ),
                  ),
                ),
              ),
              // 内容层 - 使用可滚动但智能适配的布局
              SafeArea(
                child: SingleChildScrollView(
                  physics:
                      screenHeight > 700
                          ? const NeverScrollableScrollPhysics() // 大屏幕禁止滚动
                          : const ClampingScrollPhysics(), // 小屏幕允许必要滚动
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight:
                          screenHeight -
                          MediaQuery.of(context).padding.top -
                          MediaQuery.of(context).padding.bottom,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        isSmallScreen ? 16 : 24,
                        isSmallScreen ? 16 : 24,
                        isSmallScreen ? 16 : 24,
                        bottomArtworkClearance,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Logo和标题 - 根据屏幕大小调整
                          LoginHeader(logoSize: logoSize, fontSize: fontSize),

                          SizedBox(height: verticalSpacing),

                          Column(
                            children: [
                              // 始终为背景底部的牙齿标识预留空间
                              LoginForm(
                                formKey: _formKey,
                                usernameController: _usernameController,
                                passwordController: _passwordController,
                                obscurePassword: _obscurePassword,
                                rememberPassword: _rememberPassword,
                                isInitializing: _isInitializing,
                                initializationFailed: _initializationFailed,
                                isLoggingIn: _isLoggingIn,
                                isSmallScreen: isSmallScreen,
                                onObscurePasswordChanged: (value) {
                                  setState(() {
                                    _obscurePassword = value;
                                  });
                                },
                                onRememberPasswordChanged:
                                    _handleRememberPasswordChanged,
                                onLogin: _handleLogin,
                              ),
                              SizedBox(height: verticalSpacing * 0.6),
                              LoginBottomDecorations(
                                isSmallScreen: isSmallScreen,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 处理登录
  Future<void> _handleLogin() async {
    if (_initializationFailed) {
      await _waitForInitialization();
      return;
    }
    // 如果还在初始化，不允许登录
    if (_isInitializing) {
      MessageToastHelper.showWarning(context, '系统正在初始化，请稍候...');
      return;
    }
    if (_isLoggingIn) {
      MessageToastHelper.showWarning(context, '正在登录，请稍候...');
      return;
    }

    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();

    setState(() {
      _isLoggingIn = true;
    });
    try {
      await LoginHandler.handleLogin(
        context,
        username,
        password,
        _rememberPassword,
      );
    } on LoginDatabaseException {
      // 数据库连接错误，显示对话框
      if (mounted) {
        DatabaseErrorDialog.show(
          context,
          onRetryMySQL: _retryMySQLConnection,
          onSwitchToSQLite: _switchToSQLite,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingIn = false;
        });
      }
    }
  }

  /// 重试MySQL连接
  Future<void> _retryMySQLConnection() async {
    await DatabaseConnectionService.retryMySQLConnection(context);
  }

  /// 切换到SQLite数据库
  Future<void> _switchToSQLite() async {
    await DatabaseConnectionService.switchToSQLite(context);
  }
}
