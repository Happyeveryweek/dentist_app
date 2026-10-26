import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

import '../../../models/patient_medical_record.dart';
import 'package:dentist_app_windows/utils/refresh_with_sync.dart';

class PatientMedicalRecordsEmptyState extends StatelessWidget {
  final VoidCallback onAdd;

  const PatientMedicalRecordsEmptyState({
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
          _MedicalToolbar(
            recordCount: 0,
            onRefresh: null,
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
                          Icons.medical_services_outlined,
                          size: 32,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '暂无病历记录',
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
                          '为患者创建第一份病历记录',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: tokens.textMuted,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AddMedicalButton(onPressed: onAdd),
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

class PatientMedicalRecordsListSection extends StatelessWidget {
  final int recordCount;
  final List<Widget> recordCards;
  final VoidCallback onRefresh;
  final VoidCallback onAdd;

  const PatientMedicalRecordsListSection({
    Key? key,
    required this.recordCount,
    required this.recordCards,
    required this.onRefresh,
    required this.onAdd,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: _MedicalToolbar(
            recordCount: recordCount,
            onRefresh: onRefresh,
            onAdd: onAdd,
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: recordCards,
          ),
        ),
      ],
    );
  }
}

class PatientMedicalRecordCard extends StatelessWidget {
  final PatientMedicalRecord record;
  final bool canEdit;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onExport;

  const PatientMedicalRecordCard({
    Key? key,
    required this.record,
    required this.canEdit,
    required this.onView,
    required this.onEdit,
    required this.onExport,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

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
              _MedicalRecordCardHeader(record: record),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 560;
                    final complaint = record.chiefComplaint.isNotEmpty
                        ? _MedicalSummaryBlock(
                            icon: Icons.chat_bubble_outline_rounded,
                            title: '主诉',
                            text: record.chiefComplaint,
                            accent: tokens.primaryAccent,
                            headerBg:
                                tokens.primaryAccent.withValues(alpha: 0.08),
                          )
                        : null;
                    final diagnosis = record.diagnosis.isNotEmpty
                        ? _MedicalSummaryBlock(
                            icon: Icons.medical_information_outlined,
                            title: '诊断',
                            text: record.diagnosis,
                            accent: tokens.success,
                            headerBg: tokens.success.withValues(alpha: 0.08),
                          )
                        : null;

                    if (complaint == null && diagnosis == null) {
                      return const SizedBox.shrink();
                    }

                    if (narrow || complaint == null || diagnosis == null) {
                      return Column(
                        children: [
                          if (complaint != null) complaint,
                          if (complaint != null && diagnosis != null)
                            const SizedBox(height: 10),
                          if (diagnosis != null) diagnosis,
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: complaint),
                        const SizedBox(width: 10),
                        Expanded(child: diagnosis),
                      ],
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: Row(
                  children: [
                    _ActionPill(
                      icon: Icons.visibility_outlined,
                      label: '查看详情',
                      foreground: tokens.primaryAccent,
                      background: tokens.primaryAccent.withValues(alpha: 0.08),
                      border: tokens.primaryAccent.withValues(alpha: 0.28),
                      onTap: onView,
                    ),
                    const SizedBox(width: 8),
                    if (canEdit) ...[
                      _ActionPill(
                        icon: Icons.edit_outlined,
                        label: '编辑',
                        foreground: tokens.warning,
                        background: tokens.warning.withValues(alpha: 0.08),
                        border: tokens.warning.withValues(alpha: 0.28),
                        onTap: onEdit,
                      ),
                      const SizedBox(width: 8),
                    ],
                    _ActionPill(
                      icon: Icons.picture_as_pdf_outlined,
                      label: 'PDF',
                      foreground: tokens.warning,
                      background: tokens.warning.withValues(alpha: 0.08),
                      border: tokens.warning.withValues(alpha: 0.28),
                      onTap: onExport,
                    ),
                    const Spacer(),
                    Text(
                      '点击卡片亦可查看详情',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: tokens.textMuted,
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

class _MedicalToolbar extends StatelessWidget {
  final int recordCount;
  final VoidCallback? onRefresh;
  final VoidCallback onAdd;

  const _MedicalToolbar({
    required this.recordCount,
    required this.onRefresh,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final sub = '共 $recordCount 份病历';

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
              Icons.description_outlined,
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
                  '病历记录',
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
          if (onRefresh != null) ...[
            _RefreshIconButton(
              onPressed: () => refreshWithSync(context, onRefresh!),
              tooltip: '刷新病历数据',
            ),
            const SizedBox(width: 8),
          ],
          _AddMedicalButton(onPressed: onAdd),
        ],
      ),
    );
  }
}

class _AddMedicalButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _AddMedicalButton({required this.onPressed});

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
                '新建病历',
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

class _RefreshIconButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String tooltip;

  const _RefreshIconButton({
    required this.onPressed,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(10),
          mouseCursor: SystemMouseCursors.click,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: tokens.info.withValues(alpha: 0.10),
              border: Border.all(color: tokens.info.withValues(alpha: 0.28)),
            ),
            child: Icon(Icons.refresh_rounded, size: 16, color: tokens.info),
          ),
        ),
      ),
    );
  }
}

class _MedicalRecordCardHeader extends StatelessWidget {
  final PatientMedicalRecord record;

  const _MedicalRecordCardHeader({
    required this.record,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.10),
            tokens.secondaryAccent.withValues(alpha: 0.04),
            tokens.cardBackground,
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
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
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
              boxShadow: [
                BoxShadow(
                  color: tokens.primaryAccent.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.description_outlined,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '病历编号: ${record.recordNumber}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: context.colors.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (record.doctorName.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.person_outline,
                            size: 13,
                            color: tokens.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '医生: ${record.doctorName}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.textMuted,
                            ),
                          ),
                        ],
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.schedule,
                          size: 13,
                          color: tokens.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '创建于 ${DateFormat('MM-dd HH:mm').format(record.createdAt)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.elevatedCardBackground,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tokens.border),
            ),
            child: Text(
              DateFormat('yyyy-MM-dd').format(record.recordDate),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: context.colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MedicalSummaryBlock extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final Color accent;
  final Color headerBg;

  const _MedicalSummaryBlock({
    required this.icon,
    required this.title,
    required this.text,
    required this.accent,
    required this.headerBg,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Container(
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            color: headerBg,
            child: Row(
              children: [
                Icon(icon, size: 14, color: accent),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: context.colors.onSurface,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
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
