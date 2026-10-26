import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
// import 'package:animated_text_kit/animated_text_kit.dart'; // 暂时注释掉
// import 'package:shimmer/shimmer.dart'; // 暂时注释掉

import '../features/dashboard/services/dashboard_treatment_formatter.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_backdrop.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_panel.dart';
import 'package:dentist_app_windows/widgets/brand/brand_dashboard_stat_card.dart';
import 'package:dentist_app_windows/widgets/brand/brand_appointment_empty.dart';
import '../features/dashboard/services/dashboard_data_service.dart';
import '../features/dashboard/helpers/dashboard_status_helper.dart';
import '../widgets/dental_icons.dart';
import '../widgets/hoverable_list_card.dart';
import '../providers/database_provider.dart';
import '../providers/appointment_provider.dart';
import '../providers/patient_provider.dart';
import '../providers/user_provider.dart';
import '../models/patient.dart';
import '../models/appointment.dart';
import '../providers/app_state.dart';
import '../screens/appointment_details_screen.dart';
import '../screens/patient_detail_screen.dart';
import '../utils/permission_utils.dart';
import '../widgets/success_toast.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'package:dentist_app_windows/theme/brand_skin.dart';
import 'package:dentist_app_windows/widgets/brand/dental_decor_painter.dart';
import 'package:dentist_app_windows/theme/medical_semantic_colors.dart';
import 'package:dentist_app_windows/utils/refresh_with_sync.dart';

class ModernDashboardScreen extends StatefulWidget {
  const ModernDashboardScreen({Key? key}) : super(key: key);

  @override
  State<ModernDashboardScreen> createState() => _ModernDashboardScreenState();
}

