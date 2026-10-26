import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

import '../../../models/appointment.dart';
import '../../../models/appointment_status.dart';
import '../../../widgets/dental_icons.dart';

class PatientAppointmentsEmptyState extends StatelessWidget {
  final VoidCallback onAdd;

  const PatientAppointmentsEmptyState({
    Key? key,
    required this.onAdd,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AppointmentsToolbar(
            appointmentCount: 0,
            completedCount: 0,
            scheduledCount: 0,
            onAdd: onAdd,
          ),
          const SizedBox(height: 12),
          Expanded(
            child: CustomPaint(
              painter: _DashedRRectPainter(
                color: tokens.border,
                radius: 16,
              ),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
                decoration: BoxDecoration(
                  color: tokens.cardBackground,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          color: tokens.primaryAccent.withValues(alpha: 0.10),
                        ),
                        child: Icon(
                          Icons.calendar_today_outlined,
                          size: 32,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '暂无预约记录',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: context.colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Text(
                          '点击右上角「添加预约」为该患者安排就诊时间',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: tokens.textMuted,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AddAppointmentButton(onPressed: onAdd),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PatientAppointmentsListSection extends StatelessWidget {
  final List<Appointment> appointments;
  final String Function(String?) treatmentTypeTextOf;
  final bool Function(Appointment) canEditOf;
  final bool Function(Appointment) canDeleteOf;
  final void Function(Appointment) onView;
  final void Function(Appointment) onEdit;
  final void Function(Appointment) onDelete;
  final VoidCallback onEditDenied;
  final VoidCallback onDeleteDenied;
  final VoidCallback onAdd;

  const PatientAppointmentsListSection({
    Key? key,
    required this.appointments,
    required this.treatmentTypeTextOf,
    required this.canEditOf,
    required this.canDeleteOf,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onEditDenied,
    required this.onDeleteDenied,
    required this.onAdd,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final completedCount = appointments
        .where((a) =>
            AppointmentStatus.tryParse(a.status) == AppointmentStatus.completed)
        .length;
    final scheduledCount = appointments
        .where((a) =>
            AppointmentStatus.tryParse(a.status) == AppointmentStatus.scheduled)
        .length;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          sliver: SliverToBoxAdapter(
            child: _AppointmentsToolbar(
              appointmentCount: appointments.length,
              completedCount: completedCount,
              scheduledCount: scheduledCount,
              onAdd: onAdd,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final appointment = appointments[index];
                return PatientAppointmentCard(
                  appointment: appointment,
                  treatmentTypeText:
                      treatmentTypeTextOf(appointment.treatmentType),
                  canEdit: canEditOf(appointment),
                  canDelete: canDeleteOf(appointment),
                  onView: () => onView(appointment),
                  onEdit: () => onEdit(appointment),
                  onDelete: () => onDelete(appointment),
                  onEditDenied: onEditDenied,
                  onDeleteDenied: onDeleteDenied,
                );
              },
              childCount: appointments.length,
            ),
          ),
        ),
      ],
    );
  }
}

class PatientAppointmentCard extends StatelessWidget {
  final Appointment appointment;
  final String treatmentTypeText;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onEditDenied;
  final VoidCallback onDeleteDenied;

  const PatientAppointmentCard({
    Key? key,
    required this.appointment,
    required this.treatmentTypeText,
    required this.canEdit,
    required this.canDelete,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onEditDenied,
    required this.onDeleteDenied,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final status = AppointmentStatus.tryParse(appointment.status);
    final statusColor = _statusColor(tokens, status);
    final notes = appointment.notes;
    final treatmentType = appointment.treatmentType;
    final headGradient = _headGradient(tokens, status);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onView,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: headGradient,
                  border: Border(
                    bottom: BorderSide(color: tokens.divider),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: statusColor.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        status == AppointmentStatus.completed
                            ? Icons.event_available_outlined
                            : Icons.event_outlined,
                        color: statusColor,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DateFormat('yyyy-MM-dd HH:mm')
                                .format(appointment.appointmentDate),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                              color: context.colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(
                                Icons.schedule,
                                size: 13,
                                color: tokens.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _subtitleFor(appointment),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: tokens.textMuted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatusPill(
                      label: appointment.statusDisplay,
                      color: statusColor,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (treatmentType != null && treatmentType.isNotEmpty) ...[
                      Container(
                        decoration: BoxDecoration(
                          color: tokens.inputBackground,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: tokens.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.08),
                              child: Row(
                                children: [
                                  Icon(
                                    DentalIcons.tooth,
                                    size: 15,
                                    color: tokens.primaryAccent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '牙位信息',
                                    style: TextStyle(
                                      color: tokens.primaryAccent,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              child: Text(
                                treatmentTypeText,
                                style: TextStyle(
                                  color: context.colors.onSurface,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 13,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (notes != null && notes.isNotEmpty) ...[
                      if (treatmentType != null && treatmentType.isNotEmpty)
                        const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: tokens.mutedBackground,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.sticky_note_2_outlined,
                              size: 14,
                              color: tokens.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '备注：$notes',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: tokens.textMuted,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _ActionPill(
                      icon: Icons.visibility_outlined,
                      label: '查看',
                      foreground: tokens.primaryAccent,
                      background: tokens.primaryAccent.withValues(alpha: 0.08),
                      border: tokens.primaryAccent.withValues(alpha: 0.28),
                      onTap: onView,
                    ),
                    const SizedBox(width: 8),
                    canEdit
                        ? _ActionPill(
                            icon: Icons.edit_outlined,
                            label: '编辑',
                            foreground: tokens.warning,
                            background: tokens.warning.withValues(alpha: 0.08),
                            border: tokens.warning.withValues(alpha: 0.28),
                            onTap: onEdit,
                          )
                        : _ActionPill(
                            icon: Icons.lock_outline,
                            label: '权限不足',
                            foreground: tokens.textMuted,
                            background:
                                tokens.textMuted.withValues(alpha: 0.06),
                            border: tokens.border,
                            onTap: onEditDenied,
                          ),
                    const SizedBox(width: 8),
                    canDelete
                        ? _ActionPill(
                            icon: Icons.delete_outline,
                            label: '删除',
                            foreground: tokens.error,
                            background: tokens.error.withValues(alpha: 0.07),
                            border: tokens.error.withValues(alpha: 0.24),
                            onTap: onDelete,
                          )
                        : _ActionPill(
                            icon: Icons.lock_outline,
                            label: '权限不足',
                            foreground: tokens.textMuted,
                            background:
                                tokens.textMuted.withValues(alpha: 0.06),
                            border: tokens.border,
                            onTap: onDeleteDenied,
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

  static String _subtitleFor(Appointment appointment) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final date = appointment.appointmentDate;
    final weekday = weekdays[date.weekday - 1];
    final period = date.hour < 12
        ? '上午'
        : date.hour < 18
            ? '下午'
            : '晚上';
    return '$weekday$period';
  }

  static Color _statusColor(AppThemeTokens tokens, AppointmentStatus? status) {
    switch (status) {
      case AppointmentStatus.completed:
        return tokens.success;
      case AppointmentStatus.cancelled:
        return tokens.error;
      case AppointmentStatus.missed:
        return tokens.warning;
      case AppointmentStatus.scheduled:
      default:
        return tokens.info;
    }
  }

  static LinearGradient _headGradient(
      AppThemeTokens tokens, AppointmentStatus? status) {
    final Color accent;
    switch (status) {
      case AppointmentStatus.completed:
        accent = tokens.success;
        break;
      case AppointmentStatus.cancelled:
        accent = tokens.error;
        break;
      case AppointmentStatus.missed:
        accent = tokens.warning;
        break;
      case AppointmentStatus.scheduled:
      default:
        accent = tokens.primaryAccent;
        break;
    }
    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        accent.withValues(alpha: 0.10),
        accent.withValues(alpha: 0.03),
        tokens.cardBackground,
      ],
      stops: const [0.0, 0.5, 1.0],
    );
  }
}

class _AppointmentsToolbar extends StatelessWidget {
  final int appointmentCount;
  final int completedCount;
  final int scheduledCount;
  final VoidCallback onAdd;

  const _AppointmentsToolbar({
    required this.appointmentCount,
    required this.completedCount,
    required this.scheduledCount,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final sub = appointmentCount == 0
        ? '共 0 条预约'
        : '共 $appointmentCount 条预约 · $completedCount 已完成 / $scheduledCount 已预约';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.elevatedCardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
            ),
            child: const Icon(
              Icons.calendar_month_outlined,
              size: 16,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '预约记录',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          _AddAppointmentButton(onPressed: onAdd),
        ],
      ),
    );
  }
}

class _AddAppointmentButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _AddAppointmentButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        mouseCursor: SystemMouseCursors.click,
        child: Ink(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: tokens.primaryHeaderGradient,
            boxShadow: [
              BoxShadow(
                color: tokens.primaryAccent.withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 15, color: Colors.white),
              SizedBox(width: 6),
              Text(
                '添加预约',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusPill({
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;
  final Color border;
  final VoidCallback onTap;

  const _ActionPill({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
    required this.border,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        mouseCursor: SystemMouseCursors.click,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: foreground),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedRRectPainter({
    required this.color,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      const dash = 5.0;
      const gap = 4.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
