import '../desktop_picker.dart';
import '../desktop_tooltip.dart';
import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

/// Soft materials chrome shared by patient / finance / purchase stats dialogs.
class SoftStatsHeader extends StatelessWidget {
  const SoftStatsHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actions,
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            tokens.primaryAccent.withValues(alpha: 0.14),
            tokens.secondaryAccent.withValues(alpha: 0.08),
            tokens.cardBackground,
          ],
          stops: const [0.0, 0.4, 0.78],
        ),
        border: Border(bottom: BorderSide(color: tokens.divider)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: LinearGradient(
                colors: [tokens.primaryAccent, tokens.secondaryAccent],
              ),
              boxShadow: [
                BoxShadow(
                  color: tokens.primaryAccent.withValues(alpha: 0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Icon(Icons.bar_chart_rounded,
                color: tokens.cardBackground, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class SoftStatsIconBtn extends StatelessWidget {
  const SoftStatsIconBtn({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.accent = false,
    this.busy = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool accent;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final child = Material(
      color: accent
          ? tokens.primaryAccent.withValues(alpha: 0.10)
          : tokens.inputBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: accent
              ? tokens.primaryAccent.withValues(alpha: 0.32)
              : tokens.border,
        ),
      ),
      child: InkWell(
        onTap: busy ? null : onTap,
        mouseCursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(11),
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: busy
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tokens.primaryAccent,
                    ),
                  )
                : Icon(
                    icon,
                    size: 16,
                    color: accent ? tokens.primaryAccent : tokens.textMuted,
                  ),
          ),
        ),
      ),
    );
    if (tooltip == null) {
      return Padding(
        padding: const EdgeInsets.only(left: 6),
        child: child,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: DesktopTooltip(message: tooltip!, child: child),
    );
  }
}

class SoftStatsFilterDock extends StatelessWidget {
  const SoftStatsFilterDock({
    super.key,
    required this.presets,
    required this.dateLabel,
    required this.onPickDate,
    this.trailing,
  });

  final List<Widget> presets;
  final String dateLabel;
  final VoidCallback onPickDate;
  final List<Widget>? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        border: Border(bottom: BorderSide(color: tokens.divider)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...presets,
          Material(
            color: tokens.inputBackground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
              side: BorderSide(color: tokens.border),
            ),
            child: Builder(
                builder: (anchorContext) => InkWell(
                      onTap: () => DesktopPicker.at(anchorContext, onPickDate),
                      mouseCursor: SystemMouseCursors.click,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calendar_today_outlined,
                                size: 14, color: tokens.textMuted),
                            const SizedBox(width: 6),
                            Text(
                              dateLabel,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )),
          ),
          if (trailing != null) ...trailing!,
        ],
      ),
    );
  }
}

class SoftStatsPresetPill extends StatelessWidget {
  const SoftStatsPresetPill({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: active ? Colors.transparent : tokens.mutedBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: active ? Colors.transparent : tokens.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(999),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: active
                ? LinearGradient(
                    colors: [tokens.primaryAccent, tokens.secondaryAccent],
                  )
                : null,
            boxShadow: active
                ? [
                    BoxShadow(
                      color: tokens.primaryAccent.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : tokens.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SoftStatsKpiCard extends StatelessWidget {
  const SoftStatsKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.hint,
    this.height = SoftStatsKpiCard.kFixedHeight,
  });

  /// Shared fixed height so privacy mask / amount toggle never resizes KPIs.
  static const double kFixedHeight = 104;

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final String? hint;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;
    return SizedBox(
      height: height,
      child: Container(
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.border),
          boxShadow: tokens.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: accent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.textMuted,
                            ),
                          ),
                        ),
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(icon, size: 18, color: accent),
                        ),
                      ],
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 26,
                      width: double.infinity,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            value,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: colors.onSurface,
                              height: 1.0,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    // Always reserve one subtitle line so hint on/off never
                    // changes card height (e.g. financial eye toggle).
                    SizedBox(
                      height: 14,
                      width: double.infinity,
                      child: Text(
                        hint ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: tokens.textMuted,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SoftStatsSectionCard extends StatelessWidget {
  const SoftStatsSectionCard({
    super.key,
    required this.title,
    required this.child,
    this.badge,
    this.padding = const EdgeInsets.fromLTRB(14, 14, 14, 12),
  });

  final String title;
  final String? badge;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Only expand the body when BOTH axes are finite. Unbounded height
        // + Expanded inside this Column is the crash seen in stats dialogs.
        final bounded = constraints.hasBoundedHeight &&
            constraints.maxHeight.isFinite &&
            constraints.maxHeight > 0;
        final header = Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
            ),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge!,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.primaryAccent,
                  ),
                ),
              ),
          ],
        );
        final body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
          children: [
            header,
            const SizedBox(height: 10),
            if (bounded) Expanded(child: child) else child,
          ],
        );
        return Container(
          width: constraints.hasBoundedWidth ? constraints.maxWidth : null,
          height: bounded ? constraints.maxHeight : null,
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border),
            boxShadow: tokens.cardShadow,
          ),
          child: Padding(padding: padding, child: body),
        );
      },
    );
  }
}

class SoftStatsInfoBanner extends StatelessWidget {
  const SoftStatsInfoBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.info.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.info.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: tokens.info),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: tokens.info,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SoftStatsRatioBars extends StatelessWidget {
  const SoftStatsRatioBars({super.key, required this.items});

  final List<SoftStatsRatioItem> items;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final item in items) ...[
          Row(
            children: [
              SizedBox(
                width: 56,
                child: Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (item.pct / 100).clamp(0.0, 1.0),
                    minHeight: 10,
                    backgroundColor: tokens.mutedBackground,
                    valueColor: AlwaysStoppedAnimation<Color>(item.color),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                child: Text(
                  item.trailing,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class SoftStatsRatioItem {
  const SoftStatsRatioItem({
    required this.label,
    required this.pct,
    required this.color,
    required this.trailing,
  });

  final String label;
  final double pct;
  final Color color;
  final String trailing;
}

class SoftStatsRankBadge extends StatelessWidget {
  const SoftStatsRankBadge({super.key, required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final Color bg;
    final Color fg;
    if (index == 0) {
      bg = const Color(0xFFD4A017);
      fg = Colors.white;
    } else if (index == 1) {
      bg = const Color(0xFF8A939E);
      fg = Colors.white;
    } else if (index == 2) {
      bg = const Color(0xFFA86B3C);
      fg = Colors.white;
    } else {
      bg = tokens.mutedBackground;
      fg = tokens.textMuted;
    }
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        gradient: index < 3
            ? LinearGradient(
                colors: index == 0
                    ? const [Color(0xFFE8C56A), Color(0xFFD4A017)]
                    : index == 1
                        ? const [Color(0xFFC9CDD4), Color(0xFF8A939E)]
                        : const [Color(0xFFD4A574), Color(0xFFA86B3C)],
              )
            : null,
      ),
      child: Text(
        '${index + 1}',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }
}
