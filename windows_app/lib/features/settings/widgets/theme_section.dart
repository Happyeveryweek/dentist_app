import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../providers/settings_provider.dart';
import '../widgets/settings_section_header.dart';
import '../widgets/theme_card.dart';
import 'data_settings_widgets.dart';

/// 主题设置区块
///
/// 提供五套 Windows 主题变体选择：
/// 医疗蓝、灰蓝专业、紫粉灰、绿色清新、粉杏柔和。
class ThemeSection extends StatelessWidget {
  const ThemeSection(
      {Key? key, this.minimumCardHeight = 0, this.compact = false})
      : super(key: key);
  final double minimumCardHeight;

  /// 紧凑模式：单行色块，用于设置页单屏网格。
  final bool compact;

  static const _variants = [
    WindowsThemeVariant.medicalBlue,
    WindowsThemeVariant.slateBlue,
    WindowsThemeVariant.purplePinkGray,
    WindowsThemeVariant.freshGreen,
    WindowsThemeVariant.peachPink,
  ];

  static const _titles = {
    WindowsThemeVariant.medicalBlue: '医疗蓝',
    WindowsThemeVariant.slateBlue: '灰蓝专业',
    WindowsThemeVariant.purplePinkGray: '紫粉灰',
    WindowsThemeVariant.freshGreen: '绿色清新',
    WindowsThemeVariant.peachPink: '粉杏柔和',
  };

  static const _subtitles = {
    WindowsThemeVariant.medicalBlue: '默认推荐',
    WindowsThemeVariant.slateBlue: '长时间办公',
    WindowsThemeVariant.purplePinkGray: '个性化',
    WindowsThemeVariant.freshGreen: '保留当前风格',
    WindowsThemeVariant.peachPink: '前台 / 亲和',
  };

  static const _icons = {
    WindowsThemeVariant.medicalBlue: Icons.medical_services_outlined,
    WindowsThemeVariant.slateBlue: Icons.business_center_outlined,
    WindowsThemeVariant.purplePinkGray: Icons.color_lens_outlined,
    WindowsThemeVariant.freshGreen: Icons.eco_outlined,
    WindowsThemeVariant.peachPink: Icons.spa_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final currentVariant =
        Provider.of<SettingsProvider>(context).windowsThemeVariant;
    if (compact) return _buildCompact(context, currentVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(
          title: '外观主题',
          icon: Icons.palette,
          color: tokens.primaryAccent,
        ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minimumCardHeight),
          child: DataSettingsCard(
            key: const ValueKey('settings-theme-card'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                LayoutBuilder(builder: (context, constraints) {
                  const spacing = 16.0;
                  final columns = ((constraints.maxWidth + spacing) /
                          (DataSettingsMetrics.themeCardMinWidth + spacing))
                      .floor()
                      .clamp(1, _variants.length);
                  final width =
                      (constraints.maxWidth - (columns - 1) * spacing) /
                          columns;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: _variants
                        .map((variant) => SizedBox(
                              width: width,
                              child: ThemeCard(
                                variant: variant,
                                title: _titles[variant]!,
                                subtitle: _subtitles[variant]!,
                                icon: _icons[variant]!,
                                swatches: _swatchesFor(variant),
                                isSelected: variant == currentVariant,
                              ),
                            ))
                        .toList(),
                  );
                })
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompact(
      BuildContext context, WindowsThemeVariant currentVariant) {
    Widget card(WindowsThemeVariant variant) => ThemeCard(
          key: ValueKey('theme-card-${variant.name}'),
          variant: variant,
          title: _titles[variant]!,
          subtitle: _subtitles[variant]!,
          icon: _icons[variant]!,
          swatches: _swatchesFor(variant),
          isSelected: variant == currentVariant,
          compact: true,
        );
    return DataSettingsCard(
      key: const ValueKey('settings-theme-card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DataSettingsHeading(
            title: '外观主题',
            icon: Icons.palette_outlined,
            trailing: DataSettingsBadge('当前：${_titles[currentVariant]}')),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, constraints) {
          const spacing = 12.0;
          const minWidth = 112.0;
          if (constraints.maxWidth >=
              _variants.length * (minWidth + spacing) - spacing) {
            return Row(children: [
              for (var i = 0; i < _variants.length; i++) ...[
                if (i != 0) const SizedBox(width: spacing),
                Expanded(child: card(_variants[i])),
              ],
            ]);
          }
          final columns =
              ((constraints.maxWidth + spacing) / (minWidth + spacing))
                  .floor()
                  .clamp(1, _variants.length);
          final width =
              (constraints.maxWidth - (columns - 1) * spacing) / columns;
          return Wrap(spacing: spacing, runSpacing: spacing, children: [
            for (final variant in _variants)
              SizedBox(width: width, child: card(variant))
          ]);
        }),
      ]),
    );
  }

  List<Color> _swatchesFor(WindowsThemeVariant variant) {
    final tokens = variant.tokens;
    return [
      tokens.primaryAccent,
      tokens.secondaryAccent,
      tokens.pageBackground,
    ];
  }
}
