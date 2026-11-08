import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 患者统计专属视觉值，避免影响财务与采购统计。
class PatientStatsStyle {
  static const accent = AppTheme.pagePatient;
  static const soft = Color(0xFFE8F5F1);
  static const background = Color(0xFFF4F7F8);
  static const surface = Colors.white;
  static const border = Color(0xFFE8EEEB);
  static const ink = Color(0xFF243239);
  static const muted = Color(0xFF687A6F);
  static const male = Color(0xFF7398B8);
  static const female = Color(0xFFBE8BA0);
  static const age = Color(0xFFC49A61);
  static const unknown = Color(0xFFC4CFC8);
  static const visits = Color(0xFF87A8B1);
  static const palette = [
    Color(0xFF3D9E8C),
    Color(0xFF89B7A6),
    Color(0xFF94A6BF),
    Color(0xFFC6AB82),
    Color(0xFFBDA5B8),
    Color(0xFFB5C5C0),
  ];
  static const shadow = [
    BoxShadow(color: Color(0x10183C36), blurRadius: 13, offset: Offset(0, 3)),
  ];
}

class PatientStatsCard extends StatelessWidget {
  const PatientStatsCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(17),
      boxShadow: PatientStatsStyle.shadow,
    ),
    child: Material(
      color: PatientStatsStyle.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: const BorderSide(color: PatientStatsStyle.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(12), child: child),
    ),
  );
}

class PatientStatsHeading extends StatelessWidget {
  const PatientStatsHeading({
    super.key,
    required this.title,
    required this.tag,
  });
  final String title;
  final String tag;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: PatientStatsStyle.ink,
          ),
        ),
      ),
      const SizedBox(width: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: PatientStatsStyle.soft,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          tag,
          style: const TextStyle(fontSize: 10, color: PatientStatsStyle.accent),
        ),
      ),
    ],
  );
}

class PatientStatsMetric extends StatelessWidget {
  const PatientStatsMetric({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.note,
    required this.color,
    required this.icon,
    required this.onTap,
  });
  final String label, value, unit, note;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: PatientStatsStyle.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: PatientStatsStyle.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 14,
            bottom: 14,
            child: Container(width: 3, color: color),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 12,
                          color: PatientStatsStyle.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(icon, size: 16, color: color),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: PatientStatsStyle.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      unit,
                      style: const TextStyle(
                        fontSize: 11,
                        color: PatientStatsStyle.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  note,
                  style: const TextStyle(
                    fontSize: 10,
                    color: PatientStatsStyle.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// 三种统计下钻共用的面板；标题、关闭与安全区保持一致。
class PatientStatsSheet extends StatelessWidget {
  const PatientStatsSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });
  final String title, subtitle;
  final Widget child;

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Widget child,
  }) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: PatientStatsStyle.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder:
        (_) =>
            PatientStatsSheet(title: title, subtitle: subtitle, child: child),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: PatientStatsStyle.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 11,
                          color: PatientStatsStyle.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: '关闭面板',
                  icon: const Icon(
                    Icons.close_rounded,
                    color: PatientStatsStyle.muted,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: PatientStatsStyle.border),
          Expanded(child: child),
        ],
      ),
    ),
  );
}
