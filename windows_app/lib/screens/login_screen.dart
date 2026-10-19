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

class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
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
    if (_formKey.currentState?.validate() != true) {
      return;
    }

    // 系统仍在初始化时禁止登录
    final appState = Provider.of<AppState>(context, listen: false);
    if (appState.isInitializing) {
      return;
    }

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
        moduleDataSources: settingsProvider.moduleDataSources,
        dataSourceMode: settingsProvider.dataSourceMode,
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
              await SyncSessionFactory.recoverAuthenticatedUser(userId);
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
          try { await TargetBackupService.checkDue(settingsProvider); }
          catch (_) { LogManager.w('LoginScreen', '自动备份未完成，请在备份设置查看'); }
        });
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const HomeScreen()),
        );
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
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isCompact = size.width < 980 || size.height < 720;
    final tokens = context.tokens;

    return Scaffold(
      backgroundColor: tokens.pageBackground,
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/login_clinical_console.png',
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tokens.panelBackground.withValues(alpha: 0.16),
                    tokens.pageBackground.withValues(alpha: 0.08),
                    tokens.primaryAccent.withValues(alpha: 0.05),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ambientAnimationController,
                builder: (context, child) {
                  return CustomPaint(
                    painter: _LoginAmbientPainter(
                      progress: _ambientAnimationController.value,
                      primary: tokens.primaryAccent,
                      secondary: tokens.secondaryAccent,
                      border: tokens.border,
                      panel: tokens.panelBackground,
                    ),
                  );
                },
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final layoutScale = math
                  .min(
                    constraints.maxWidth / 1920,
                    constraints.maxHeight / 1080,
                  )
                  .clamp(0.86, 1.08)
                  .toDouble();
              final preferredCardWidth =
                  (520.0 * layoutScale).clamp(430.0, 560.0).toDouble();
              final availableCardWidth = constraints.maxWidth < 620
                  ? constraints.maxWidth - 32
                  : constraints.maxWidth * (isCompact ? 0.72 : 0.42);
              final cardWidth = math
                  .min(preferredCardWidth, availableCardWidth)
                  .clamp(360.0, preferredCardWidth)
                  .toDouble();
              final cardAlignment = constraints.maxWidth < 620
                  ? Alignment.center
                  : isCompact
                      ? const Alignment(0.36, 0)
                      : const Alignment(0.48, 0);

              return Align(
                alignment: cardAlignment,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal:
                        constraints.maxWidth < 620 ? 16 : 42 * layoutScale,
                    vertical: isCompact ? 16 : 38 * layoutScale,
                  ),
                  child: FadeTransition(
                    opacity: _fadeAnimation,
                    child: SlideTransition(
                      position: _slideAnimation,
                      child: _buildLoginCard(
                        context,
                        isCompact,
                        cardWidth,
                        layoutScale,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLoginCard(
    BuildContext context,
    bool isCompact,
    double cardWidth,
    double layoutScale,
  ) {
    final tokens = context.tokens;
    final colors = context.colors;
    final radius = BorderRadius.circular(isCompact ? 24 : 32 * layoutScale);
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
            isCompact ? 34 * layoutScale : 54 * layoutScale,
            isCompact ? 40 * layoutScale : 56 * layoutScale,
            isCompact ? 34 * layoutScale : 54 * layoutScale,
            isCompact ? 34 * layoutScale : 48 * layoutScale,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tokens.panelBackground.withValues(alpha: 0.72),
                tokens.panelBackground.withValues(alpha: 0.34),
                tokens.secondaryAccent.withValues(alpha: 0.10),
              ],
            ),
            borderRadius: radius,
            border: Border.all(
              color: tokens.panelBackground.withValues(alpha: 0.72),
            ),
            boxShadow: [
              BoxShadow(
                color: tokens.primaryAccent.withValues(alpha: 0.18),
                blurRadius: 42,
                offset: const Offset(0, 24),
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
                  _buildLoginHeader(context, layoutScale),
                  SizedBox(
                      height: isCompact ? 30 * layoutScale : 40 * layoutScale),
                  _buildFieldLabel(context, '用户名'),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _usernameController,
                    decoration: _buildInputDecoration(
                      context,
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
                  _buildFieldLabel(context, '密码'),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: _buildInputDecoration(
                      context,
                      hintText: '请输入密码',
                      prefixIcon: Icons.lock_outline_rounded,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 20,
                          color: tokens.iconMuted,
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
                            setState(() {
                              _rememberPassword = value ?? false;
                            });
                          },
                          activeColor: tokens.primaryAccent,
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
                          setState(() {
                            _rememberPassword = !_rememberPassword;
                          });
                        },
                        child: Text(
                          '记住密码',
                          style: TextStyle(
                            color: colors.onSurface.withValues(alpha: 0.82),
                            fontSize: 14,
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
                  Consumer<AppState>(
                    builder: (context, appState, child) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildLoginButton(
                            context,
                            layoutScale,
                            appState.isInitializing,
                            appState.initializationStatus,
                          ),
                          SizedBox(height: 28 * layoutScale),
                          _buildFooterStatus(context, appState, updateText),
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

  Widget _buildLoginHeader(BuildContext context, double layoutScale) {
    final tokens = context.tokens;
    final colors = context.colors;

    return Consumer<SettingsProvider>(
      builder: (context, settingsProvider, child) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShaderMask(
              shaderCallback: (bounds) {
                return tokens.primaryHeaderGradient.createShader(
                  Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                );
              },
              child: Text(
                '欢迎回来',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: (32 * layoutScale).clamp(28.0, 34.0),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            SizedBox(height: 12 * layoutScale),
            Text(
              '登录${settingsProvider.appName}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurface.withValues(alpha: 0.82),
                fontSize: (16 * layoutScale).clamp(15.0, 17.0),
                fontWeight: FontWeight.w500,
              ),
            ),
            SizedBox(height: 18 * layoutScale),
            Container(
              width: (160 * layoutScale).clamp(128.0, 192.0),
              height: 4,
              decoration: BoxDecoration(
                gradient: tokens.primaryHeaderGradient,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: tokens.primaryAccent.withValues(alpha: 0.26),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFieldLabel(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        color: context.colors.onSurface.withValues(alpha: 0.86),
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  InputDecoration _buildInputDecoration(
    BuildContext context, {
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final tokens = context.tokens;

    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        color: tokens.textMuted.withValues(alpha: 0.72),
        fontSize: 15,
      ),
      prefixIcon: Icon(
        prefixIcon,
        color: tokens.iconMuted,
        size: 22,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: tokens.panelBackground.withValues(alpha: 0.58),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 15,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        borderSide: BorderSide(color: tokens.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        borderSide: BorderSide(
          color: tokens.panelBackground.withValues(alpha: 0.64),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        borderSide: BorderSide(
          color: tokens.primaryAccent.withValues(alpha: 0.75),
          width: 1.4,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        borderSide: BorderSide(
          color: tokens.error.withValues(alpha: 0.7),
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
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
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: statusColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: statusColor.withValues(alpha: 0.28),
                blurRadius: 8,
                spreadRadius: 2,
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          statusText,
          style: TextStyle(
            color: tokens.textMuted,
            fontSize: 14,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Text(
            '|',
            style: TextStyle(
              color: tokens.border,
              fontSize: 14,
            ),
          ),
        ),
        Flexible(
          child: Text(
            '上次更新：$updateText',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tokens.textMuted,
              fontSize: 14,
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
    String initializationStatus,
  ) {
    final tokens = context.tokens;
    final colors = context.colors;

    return Container(
      height: (50 * layoutScale).clamp(46.0, 54.0),
      decoration: BoxDecoration(
        gradient: tokens.primaryHeaderGradient,
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        boxShadow: [
          BoxShadow(
            color: tokens.primaryAccent.withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: (_isLoading || isSystemInitializing) ? null : _login,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
          ),
          elevation: 0,
        ),
        child: _isLoading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: colors.onPrimary,
                  strokeWidth: 2.6,
                ),
              )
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
                        initializationStatus,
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

class _LoginAmbientPainter extends CustomPainter {
  const _LoginAmbientPainter({
    required this.progress,
    required this.primary,
    required this.secondary,
    required this.border,
    required this.panel,
  });

  final double progress;
  final Color primary;
  final Color secondary;
  final Color border;
  final Color panel;

  @override
  void paint(Canvas canvas, Size size) {
    _paintSoftSweep(canvas, size);
    _paintBottomWaves(canvas, size);
    _paintBreathingNodes(canvas, size);
  }

  void _paintSoftSweep(Canvas canvas, Size size) {
    final x = size.width * ((progress * 1.25) % 1.0);
    final rect = Rect.fromCenter(
      center: Offset(x, size.height * 0.48),
      width: size.width * 0.22,
      height: size.height * 1.25,
    );
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          panel.withValues(alpha: 0),
          panel.withValues(alpha: 0.12),
          panel.withValues(alpha: 0),
        ],
      ).createShader(rect);

    canvas.save();
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.rotate(-0.22);
    canvas.translate(-rect.center.dx, -rect.center.dy);
    canvas.drawRect(rect, paint);
    canvas.restore();
  }

  void _paintBottomWaves(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final path = Path();
      final baseline = size.height * (0.72 + i * 0.07);
      final amplitude = size.height * (0.018 + i * 0.004);
      final phase = progress * math.pi * 2 + i * 0.8;

      path.moveTo(0, baseline);
      for (var x = 0.0; x <= size.width; x += 18) {
        final y = baseline +
            math.sin((x / size.width * math.pi * 2.2) + phase) * amplitude;
        path.lineTo(x, y);
      }

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = (i == 1 ? secondary : panel).withValues(
          alpha: 0.26 - i * 0.05,
        );

      canvas.drawPath(path, paint);
    }
  }

  void _paintBreathingNodes(Canvas canvas, Size size) {
    final points = <Offset>[
      Offset(size.width * 0.20, size.height * 0.30),
      Offset(size.width * 0.28, size.height * 0.60),
      Offset(size.width * 0.40, size.height * 0.66),
      Offset(size.width * 0.86, size.height * 0.74),
    ];
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = border.withValues(alpha: 0.28);

    for (var i = 0; i < points.length - 1; i++) {
      canvas.drawLine(points[i], points[i + 1], linePaint);
    }

    for (var i = 0; i < points.length; i++) {
      final pulse = (math.sin(progress * math.pi * 2 + i) + 1) / 2;
      final radius = 3.0 + pulse * 2.4;
      final glowPaint = Paint()
        ..color = primary.withValues(alpha: 0.08 + pulse * 0.08);
      final dotPaint = Paint()..color = panel.withValues(alpha: 0.92);

      canvas.drawCircle(points[i], radius + 5, glowPaint);
      canvas.drawCircle(points[i], radius, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LoginAmbientPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary ||
        oldDelegate.border != border ||
        oldDelegate.panel != panel;
  }
}
