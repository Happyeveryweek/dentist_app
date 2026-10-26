import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../theme/app_theme.dart';
import 'default_avatar_icon.dart';

/// 欢迎区域：蓝渐变问候卡 + 今日预约 inset
class WelcomeSection extends StatelessWidget {
  final String currentUserName;
  final Uint8List? currentUserAvatar;
  final int todayAppointmentsCount;
  final int totalAppointmentsCount;
  final Animation<double> fadeAnimation;

  const WelcomeSection({
    super.key,
    required this.currentUserName,
    this.currentUserAvatar,
    required this.todayAppointmentsCount,
    required this.totalAppointmentsCount,
    required this.fadeAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final currentUserAvatar = this.currentUserAvatar;
    final now = DateTime.now();
    final hour = now.hour;
    late final String greeting;
    late final IconData greetingIcon;
    if (hour < 12) {
      greeting = '早上好';
      greetingIcon = Icons.wb_sunny_rounded;
    } else if (hour < 18) {
      greeting = '下午好';
      greetingIcon = Icons.wb_sunny_outlined;
    } else {
      greeting = '晚上好';
      greetingIcon = Icons.nightlight_round;
    }

    final namePart = currentUserName.isNotEmpty ? '，$currentUserName' : '';
    final ratio =
        totalAppointmentsCount > 0
            ? (todayAppointmentsCount / totalAppointmentsCount).clamp(0.0, 1.0)
            : 0.0;
    final percentLabel =
        totalAppointmentsCount > 0 ? '${(ratio * 100).round()}%' : '—';

    return FadeTransition(
      opacity: fadeAnimation,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            colors: [Color(0xFF1A73E8), Color(0xFF3B82F6), Color(0xFF60A5FA)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1A73E8).withValues(alpha: 0.28),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              Positioned(
                right: -18,
                bottom: -28,
                child: Transform.rotate(
                  angle: -0.32,
                  child: Icon(
                    Icons.medical_services_rounded,
                    size: 118,
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    greetingIcon,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '$greeting$namePart',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                DateFormat('MM月dd日 EEEE', 'zh_CN').format(now),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 52,
                          height: 52,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.45),
                              width: 2,
                            ),
                          ),
                          child: ClipOval(
                            child:
                                currentUserAvatar != null &&
                                        currentUserAvatar.isNotEmpty
                                    ? Image.memory(
                                      currentUserAvatar,
                                      fit: BoxFit.cover,
                                      errorBuilder:
                                          (_, __, ___) => const ColoredBox(
                                            color: Colors.white24,
                                            child: DefaultAvatarIcon(),
                                          ),
                                    )
                                    : const ColoredBox(
                                      color: Colors.white24,
                                      child: DefaultAvatarIcon(),
                                    ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F1FF),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: const Icon(
                              Icons.calendar_month_rounded,
                              color: AppTheme.pageDashboard,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '今日预约',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.secondaryText,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '$todayAppointmentsCount 个',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.primaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _MiniProgressRing(
                            progress: ratio,
                            label: percentLabel,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniProgressRing extends StatelessWidget {
  final double progress;
  final String label;

  const _MiniProgressRing({required this.progress, required this.label});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: 40,
      child: CustomPaint(
        painter: _RingPainter(progress: progress),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppTheme.pageDashboard,
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;

  _RingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final bg =
        Paint()
          ..color = const Color(0xFFE5EAF2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round;
    final fg =
        Paint()
          ..color = AppTheme.pageDashboard
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius - 2, bg);
    final sweep = (progress.clamp(0.0, 1.0)) * 2 * math.pi;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 2),
      -math.pi / 2,
      sweep,
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
