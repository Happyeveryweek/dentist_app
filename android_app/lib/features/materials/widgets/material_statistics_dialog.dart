import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/material.dart';
import '../../../widgets/stats_mobile_chrome.dart';
import '../services/material_catalog.dart';

/// \u6750\u6599\u7edf\u8ba1\uff08\u6982\u89c8\u4e3a\u4e3b\uff09\uff1a\u6570\u91cf / \u603b\u4ef7\u503c / \u7c7b\u578b\u6570 / \u4f9b\u5e94\u5546\u6570 + \u7c7b\u578b\u5206\u5e03
class MaterialStatisticsDialog extends StatelessWidget {
  final List<DentalMaterial> materials;
  final String filterLabel;

  const MaterialStatisticsDialog({
    super.key,
    required this.materials,
    this.filterLabel = '\u5168\u90e8\u6750\u6599',
  });

  static const _accent = Color(0xFFD97706);
  static const _accentSoft = Color(0xFFFFF7E6);
  static const _gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFD97706), Color(0xFFF59E0B), Color(0xFFFBBF24)],
  );

  static final _amt = NumberFormat('#,##0.##');

  @override
  Widget build(BuildContext context) {
    final stats = MaterialListStats.fromMaterials(materials);
    final typeTotals = <String, int>{};
    final typeValue = <String, double>{};
    final supplierTotals = <String, int>{};
    for (final m in materials) {
      final type =
          m.materialType.trim().isEmpty
              ? '\u672a\u5206\u7c7b'
              : m.materialType.trim();
      typeTotals[type] = (typeTotals[type] ?? 0) + 1;
      typeValue[type] = (typeValue[type] ?? 0) + m.defaultPrice;
      final supplier = (m.supplier ?? '').trim();
      if (supplier.isNotEmpty) {
        supplierTotals[supplier] = (supplierTotals[supplier] ?? 0) + 1;
      }
    }
    final avg = stats.count > 0 ? stats.totalValue / stats.count : 0.0;

    return Scaffold(
      backgroundColor: StatsMobileTheme.bg,
      appBar: const StatsGradientAppBar(
        title: '\u6750\u6599\u7edf\u8ba1',
        gradient: _gradient,
        accent: _accent,
      ),
      body:
          materials.isEmpty
              ? const Center(
                child: Text(
                  '\u6682\u65e0\u6750\u6599\u6570\u636e',
                  style: TextStyle(color: Colors.grey),
                ),
              )
              : ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 2),
                    child: Text(
                      '\u8303\u56f4\uff1a$filterLabel \u00b7 \u5171 ${stats.count} \u6761',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6B7280),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  StatsHeroMetricCard(
                    label: '\u6750\u6599\u603b\u4ef7\u503c',
                    value: '\u00a5${_amt.format(stats.totalValue)}',
                    subtitle:
                        '${stats.count} \u79cd\u6750\u6599 \u00b7 \u5747\u4ef7 \u00a5${_amt.format(avg)}',
                    accent: _accent,
                    icon: Icons.inventory_2_outlined,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: StatsSoftKpiCard(
                          label: '\u6750\u6599\u6570\u91cf',
                          value: '${stats.count}',
                          unit: '\u6761',
                          accent: const Color(0xFF2563EB),
                          icon: Icons.category_outlined,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatsSoftKpiCard(
                          label: '\u7c7b\u578b\u6570',
                          value: '${stats.typeCount}',
                          unit: '\u7c7b',
                          accent: const Color(0xFF7C3AED),
                          icon: Icons.layers_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: StatsSoftKpiCard(
                          label: '\u4f9b\u5e94\u5546\u6570',
                          value: '${stats.supplierCount}',
                          unit: '\u5bb6',
                          accent: const Color(0xFF16A34A),
                          icon: Icons.storefront_outlined,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatsSoftKpiCard(
                          label: '\u5e73\u5747\u5355\u4ef7',
                          value: '\u00a5${_amt.format(avg)}',
                          unit: '\u6309\u6761\u76ee',
                          accent: const Color(0xFFEA580C),
                          icon: Icons.sell_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildTypeDistribution(typeTotals, typeValue),
                  const SizedBox(height: 10),
                  _buildSupplierList(supplierTotals),
                ],
              ),
    );
  }

  Widget _buildTypeDistribution(
    Map<String, int> typeTotals,
    Map<String, double> typeValue,
  ) {
    if (typeTotals.isEmpty) {
      return const StatsSectionCard(
        child: SizedBox(
          height: 88,
          child: Center(
            child: Text(
              '\u6682\u65e0\u7c7b\u578b\u6570\u636e',
              style: TextStyle(color: Colors.grey),
            ),
          ),
        ),
      );
    }
    const palette = [
      Color(0xFFD97706),
      Color(0xFF3B82F6),
      Color(0xFF16A34A),
      Color(0xFF8B5CF6),
      Color(0xFFEF4444),
      Color(0xFF0891B2),
    ];
    final sorted =
        typeTotals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = sorted.fold<int>(0, (s, e) => s + e.value);
    final top = sorted.take(5).toList();
    final others = sorted.skip(5).fold<int>(0, (s, e) => s + e.value);
    final slices = <StatsDonutSlice>[];
    final legend = <Map<String, dynamic>>[];
    for (var i = 0; i < top.length; i++) {
      slices.add(
        StatsDonutSlice(
          value: top[i].value.toDouble(),
          color: palette[i % palette.length],
        ),
      );
      legend.add({
        'name': top[i].key,
        'count': top[i].value,
        'value': typeValue[top[i].key] ?? 0.0,
        'color': palette[i % palette.length],
      });
    }
    if (others > 0) {
      slices.add(StatsDonutSlice(value: others.toDouble(), color: palette[5]));
      legend.add({
        'name': '\u5176\u4ed6',
        'count': others,
        'value': sorted
            .skip(5)
            .fold<double>(0, (s, e) => s + (typeValue[e.key] ?? 0)),
        'color': palette[5],
      });
    }

    return StatsSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatsCardHeader(title: '\u7c7b\u578b\u5206\u5e03'),
          Row(
            children: [
              StatsDonutChart(
                slices: slices,
                centerTop: '$total',
                centerBottom: '\u6750\u6599',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children:
                      legend.map((item) {
                        final pct =
                            total > 0
                                ? (item['count'] as int) / total * 100
                                : 0.0;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: item['color'] as Color,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item['name'] as String,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF374151),
                                  ),
                                ),
                              ),
                              Text(
                                '${item['count']} \u00b7 ${pct.toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111827),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSupplierList(Map<String, int> supplierTotals) {
    if (supplierTotals.isEmpty) {
      return const StatsSectionCard(
        child: SizedBox(
          height: 72,
          child: Center(
            child: Text(
              '\u6682\u65e0\u4f9b\u5e94\u5546\u6570\u636e',
              style: TextStyle(color: Colors.grey),
            ),
          ),
        ),
      );
    }
    final sorted =
        supplierTotals.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.take(8).toList();
    final maxCount = top.first.value;

    return StatsSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const StatsCardHeader(title: '\u4f9b\u5e94\u5546\u6761\u76ee\u6570'),
          ...top.map((e) {
            final ratio = maxCount > 0 ? e.value / maxCount : 0.0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1F2937),
                          ),
                        ),
                      ),
                      Text(
                        '${e.value} \u6761',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: _accentSoft,
                      color: _accent,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
