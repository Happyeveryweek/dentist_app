import 'package:flutter/material.dart';

import '../../../widgets/stats_mobile_chrome.dart';

/// 采购统计软 KPI 卡片
class PurchaseStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String? unit;

  const PurchaseStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.unit,
  });

  @override
  Widget build(BuildContext context) {
    return StatsSoftKpiCard(
      label: title,
      value: value,
      unit: unit,
      accent: color,
      icon: icon,
    );
  }
}
