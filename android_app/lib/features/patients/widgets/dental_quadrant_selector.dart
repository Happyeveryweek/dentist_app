import 'package:flutter/material.dart';

import '../models/dental_chart_data.dart';

/// 选择正在编辑的象限，同时预览四个象限的牙位。
class DentalQuadrantSelector extends StatelessWidget {
  const DentalQuadrantSelector({
    super.key,
    required this.teeth,
    required this.selected,
    required this.onSelected,
    this.compact = false,
  });

  final Map<DentalQuadrant, String> teeth;
  final DentalQuadrant selected;
  final ValueChanged<DentalQuadrant> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cellHeight = compact ? 64.0 : 84.0;
    Widget cell(DentalQuadrant quadrant) {
      final active = selected == quadrant;
      final text = teeth[quadrant]?.trim() ?? '';
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          child: Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: ValueKey('select-${quadrant.key}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => onSelected(quadrant),
              child: Container(
                height: cellHeight,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: active ? colors.primary : Colors.transparent,
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      quadrant.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            text.isEmpty ? (active ? '点选牙位' : '—') : text,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: text.isEmpty ? 14 : 20,
                              fontWeight: FontWeight.w600,
                              color:
                                  text.isEmpty
                                      ? colors.onSurfaceVariant
                                      : colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              cell(DentalQuadrant.topLeft),
              Container(
                width: 2,
                height: cellHeight,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                color: colors.primary,
              ),
              cell(DentalQuadrant.topRight),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Divider(height: 2, thickness: 2, color: colors.primary),
          ),
          Row(
            children: [
              cell(DentalQuadrant.bottomLeft),
              Container(
                width: 2,
                height: cellHeight,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                color: colors.primary,
              ),
              cell(DentalQuadrant.bottomRight),
            ],
          ),
        ],
      ),
    );
  }
}
