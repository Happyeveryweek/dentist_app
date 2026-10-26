import 'package:flutter/material.dart';

import '../../../widgets/stats_mobile_chrome.dart';

/// 紧凑型统计卡片（软 KPI：左侧色条 + 气泡图标）
class CompactStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String prefix;
  final String? unit;
  final bool obscure;

  const CompactStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.prefix,
    this.unit,
    this.obscure = false,
  });

  @override
  Widget build(BuildContext context) {
    final displayValue = prefix == '¥' ? '$prefix$value' : value;
    final displayUnit =
        unit ?? (prefix == '¥' || prefix.isEmpty ? null : prefix);
    return StatsSoftKpiCard(
      label: title,
      value: displayValue,
      unit: displayUnit,
      accent: color,
      icon: icon,
      obscure: obscure,
    );
  }
}
