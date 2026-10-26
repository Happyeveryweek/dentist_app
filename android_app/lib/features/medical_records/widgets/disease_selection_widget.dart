import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 疾病选择（全身/口腔既往史），对齐 Windows DiseaseSelectionWidget。
class DiseaseSelectionWidget extends StatelessWidget {
  const DiseaseSelectionWidget({
    super.key,
    required this.title,
    required this.icon,
    required this.diseases,
    required this.selectedDiseases,
    required this.customController,
    required this.onSelectionChanged,
    required this.hasEditPermission,
    this.accentColor,
  });

  final String title;
  final IconData icon;
  final Map<String, List<String>> diseases;
  final Set<String> selectedDiseases;
  final TextEditingController customController;
  final ValueChanged<Set<String>> onSelectionChanged;
  final bool hasEditPermission;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? AppTheme.primaryColor;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children:
                    diseases.keys.map((diseaseType) {
                      final isSelected = selectedDiseases.any(
                        (selected) => selected.startsWith(diseaseType),
                      );
                      return FilterChip(
                        label: Text(diseaseType),
                        selected: isSelected,
                        onSelected:
                            hasEditPermission
                                ? (selected) {
                                  final next = Set<String>.from(
                                    selectedDiseases,
                                  );
                                  if (selected) {
                                    next.add(diseaseType);
                                  } else {
                                    next.removeWhere(
                                      (item) => item.startsWith(diseaseType),
                                    );
                                  }
                                  onSelectionChanged(next);
                                }
                                : null,
                        selectedColor: accent.withValues(alpha: 0.2),
                        checkmarkColor: accent,
                        labelStyle: TextStyle(
                          color: isSelected ? accent : scheme.onSurface,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.normal,
                        ),
                      );
                    }).toList(),
              ),
              ...diseases.entries
                  .where(
                    (entry) => selectedDiseases.any(
                      (selected) => selected.startsWith(entry.key),
                    ),
                  )
                  .map(
                    (entry) => _SubTypeWrap(
                      typeLabel: entry.key,
                      subTypes: entry.value,
                      selected: selectedDiseases,
                      accent: accent,
                      enabled: hasEditPermission,
                      onChanged: onSelectionChanged,
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: customController,
          enabled: hasEditPermission,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: '其他${title.replaceAll('既往史', '')}',
            hintText: '请输入其他疾病情况',
            prefixIcon: const Icon(Icons.edit_note_rounded),
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

class _SubTypeWrap extends StatelessWidget {
  const _SubTypeWrap({
    required this.typeLabel,
    required this.subTypes,
    required this.selected,
    required this.accent,
    required this.enabled,
    required this.onChanged,
  });

  final String typeLabel;
  final List<String> subTypes;
  final Set<String> selected;
  final Color accent;
  final bool enabled;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.2)),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '$typeLabel 详细类型:',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
          ...subTypes.map((subType) {
            final fullType = '$typeLabel - $subType';
            final isSelected = selected.contains(fullType);
            return FilterChip(
              label: Text(subType),
              selected: isSelected,
              onSelected:
                  enabled
                      ? (value) {
                        final next = Set<String>.from(selected);
                        if (value) {
                          next.add(fullType);
                        } else {
                          next.remove(fullType);
                        }
                        onChanged(next);
                      }
                      : null,
              selectedColor: accent.withValues(alpha: 0.3),
              checkmarkColor: accent,
              labelStyle: TextStyle(
                color: isSelected ? accent : scheme.onSurface,
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              ),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            );
          }),
        ],
      ),
    );
  }
}