class _ModernDashboardScreenState extends State<ModernDashboardScreen>
    with TickerProviderStateMixin {
  int _patientCount = 0;
  int _appointmentCount = 0;
  int _completedAppointments = 0;
  int _upcomingAppointments = 0;
  int _todayAppointmentCount = 0;
  List<Appointment> _todayAppointments = [];
  List<Patient> _recentPatients = [];
  bool _isLoading = true;
  bool _isRefreshingData = false;
  bool _hasLoadedOnce = false;
  String _currentUserName = '';
  Uint8List? _currentUserAvatar;

  late AnimationController _animationController;
  late AnimationController _pulseController;
  late Animation<double> _slideAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<double> _pulseAnimation;
  late DashboardDataService _dashboardDataService;
  late AppointmentProvider _appointmentProvider;

  @override
  void initState() {
    super.initState();

    // 初始化动画控制器
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _slideAnimation = Tween<double>(
      begin: 50.0,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    ));

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    ));

    _pulseAnimation = Tween<double>(
      begin: 0.95,
      end: 1.05,
    ).animate(CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    ));

    _animationController.forward();

    // 初始化仪表盘数据服务
    final patientProvider =
        Provider.of<PatientProvider>(context, listen: false);
    final appointmentProvider =
        Provider.of<AppointmentProvider>(context, listen: false);
    final databaseProvider =
        Provider.of<DatabaseProvider>(context, listen: false);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    _dashboardDataService = DashboardDataService(
      patientProvider: patientProvider,
      appointmentProvider: appointmentProvider,
      databaseProvider: databaseProvider,
      userProvider: userProvider,
    );
    _appointmentProvider = appointmentProvider;
    _appointmentProvider.addListener(_handleAppointmentProviderChanged);

    _loadData();
  }

  @override
  void dispose() {
    _appointmentProvider.removeListener(_handleAppointmentProviderChanged);
    _animationController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _handleAppointmentProviderChanged() {
    if (!mounted || _isRefreshingData) {
      return;
    }

    _loadData();
  }

  Future<void> _loadData() async {
    if (_isRefreshingData) {
      return;
    }

    _isRefreshingData = true;
    if (mounted && !_hasLoadedOnce) {
      setState(() => _isLoading = true);
    }

    try {
      final data = await _dashboardDataService.loadData();

      if (!mounted) return;

      setState(() {
        _patientCount = data.patientCount;
        _appointmentCount = data.appointmentCount;
        _completedAppointments = data.completedAppointments;
        _upcomingAppointments = data.upcomingAppointments;
        _todayAppointmentCount = data.todayAppointmentsCount;
        _todayAppointments = data.todayAppointments;
        _recentPatients = data.recentPatients;
        _currentUserName = data.currentUserName;
        _currentUserAvatar = data.currentUserAvatar;
        _isLoading = false;
        _hasLoadedOnce = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('加载数据失败: $e'),
              backgroundColor: context.tokens.error),
        );
      }
    } finally {
      _isRefreshingData = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.tokens.pageBackground,
      body: _isLoading
          ? _buildLoadingView()
          : BrandDashboardBackdrop(
              child: _buildDashboardContent(),
            ),
    );
  }

  Widget _buildLoadingView() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.tokens.cardBackground,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: context.tokens.shadow,
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ScaleTransition(
              scale: _pulseAnimation,
              child: Icon(
                DentalIcons.tooth,
                size: 64,
                color: context.tokens.primaryAccent,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            '正在加载数据...',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: context.tokens.primaryAccent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardContent() {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(24.0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _buildWelcomeCard(),
              const SizedBox(height: 24),
              _buildStatsGrid(),
              const SizedBox(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: SizedBox(
                      height: 500,
                      child: _buildTodaySection(),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 500,
                      child: _buildRecentPatientsSection(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ]),
          ),
        ),
      ],
    );
  }

  /// 按当前时间返回问候语。
  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return '上午好';
    if (hour < 18) return '下午好';
    return '晚上好';
  }

  List<Widget> _buildTodaySummaryChips() => [
        _buildTodaySummaryChip(
          label: '已预约',
          value: dataTodayScheduledAppointments,
          color: context.tokens.info,
        ),
        _buildTodaySummaryChip(
          label: '已完成',
          value: dataTodayCompletedAppointments,
          color: context.tokens.success,
        ),
        _buildTodaySummaryChip(
          label: '未完成',
          value: dataTodayUnfinishedAppointments,
          color: context.tokens.warning,
        ),
        _buildTodaySummaryChip(
          label: '合计',
          value: _todayAppointmentCount,
          color: context.tokens.primaryAccent,
        ),
      ];

  Widget _buildWelcomeCard() {
    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, child) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final tokens = context.tokens;
            final isCompact = constraints.maxWidth < 980;
            final showChips = constraints.maxWidth >= 760;
            final bannerHeight =
                (constraints.maxWidth / 7.2).clamp(140.0, 214.0).toDouble();
            final pending = dataTodayScheduledAppointments;
            final name = _currentUserName.isEmpty ? '' : '，$_currentUserName';

            return Transform.translate(
              offset: Offset(0, _slideAnimation.value),
              child: Opacity(
                opacity: _fadeAnimation.value,
                child: Container(
                  key: const ValueKey('dashboard-welcome-banner'),
                  height: bannerHeight,
                  padding:
                      EdgeInsets.symmetric(horizontal: isCompact ? 24 : 32),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color.alphaBlend(
                            BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .orbB
                                .withValues(alpha: 0.18),
                            Color.alphaBlend(
                                tokens.primaryAccent.withValues(alpha: 0.07),
                                tokens.cardBackground)),
                        Color.alphaBlend(
                            BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .orbA
                                .withValues(alpha: 0.10),
                            tokens.cardBackground),
                        tokens.cardBackground,
                      ],
                      stops: const [0, 0.55, 1],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: tokens.primaryAccent.withValues(alpha: 0.12)),
                    boxShadow: tokens.cardShadow,
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Builder(
                            builder: (context) {
                              final palette = BrandSkinPalette.fromTokens(
                                  context.tokens,
                                  textPrimary:
                                      Theme.of(context).colorScheme.onSurface);
                              return CustomPaint(
                                key: const ValueKey('dashboard-banner-decor'),
                                painter: DentalDecorPainter(
                                  palette: palette,
                                  density: DentalDecorDensity.banner,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      Positioned.fill(
                          child: Row(
                        children: [
                          _buildWelcomeAvatar(size: isCompact ? 56 : 64),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$_greeting$name',
                                  key: const ValueKey('dashboard-greeting'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isCompact ? 20 : 22,
                                    fontWeight: FontWeight.bold,
                                    color: tokens.primaryAccent,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  pending > 0
                                      ? '今天有 $pending 个预约等待处理，祝您今天心情愉快！'
                                      : '今天暂无待处理预约，祝您今天心情愉快！',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: context.colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (showChips) ...[
                            const SizedBox(width: 16),
                            Text('今日',
                                style: TextStyle(
                                    fontSize: 13, color: tokens.textMuted)),
                            const SizedBox(width: 8),
                            Row(
                              key: const ValueKey('dashboard-today-chips'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final chip
                                    in _buildTodaySummaryChips()) ...[
                                  const SizedBox(width: 8),
                                  chip,
                                ],
                              ],
                            ),
                          ],
                          const SizedBox(width: 16),
                          Tooltip(
                            message: '刷新数据',
                            child: OutlinedButton(
                              key: const ValueKey('dashboard-refresh'),
                              onPressed: () =>
                                  refreshWithSync(context, _loadData),
                              style: OutlinedButton.styleFrom(
                                shape: const CircleBorder(),
                                padding: const EdgeInsets.all(10),
                                minimumSize: const Size(40, 40),
                                side: BorderSide(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.25)),
                                backgroundColor: tokens.cardBackground,
                              ),
                              child: Icon(Icons.refresh_rounded,
                                  size: 20, color: tokens.primaryAccent),
                            ),
                          ),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWelcomeAvatar({required double size}) {
    final avatar = _currentUserAvatar;

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: context.tokens.cardBackground,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(
          color: context.tokens.primaryAccent.withValues(alpha: 0.18),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.25),
        child: avatar != null && avatar.isNotEmpty
            ? Image.memory(
                avatar,
                key: const ValueKey('dashboard-avatar-image'),
                fit: BoxFit.cover,
                alignment: Alignment.center,
                errorBuilder: (context, error, stackTrace) {
                  return _buildWelcomeAvatarFallback();
                },
              )
            : _buildWelcomeAvatarFallback(),
      ),
    );
  }

  Widget _buildWelcomeAvatarFallback() {
    return Container(
      key: const ValueKey('dashboard-avatar-fallback'),
      color: context.tokens.cardBackground,
      padding: const EdgeInsets.all(6),
      child: Image.asset(
        'assets/images/sidebar_tooth_logo.png',
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => Icon(
          DentalIcons.tooth,
          color: context.tokens.primaryAccent,
          size: 32,
        ),
      ),
    );
  }

  Widget _buildStatsGrid() {
    final palette = BrandSkinPalette.fromTokens(context.tokens,
        textPrimary: Theme.of(context).colorScheme.onSurface);
    final btn = palette.buttonColors;
    final c0 = btn.length >= 2 ? btn : [palette.decorAlt, palette.decor];
    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _slideAnimation.value * 0.8),
          child: Opacity(
            opacity: _fadeAnimation.value,
            child: Row(
              children: [
                Expanded(
                  child: BrandDashboardStatCard(
                    key: const ValueKey('dashboard-stat-patients'),
                    title: '总患者数',
                    value: _patientCount.toString(),
                    icon: DentalIcons.hospitalUser,
                    iconColors: c0,
                    motif: BrandStatMotif.tooth,
                    onTap: PermissionUtils.hasModulePermission(
                            context, 'patients')
                        ? () {
                            final appState =
                                Provider.of<AppState>(context, listen: false);
                            appState.activePageIndex = 1;
                          }
                        : () {
                            PermissionUtils.showPermissionDeniedDialog(
                              context,
                              message: '您没有访问患者管理的权限。',
                            );
                          },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: BrandDashboardStatCard(
                    key: const ValueKey('dashboard-stat-appointments'),
                    title: '总预约数',
                    value: _appointmentCount.toString(),
                    icon: DentalIcons.calendarCheck,
                    iconColors: [
                      palette.decorAlt,
                      Color.lerp(palette.decorAlt, palette.decor, 0.55)!,
                    ],
                    motif: BrandStatMotif.mirror,
                    onTap: PermissionUtils.hasModulePermission(
                            context, 'appointments')
                        ? () {
                            final appState =
                                Provider.of<AppState>(context, listen: false);
                            appState.activePageIndex = 2;
                          }
                        : () {
                            PermissionUtils.showPermissionDeniedDialog(
                              context,
                              message: '您没有访问预约管理的权限。',
                            );
                          },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: BrandDashboardStatCard(
                    key: const ValueKey('dashboard-stat-completed'),
                    title: '已完成',
                    value: _completedAppointments.toString(),
                    icon: DentalIcons.completed,
                    iconColors: [
                      Color.lerp(palette.decor, context.tokens.success, 0.35)!,
                      context.tokens.success,
                    ],
                    motif: BrandStatMotif.brush,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: BrandDashboardStatCard(
                    key: const ValueKey('dashboard-stat-upcoming'),
                    title: '即将到来',
                    value: _upcomingAppointments.toString(),
                    icon: DentalIcons.pending,
                    iconColors: [
                      palette.decor,
                      Color.lerp(palette.decor, context.tokens.info, 0.4)!,
                    ],
                    motif: BrandStatMotif.explorer,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTodaySection() {
    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _slideAnimation.value * 0.6),
          child: Opacity(
            opacity: _fadeAnimation.value,
            child: BrandDashboardPanel(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .decor
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            DentalIcons.calendarCheck,
                            color: BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .decor,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '今日预约',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .heroTitle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: BrandSkinPalette.fromTokens(context.tokens,
                            textPrimary:
                                Theme.of(context).colorScheme.onSurface)
                        .cardBorder,
                  ),
                  Expanded(
                    child: _todayAppointments.isEmpty
                        ? const BrandAppointmentEmpty()
                        : SingleChildScrollView(
                            child: ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(16),
                              itemCount: _todayAppointments.length,
                              separatorBuilder: (context, index) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                return _buildTodayAppointmentCard(
                                    _todayAppointments[index]);
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  int get dataTodayScheduledAppointments {
    return _todayAppointments
        .where((appointment) =>
            DashboardStatusHelper.isScheduled(appointment.status))
        .length;
  }

  int get dataTodayCompletedAppointments {
    return _todayAppointments
        .where((appointment) =>
            DashboardStatusHelper.isCompleted(appointment.status))
        .length;
  }

  int get dataTodayUnfinishedAppointments {
    return _todayAppointments
        .where((appointment) =>
            DashboardStatusHelper.isUnfinished(appointment.status))
        .length;
  }

  Widget _buildTodaySummaryChip({
    required String label,
    required int value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Text(
        '$label $value',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildTodayAppointmentCard(Appointment appointment) {
    final time = DateFormat('HH:mm').format(appointment.appointmentDate);
    final statusColor =
        DashboardStatusHelper.getStatusColor(context, appointment.status);
    final gender = appointment.patient?.gender ?? '';

    return HoverableListCard(
      onTap: PermissionUtils.hasModulePermission(context, 'appointments')
          ? () {
              final appointmentId = appointment.id;
              if (appointmentId == null) {
                AppToastManager.showError(context, message: '预约 ID 为空');
                return;
              }
              showAppointmentDetailsDialog(
                context: context,
                appointmentId: appointmentId,
              );
            }
          : () {
              PermissionUtils.showPermissionDeniedDialog(
                context,
                message: '您没有查看预约详情的权限。',
              );
            },
      background: context.tokens.pageBackground,
      padding: const EdgeInsets.all(16),
      borderRadius: 12,
      showShadow: false,
      margin: EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  time.split(':')[0],
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
                Text(
                  time.split(':')[1],
                  style: TextStyle(
                    fontSize: 14,
                    color: statusColor.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      DentalIcons.getGenderIcon(gender),
                      size: 16,
                      color: gender == '女'
                          ? MedicalSemanticColors.femaleGender
                          : MedicalSemanticColors.maleGender,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      appointment.patient?.name ?? '未知患者',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  DashboardTreatmentFormatter.formatTreatmentType(
                      appointment.treatmentType),
                  style: TextStyle(
                    color: context.tokens.textMuted,
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              appointment.statusDisplay,
              style: TextStyle(
                color: statusColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentPatientsSection() {
    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _slideAnimation.value * 0.4),
          child: Opacity(
            opacity: _fadeAnimation.value,
            child: BrandDashboardPanel(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .decorAlt
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            DentalIcons.hospitalUser,
                            color: BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .decorAlt,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '最近患者',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: BrandSkinPalette.fromTokens(context.tokens,
                                    textPrimary:
                                        Theme.of(context).colorScheme.onSurface)
                                .heroTitle,
                          ),
                        ),
                        const Spacer(),
                        PermissionWrapper(
                          requiredModule: 'patients',
                          fallback: Icon(Icons.lock,
                              size: 18,
                              color: BrandSkinPalette.fromTokens(context.tokens,
                                      textPrimary: Theme.of(context)
                                          .colorScheme
                                          .onSurface)
                                  .heroMuted),
                          child: TextButton.icon(
                            onPressed: () {
                              final appState =
                                  Provider.of<AppState>(context, listen: false);
                              appState.activePageIndex = 1;
                            },
                            icon: const Icon(Icons.arrow_forward_rounded,
                                size: 16),
                            label: const Text('查看全部'),
                            style: TextButton.styleFrom(
                              foregroundColor: BrandSkinPalette.fromTokens(
                                      context.tokens,
                                      textPrimary: Theme.of(context)
                                          .colorScheme
                                          .onSurface)
                                  .accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: BrandSkinPalette.fromTokens(context.tokens,
                            textPrimary:
                                Theme.of(context).colorScheme.onSurface)
                        .cardBorder,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      child: _recentPatients.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(48),
                              child: Center(
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: context.tokens.pageBackground,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        DentalIcons.hospitalUser,
                                        size: 48,
                                        color: context.tokens.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    Text(
                                      '暂无患者记录',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: context.colors.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '开始添加您的第一位患者',
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: context.tokens.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(16),
                              itemCount: _recentPatients.length,
                              separatorBuilder: (context, index) => Divider(
                                color: context.tokens.divider,
                                height: 24,
                              ),
                              itemBuilder: (context, index) {
                                return _buildPatientListTile(
                                    _recentPatients[index]);
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPatientListTile(Patient patient) {
    final genderColor = patient.gender == '女'
        ? MedicalSemanticColors.femaleGender
        : MedicalSemanticColors.maleGender;

    final mainPhone = patient.mainPhone;
    final displayPhone = mainPhone.isEmpty ? '未设置' : mainPhone;

    return HoverableListCard(
      onTap: PermissionUtils.hasModulePermission(context, 'patients')
          ? () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => PatientDetailScreen(patient: patient),
                ),
              );
            }
          : () {
              PermissionUtils.showPermissionDeniedDialog(
                context,
                message: '您没有查看患者详情的权限。',
              );
            },
      padding: const EdgeInsets.symmetric(vertical: 8),
      borderRadius: 8,
      showShadow: false,
      margin: EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  genderColor.withValues(alpha: 0.85),
                  genderColor.withValues(alpha: 0.55),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Text(
              patient.name.isNotEmpty ? patient.name.substring(0, 1) : '患',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    // 病历号
                    if (patient.medicalRecordNumber != null) ...[
                      Icon(
                        Icons.badge,
                        size: 12,
                        color: context.tokens.primaryAccent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${patient.medicalRecordNumber}',
                        style: TextStyle(
                          color: context.tokens.primaryAccent,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],

                    // 电话
                    Icon(
                      Icons.phone,
                      size: 12,
                      color: context.tokens.success,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        displayPhone,
                        style: TextStyle(
                          color: context.tokens.success,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),

                // 地址（如果有）
                Builder(builder: (context) {
                  final address = patient.address;
                  if (address == null || address.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Column(
                    children: [
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on,
                            size: 12,
                            color: context.tokens.warning,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              address,
                              style: TextStyle(
                                color: context.tokens.warning,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                }),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                DateFormat('MM/dd').format(patient.updatedAt),
                style: TextStyle(
                  color: context.tokens.textMuted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: context.tokens.textMuted,
                size: 20,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 欢迎横幅的静态牙科装饰：线描牙齿、牙刷、牙膏与小气泡，低透明度主题色。
class DentalBannerDecorPainter extends CustomPainter {
  const DentalBannerDecorPainter({
    required this.primary,
    required this.secondary,
  });

  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final h = size.height;
    final stroke = (h * 0.014).clamp(1.2, 2.6).toDouble();
    Paint line(Color color, double alpha) => Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Paint fill(Color color, double alpha) =>
        Paint()..color = color.withValues(alpha: alpha);

    // 牙齿（中右侧，略大）
    _tooth(canvas, Offset(size.width * 0.44, h * 0.52), h * 0.62,
        line(primary, 0.16), fill(primary, 0.05));
    // 小牙齿（右下）
    _tooth(canvas, Offset(size.width * 0.62, h * 0.78), h * 0.26,
        line(secondary, 0.14), fill(secondary, 0.04));
    // 牙刷
    _toothbrush(canvas, Offset(size.width * 0.535, h * 0.5), h * 0.7,
        line(primary, 0.15), fill(primary, 0.06));
    // 牙膏
    _toothpaste(canvas, Offset(size.width * 0.36, h * 0.74), h * 0.42,
        line(secondary, 0.15), fill(secondary, 0.06));
    // 气泡与闪光
    for (final b in const [
      [0.40, 0.18, 0.045],
      [0.50, 0.14, 0.03],
      [0.58, 0.26, 0.05],
      [0.66, 0.16, 0.028],
      [0.33, 0.30, 0.025],
    ]) {
      canvas.drawCircle(
          Offset(size.width * b[0], h * b[1]), h * b[2], line(primary, 0.12));
    }
    _sparkle(canvas, Offset(size.width * 0.495, h * 0.22), h * 0.07,
        fill(secondary, 0.18));
    _sparkle(canvas, Offset(size.width * 0.70, h * 0.62), h * 0.05,
        fill(primary, 0.14));
    _sparkle(canvas, Offset(size.width * 0.31, h * 0.56), h * 0.045,
        fill(primary, 0.12));
  }

  void _tooth(Canvas canvas, Offset c, double s, Paint stroke, Paint fill) {
    final w = s * 0.86;
    final top = c.dy - s / 2;
    final l = c.dx - w / 2;
    final path = Path()
      ..moveTo(c.dx, top + s * 0.12)
      ..cubicTo(c.dx - w * 0.18, top, l, top, l, top + s * 0.28)
      ..cubicTo(l, top + s * 0.5, l + w * 0.12, top + s * 0.58, l + w * 0.17,
          top + s * 0.98)
      ..cubicTo(l + w * 0.22, top + s * 1.04, l + w * 0.34, top + s * 1.0,
          l + w * 0.38, top + s * 0.72)
      ..quadraticBezierTo(c.dx, top + s * 0.6, l + w * 0.62, top + s * 0.72)
      ..cubicTo(l + w * 0.66, top + s * 1.0, l + w * 0.78, top + s * 1.04,
          l + w * 0.83, top + s * 0.98)
      ..cubicTo(l + w * 0.88, top + s * 0.58, l + w, top + s * 0.5, l + w,
          top + s * 0.28)
      ..cubicTo(l + w, top, c.dx + w * 0.18, top, c.dx, top + s * 0.12)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
    canvas.drawArc(
        Rect.fromCenter(
            center: Offset(l + w * 0.32, top + s * 0.3),
            width: w * 0.24,
            height: s * 0.2),
        math.pi * 1.05,
        math.pi * 0.5,
        false,
        stroke);
  }

  void _toothbrush(
      Canvas canvas, Offset c, double len, Paint stroke, Paint fill) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-math.pi / 5);
    final handle = RRect.fromRectAndRadius(
        Rect.fromLTWH(-len / 2, -len * 0.035, len * 0.72, len * 0.07),
        Radius.circular(len * 0.035));
    canvas.drawRRect(handle, fill);
    canvas.drawRRect(handle, stroke);
    final head = RRect.fromRectAndRadius(
        Rect.fromLTWH(len * 0.24, -len * 0.04, len * 0.26, len * 0.08),
        Radius.circular(len * 0.03));
    canvas.drawRRect(head, stroke);
    for (var i = 0; i < 6; i++) {
      final x = len * 0.27 + i * len * 0.04;
      canvas.drawLine(Offset(x, -len * 0.04), Offset(x, -len * 0.13), stroke);
    }
    canvas.restore();
  }

  void _toothpaste(
      Canvas canvas, Offset c, double len, Paint stroke, Paint fill) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(math.pi / 12);
    final w = len * 0.34;
    final body = Path()
      ..moveTo(-len / 2, -w / 2)
      ..lineTo(len * 0.3, -w * 0.32)
      ..lineTo(len * 0.3, w * 0.32)
      ..lineTo(-len / 2, w / 2)
      ..close();
    canvas.drawPath(body, fill);
    canvas.drawPath(body, stroke);
    canvas.drawLine(
        Offset(-len * 0.44, -w / 2), Offset(-len * 0.44, w / 2), stroke);
    final cap = RRect.fromRectAndRadius(
        Rect.fromLTWH(len * 0.3, -w * 0.22, len * 0.16, w * 0.44),
        Radius.circular(w * 0.08));
    canvas.drawRRect(cap, stroke);
    canvas.restore();
  }

  void _sparkle(Canvas canvas, Offset c, double r, Paint fill) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, fill);
  }

  @override
  bool shouldRepaint(DentalBannerDecorPainter oldDelegate) =>
      oldDelegate.primary != primary || oldDelegate.secondary != secondary;
}
