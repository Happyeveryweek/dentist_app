import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 过敏史选择，对齐 Windows AllergySelectionWidget。
class AllergySelectionWidget extends StatelessWidget {
  const AllergySelectionWidget({
    super.key,
    required this.allergyOptions,
    required this.selectedAllergies,
    required this.customController,
    required this.templatesLoaded,
    required this.hasEditPermission,
    required this.onAllergyChanged,
  });

  final Map<String, List<String>> allergyOptions;
  final Set<String> selectedAllergies;
  final TextEditingController customController;
  final bool templatesLoaded;
  final bool hasEditPermission;
  final ValueChanged<Set<String>> onAllergyChanged;

  @override
  Widget build(BuildContext context) {
    const accent = AppTheme.errorColor;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.warning_rounded, size: 18, color: accent),
            const SizedBox(width: 8),
            Text(
              '过敏史',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: scheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withValues(alpha: 0.25)),
          ),
          child:
              templatesLoaded
                  ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children:
                            allergyOptions.keys.map((allergyType) {
                              final isSelected = selectedAllergies.any(
                                (selected) => selected.startsWith(allergyType),
                              );
                              return FilterChip(
                                label: Text(allergyType),
                                selected: isSelected,
                                onSelected:
                                    hasEditPermission
                                        ? (selected) {
                                          final next = Set<String>.from(
                                            selectedAllergies,
                                          );
                                          if (selected) {
                                            next.add(allergyType);
                                          } else {
                                            next.removeWhere(
                                              (item) =>
                                                  item.startsWith(allergyType),
                                            );
                                          }
                                          onAllergyChanged(next);
                                        }
                                        : null,
                                selectedColor: accent.withValues(alpha: 0.2),
                                checkmarkColor: accent,
                                labelStyle: TextStyle(
                                  color: isSelected ? accent : scheme.onSurface,
                                  fontWeight:
                                      isSelected
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                ),
                              );
                            }).toList(),
                      ),
                      ...allergyOptions.entries
                          .where(
                            (entry) => selectedAllergies.any(
                              (selected) => selected.startsWith(entry.key),
                            ),
                          )
                          .map((entry) {
                            return Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(top: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${entry.key} 具体项目:',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: accent,
                                    ),
                                  ),
                                  ...entry.value.map((item) {
                                    final fullType = '${entry.key} - $item';
                                    final isSelected = selectedAllergies
                                        .contains(fullType);
                                    return FilterChip(
                                      label: Text(item),
                                      selected: isSelected,
                                      onSelected:
                                          hasEditPermission
                                              ? (selected) {
                                                final next = Set<String>.from(
                                                  selectedAllergies,
                                                );
                                                if (selected) {
                                                  next.add(fullType);
                                                } else {
                                                  next.remove(fullType);
                                                }
                                                onAllergyChanged(next);
                                              }
                                              : null,
                                      selectedColor: accent.withValues(
                                        alpha: 0.3,
                                      ),
                                      checkmarkColor: accent,
                                      labelStyle: TextStyle(
                                        color:
                                            isSelected
                                                ? accent
                                                : scheme.onSurface,
                                        fontSize: 12,
                                        fontWeight:
                                            isSelected
                                                ? FontWeight.w600
                                                : FontWeight.normal,
                                      ),
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    );
                                  }),
                                ],
                              ),
                            );
                          }),
                    ],
                  )
                  : const Center(child: CircularProgressIndicator()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: customController,
          enabled: hasEditPermission,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '其他过敏',
            hintText: '请输入其他过敏情况',
            prefixIcon: Icon(Icons.edit_note_rounded),
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
