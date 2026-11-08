import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:math' as math;
import 'dart:ui';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

import '../providers/database_provider.dart';
import '../providers/user_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/app_state.dart';
import '../screens/home_screen.dart';
import '../features/users/helpers/credential_storage_helper.dart';
import '../utils/log_manager.dart';
import '../services/data_sync/sync_session_factory.dart';
import '../services/data_sync/target_backup_service.dart';
import '../widgets/clickable.dart';
import '../theme/brand_skin.dart';
import '../widgets/brand/brand_login_backdrop.dart';
import '../widgets/brand/brand_login_hero.dart';
import '../widgets/success_toast.dart';
import '../config/app_defaults.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen(
      {Key? key,
      this.startupStatus,
      this.startupFailed = false,
      this.onRetryStartup})
      : super(key: key);

  final String? startupStatus;
  final bool startupFailed;
  final VoidCallback? onRetryStartup;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  /// 弱网防重入：按钮禁用依赖 rebuild，连点仍可能在同一帧触发两次登录。
  static bool _loginInProgress = false;

  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController(text: 'admin');
  final _passwordController = TextEditingController(text: '123456');

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;
  bool _rememberPassword = false;

  late AnimationController _animationController;
  late AnimationController _ambientAnimationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: const Interval(0.0, 0.8, curve: Curves.easeOut),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: const Interval(0.2, 1.0, curve: Curves.easeOutCubic),
    ));

    _animationController.forward();

    _ambientAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();

    // 加载保存的登录信息
    _loadSavedCredentials();
  }

  // 加载保存的登录凭证
  Future<void> _loadSavedCredentials() async {
    final credentialData = await CredentialStorageHelper.loadSavedCredentials();
    if (credentialData != null) {
      setState(() {
        _usernameController.text = credentialData.username;
        _passwordController.text = credentialData.password;
        _rememberPassword = credentialData.rememberPassword;
      });
    }
  }

  // 保存登录凭证
  Future<void> _saveCredentials(String username, String password) async {
    await CredentialStorageHelper.saveCredentials(
      username,
      password,
      _rememberPassword,
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _animationController.dispose();
    _ambientAnimationController.dispose();
    super.dispose();
  }

  // 登录方法
  Future<void> _login() async {
    if (widget.startupStatus != null) return;
    if (_formKey.currentState?.validate() != true) {
      return;
    }

    // 系统仍在初始化时禁止登录
    final appState = Provider.of<AppState>(context, listen: false);
    if (appState.isInitializing) {
      return;
    }

    // 弱网下防止重复点击：第二次登录会竞争会话，造成进首页又弹回登录。
    if (_isLoading || _loginInProgress) {
      AppToastManager.showInfo(context, message: '正在登录，请稍候...');
      return;
    }
    _loginInProgress = true;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final directory = SyncSessionFactory.configDirectory;
      if (directory != null) {
        await SyncSessionFactory.attachFromConfigDirectory(directory);
      }
      if (!mounted) return;
      final dbProvider = Provider.of<DatabaseProvider>(context, listen: false);

      // 确保数据库已初始化
      if (!dbProvider.initialized) {
        await dbProvider.initDatabase();
      }
      if (!mounted) return;

      final username = _usernameController.text.trim();
      final password = _passwordController.text;

      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final settingsProvider =
          Provider.of<SettingsProvider>(context, listen: false);
      await userProvider.initializeFromDatabase(
        dbProvider,
        moduleDataSources: const {},
        dataSourceMode: 'global',
      );
      if (!mounted) return;
      final user = await userProvider.authenticate(username, password);
      final loginSuccess = user != null;

      if (loginSuccess) {
        dbProvider.setCurrentUser(user);
        // 保存登录凭证（如果勾选了记住密码）
        await _saveCredentials(username, password);

        // 登录成功，加载用户权限并导航到首页
        if (!mounted) return;

        // 获取当前用户并加载权限
        final currentUser = await dbProvider.getCurrentUser();

        if (currentUser != null) {
          final userId = currentUser.id;
          if (userId != null) {
            try {
              // 弱网同步不应卡住登录跳转；超时后仍进入首页，后台会继续重试。
              await SyncSessionFactory.recoverAuthenticatedUser(userId).timeout(
                const Duration(seconds: 12),
                onTimeout: () {
                  LogManager.w('LoginScreen', '登录后同步恢复超时，先进入首页');
                  return null;
                },
              );
            } catch (e) {
              LogManager.e('LoginScreen', '同步队列恢复失败', error: e);
            }
          }
          try {
            // 加载用户权限到UserProvider
            await userProvider.loadUserPermissions(currentUser);
          } catch (e) {
            LogManager.e('LoginScreen', '用户权限加载失败', error: e);
            // 权限加载失败不阻止登录，使用默认权限
            // 确保用户仍然设置在UserProvider中
            userProvider.setCurrentUser(currentUser);
          }
        }

        if (!mounted) return;
        Future<void>(() async {
          try {
            await TargetBackupService.checkDue(settingsProvider);
          } catch (_) {
            LogManager.w('LoginScreen', '自动备份未完成，请在备份设置查看');
          }
        });
        // 已在首页则不再二次跳转，避免闪烁。
        final route = ModalRoute.of(context);
        if (route?.settings.name != '/home') {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: '/home'),
              builder: (context) => const HomeScreen(),
            ),
          );
        }
      } else {
        // 登录失败
        setState(() {
          _errorMessage = '用户名或密码不正确';
        });
      }
    } catch (e) {
      LogManager.e('LoginScreen', '登录时出错', error: e);
      if (!mounted) return;
      setState(() {
        _errorMessage = '登录时出错: $e';
      });
    } finally {
      _loginInProgress = false;
      // 加载态保持到整段登录（含同步恢复）结束，避免中途又可点登录。
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 登录配色跟随五套外观主题。
    final skinPalette = BrandSkinPalette.fromTokens(
      context.tokens,
      textPrimary: context.colors.onSurface,
    );
    final appName = widget.startupStatus != null
        ? defaultAppName
        : Provider.of<SettingsProvider>(context).appName;

    return Scaffold(
      backgroundColor: skinPalette.washBottom,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final wide = w >= 980;
          final medium = w >= 720;
          final scale =
              math.min(w / 1280, h / 800).clamp(0.82, 1.12).toDouble();
          final padH = wide ? 56.0 * scale : (medium ? 28.0 : 16.0);
          final padV = wide ? 40.0 * scale : 16.0;
          final cardWidth = wide
              ? (400.0 * scale).clamp(360.0, 440.0)
              : medium
                  ? math.min(420.0, w - padH * 2)
                  : math.min(400.0, w - 32);
          final heroBand = wide ? math.min(500.0 * scale, w * 0.42) : 0.0;
          final safeLeft = wide ? heroBand + padH : (medium ? w * 0.08 : 0.0);
          final safeRight = cardWidth + padH + (wide ? 24.0 : 8.0);

          final hero = BrandLoginHero(
            palette: skinPalette,
            appName: appName,
            compact: !wide,
            scale: scale,
          );

          final card = FadeTransition(
            opacity: _fadeAnimation,
            child: SlideTransition(
              position: _slideAnimation,
              child: _buildLoginCard(
                context,
                !wide,
                cardWidth.toDouble(),
                scale,
                skinPalette,
              ),
            ),
          );

          return Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _ambientAnimationController,
                  builder: (context, child) {
                    return BrandLoginBackdrop(
                      palette: skinPalette,
                      progress: _ambientAnimationController.value,
                      safeLeft: safeLeft,
                      safeRight: safeRight,
                    );
                  },
                ),
              ),
              Positioned.fill(
                child: Padding(
                  padding:
                      EdgeInsets.symmetric(horizontal: padH, vertical: padV),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: SingleChildScrollView(
                                  key: const ValueKey('brand-login-hero'),
                                  child: hero,
                                ),
                              ),
                            ),
                            SizedBox(width: (36 * scale).clamp(16.0, 48.0)),
                            card,
                          ],
                        )
                      : SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints:
                                BoxConstraints(minHeight: h - padV * 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (medium) ...[
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: hero,
                                  ),
                                  SizedBox(height: 20 * scale),
                                ],
                                card,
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

  Widget _buildLoginCard(
    BuildContext context,
    bool isCompact,
    double cardWidth,
    double layoutScale,
    BrandSkinPalette skinPalette,
  ) {
    final tokens = context.tokens;
    final colors = context.colors;
    final radius = BorderRadius.circular((24 * layoutScale).clamp(20.0, 26.0));
    final updateText = DateFormat('MM-dd HH:mm').format(DateTime.now());

    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          width: cardWidth,
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.of(context).size.height * 0.94,
          ),
          padding: EdgeInsets.fromLTRB(
            isCompact ? 28 * layoutScale : 32 * layoutScale,
            isCompact ? 30 * layoutScale : 34 * layoutScale,
            isCompact ? 28 * layoutScale : 32 * layoutScale,
            isCompact ? 24 * layoutScale : 26 * layoutScale,
          ),
          decoration: BoxDecoration(
            color: skinPalette.cardFill.withValues(
              alpha:
                  Theme.of(context).brightness == Brightness.dark ? 0.90 : 0.88,
            ),
            borderRadius: radius,
            border: Border.all(
              color: skinPalette.cardBorder,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: skinPalette.accent.withValues(alpha: 0.22),
                blurRadius: 48,
                offset: const Offset(0, 28),
              ),
            ],
          ),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildLoginHeader(context, layoutScale, skinPalette),
                  SizedBox(
                      height: isCompact ? 18 * layoutScale : 22 * layoutScale),
                  _buildFieldLabel(context, '用户名', skinPalette),
                  const SizedBox(height: 10),
                  TextFormField(
                    enabled: widget.startupStatus == null,
                    controller: _usernameController,
                    decoration: _buildInputDecoration(
                      context,
                      skinPalette,
                      hintText: '请输入用户名',
                      prefixIcon: Icons.person_outline_rounded,
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return '请输入用户名';
                      }
                      return null;
                    },
                  ),
                  SizedBox(height: 20 * layoutScale),
                  _buildFieldLabel(context, '密码', skinPalette),
                  const SizedBox(height: 10),
                  TextFormField(
                    enabled: widget.startupStatus == null,
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: _buildInputDecoration(
                      context,
                      skinPalette,
                      hintText: '请输入密码',
                      prefixIcon: Icons.lock_outline_rounded,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 20,
                          color: skinPalette.heroMuted,
                        ),
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return '请输入密码';
                      }
                      return null;
                    },
                  ),
                  SizedBox(height: 18 * layoutScale),
                  Row(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: Checkbox(
                          value: _rememberPassword,
                          onChanged: (value) {
                            if (widget.startupStatus != null) return;
                            setState(() {
                              _rememberPassword = value ?? false;
                            });
                          },
                          activeColor: skinPalette.accent,
                          checkColor: colors.onPrimary,
                          side: BorderSide(color: tokens.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              tokens.smallBorderRadius / 2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Clickable(
                        onTap: () {
                          if (widget.startupStatus != null) return;
                          setState(() {
                            _rememberPassword = !_rememberPassword;
                          });
                        },
                        child: Text(
                          '记住密码',
                          style: TextStyle(
                            color: skinPalette.heroMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    _buildErrorMessage(context),
                  ],
                  SizedBox(height: 28 * layoutScale),
                  if (widget.startupStatus != null)
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildLoginButton(
                              context, layoutScale, true, skinPalette),
                          const SizedBox(height: 14),
                          Semantics(
                              liveRegion: true,
                              child: Text(widget.startupStatus!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: widget.startupFailed
                                          ? tokens.error
                                          : skinPalette.heroMuted,
                                      fontSize: 12,
                                      height: 1.5))),
                        ])
                  else
                    Consumer<AppState>(
                      builder: (context, appState, child) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildLoginButton(
                              context,
                              layoutScale,
                              appState.isInitializing,
                              skinPalette,
                            ),
                            SizedBox(height: 20 * layoutScale),
                            _buildFooterStatus(
                              context,
                              appState,
                              updateText,
                              skinPalette,
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginHeader(
    BuildContext context,
    double layoutScale,
    BrandSkinPalette skinPalette,
  ) {
    final appName = widget.startupStatus != null
        ? defaultAppName
        : Provider.of<SettingsProvider>(context).appName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '欢迎回来',
          style: TextStyle(
            color: skinPalette.heroTitle,
            fontSize: (26 * layoutScale).clamp(22.0, 28.0),
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
          ),
        ),
        SizedBox(height: 4 * layoutScale),
        Text(
          '登录$appName',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: skinPalette.heroMuted,
            fontSize: (13 * layoutScale).clamp(12.0, 14.0),
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: 12 * layoutScale),
        Container(
          width: (56 * layoutScale).clamp(48.0, 64.0),
          height: 3,
          decoration: BoxDecoration(
            gradient: skinPalette.headerLineGradient,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ],
    );
  }

  Widget _buildFieldLabel(
    BuildContext context,
    String text,
    BrandSkinPalette skinPalette,
  ) {
    return Text(
      text,
      style: TextStyle(
        color: skinPalette.heroMuted,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  InputDecoration _buildInputDecoration(
    BuildContext context,
    BrandSkinPalette skinPalette, {
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final tokens = context.tokens;
    final radius = BorderRadius.circular(12);

    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        color: skinPalette.heroMuted.withValues(alpha: 0.72),
        fontSize: 14,
      ),
      prefixIcon: Icon(
        prefixIcon,
        color: skinPalette.heroMuted,
        size: 20,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: skinPalette.fieldFill,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 14,
      ),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: skinPalette.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: skinPalette.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: skinPalette.accent.withValues(alpha: 0.85),
          width: 1.4,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: tokens.error.withValues(alpha: 0.7),
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(
          color: tokens.error,
          width: 1.4,
        ),
      ),
    );
  }

  Widget _buildErrorMessage(BuildContext context) {
    final tokens = context.tokens;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: tokens.errorContainer.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        border: Border.all(
          color: tokens.error.withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: tokens.error,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage ?? '',
              style: TextStyle(
                color: tokens.error,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooterStatus(
    BuildContext context,
    AppState appState,
    String updateText,
    BrandSkinPalette skinPalette,
  ) {
    final tokens = context.tokens;

    final Color statusColor;
    final String statusText;
    if (appState.isInitializing) {
      statusColor = tokens.warning;
      statusText = '系统初始化中';
    } else if (!appState.isMySQLConnected && appState.isMySQLConnectionFailed) {
      statusColor = tokens.warning;
      statusText = 'MySQL已降级';
    } else {
      statusColor = tokens.success;
      statusText = '系统运行正常';
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              statusText,
              style: TextStyle(
                color: skinPalette.heroMuted,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
        Flexible(
          child: Text(
            '最近更新：$updateText',
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: skinPalette.heroMuted,
              fontSize: 11.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoginButton(
    BuildContext context,
    double layoutScale,
    bool isSystemInitializing,
    BrandSkinPalette skinPalette,
  ) {
    final colors = context.colors;

    return Container(
      height: (48 * layoutScale).clamp(44.0, 52.0),
      decoration: BoxDecoration(
        gradient: skinPalette.buttonGradient,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: skinPalette.accent.withValues(alpha: 0.35),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: widget.startupFailed
            ? widget.onRetryStartup
            : (_isLoading || isSystemInitializing)
                ? null
                : _login,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 0,
        ),
        child: _isLoading
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: colors.onPrimary,
                      strokeWidth: 2.6,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '登录中',
                    style: TextStyle(
                      fontSize: (16 * layoutScale).clamp(15.0, 17.0),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              )
            : widget.startupFailed
                ? const Text('重新初始化')
                : isSystemInitializing
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              color: colors.onPrimary,
                              strokeWidth: 2.4,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '初始化中…',
                            style: TextStyle(
                              fontSize: (16 * layoutScale).clamp(15.0, 17.0),
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        '登录',
                        style: TextStyle(
                          fontSize: (16 * layoutScale).clamp(15.0, 17.0),
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
      ),
    );
  }
}
