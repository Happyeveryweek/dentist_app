import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 已确认的管理页面共用卡片与表单外观。
class ManagementCard extends StatelessWidget {
  const ManagementCard({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.cardBackground,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: AppTheme.managementBorder),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    ),
  );
}

class ManagementSectionTitle extends StatelessWidget {
  const ManagementSectionTitle({
    super.key,
    required this.icon,
    required this.title,
    this.color = AppTheme.userAccent,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20, color: color),
      const SizedBox(width: 9),
      Expanded(child: Text(title, style: AppTheme.subtitleStyle)),
      if (trailing case final trailing?) trailing,
    ],
  );
}

class ManagementInfoRow extends StatelessWidget {
  const ManagementInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.onTap,
    this.color,
  });

  final String label;
  final String value;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: AppTheme.secondaryText),
            const SizedBox(width: 9),
          ],
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppTheme.secondaryText),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                color: color ?? AppTheme.primaryText,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class ManagementActionBar extends StatelessWidget {
  const ManagementActionBar({
    super.key,
    required this.label,
    required this.onSave,
    this.onCancel,
    this.loading = false,
    this.color = AppTheme.userAccent,
  });

  final String label;
  final VoidCallback? onSave;
  final VoidCallback? onCancel;
  final bool loading;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: AppTheme.cardBackground,
      border: Border(top: BorderSide(color: AppTheme.managementBorder)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            if (onCancel != null) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppTheme.managementField,
                    foregroundColor: AppTheme.secondaryText,
                    minimumSize: const Size(0, 48),
                    side: const BorderSide(color: AppTheme.managementBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: loading ? null : onCancel,
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: color,
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: loading ? null : onSave,
                child:
                    loading
                        ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : Text(label),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
