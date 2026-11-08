import 'package:flutter/material.dart';

export '../../../services/data_sync/sync_maintenance_widgets.dart';

/// 设置三个标签共用的移动页面结构与表单控件。
class SettingsPageLayout extends StatelessWidget {
  const SettingsPageLayout({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    ),
  );
}

class SettingsIntro extends StatelessWidget {
  const SettingsIntro(this.title, this.description, {super.key});
  final String title;
  final String description;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        SettingsNote(description),
      ],
    ),
  );
}

class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      height: 1.65,
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class SettingsSectionHeading extends StatelessWidget {
  const SettingsSectionHeading(this.title, {super.key, this.trailing});
  final String title;
  final String? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(1, 4, 1, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        if (trailing != null) SettingsNote(trailing ?? ''),
      ],
    ),
  );
}

class SettingsChoices<T> extends StatelessWidget {
  const SettingsChoices({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.enabled,
  });
  final Map<T, String> options;
  final T value;
  final ValueChanged<T>? onChanged;
  final bool Function(T)? enabled;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final large = MediaQuery.textScalerOf(context).scale(14) > 18.9;
          final width =
              large
                  ? constraints.maxWidth
                  : (constraints.maxWidth - (options.length - 1) * 4) /
                      options.length;
          return Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final option in options.entries)
                SizedBox(
                  width: width,
                  child: Semantics(
                    selected: option.key == value,
                    child: TextButton(
                      onPressed:
                          onChanged == null ||
                                  enabled?.call(option.key) == false
                              ? null
                              : () => onChanged?.call(option.key),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        backgroundColor:
                            option.key == value
                                ? Theme.of(context).cardTheme.color ??
                                    colors.surface
                                : Colors.transparent,
                        foregroundColor:
                            option.key == value
                                ? colors.primary
                                : colors.onSurfaceVariant,
                        disabledForegroundColor:
                            option.key == value
                                ? colors.primary
                                : colors.onSurfaceVariant.withValues(alpha: .5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                        textStyle: Theme.of(
                          context,
                        ).textTheme.labelLarge?.copyWith(
                          fontSize: 13,
                          fontWeight:
                              option.key == value
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                        ),
                      ),
                      child: Text(option.value, textAlign: TextAlign.center),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class SettingsPreference extends StatelessWidget {
  const SettingsPreference({
    super.key,
    required this.title,
    required this.description,
    required this.control,
  });
  final String title;
  final String description;
  final Widget control;
  @override
  Widget build(BuildContext context) {
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 3),
        SettingsNote(description),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth /
                (MediaQuery.textScalerOf(context).scale(14) / 14) <
            250) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              copy,
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: control),
            ],
          );
        }
        return Row(
          children: [Expanded(child: copy), const SizedBox(width: 12), control],
        );
      },
    );
  }
}

class SettingsDropdown<T> extends StatelessWidget {
  const SettingsDropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final T value;
  final Map<T, String> options;
  final ValueChanged<T?>? onChanged;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: false,
          borderRadius: BorderRadius.circular(12),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 12),
          onChanged: onChanged,
          items: [
            for (final option in options.entries)
              DropdownMenuItem(value: option.key, child: Text(option.value)),
          ],
        ),
      ),
    );
  }
}

class SettingsActions extends StatelessWidget {
  const SettingsActions({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (MediaQuery.textScalerOf(context).scale(14) > 18.9) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              children[i],
            ],
          ],
        );
      }
      return Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: children[i]),
          ],
        ],
      );
    },
  );
}
