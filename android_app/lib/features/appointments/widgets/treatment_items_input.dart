import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';

class TreatmentItemsInput extends StatefulWidget {
  final TextEditingController controller;
  final List<String> selectedTreatments;
  final List<String> suggestions;
  final Function(List<String>) onChanged;

  const TreatmentItemsInput({
    super.key,
    required this.controller,
    required this.selectedTreatments,
    required this.suggestions,
    required this.onChanged,
  });

  @override
  State<TreatmentItemsInput> createState() => TreatmentItemsInputState();
}

class TreatmentItemsInputState extends State<TreatmentItemsInput> {
  void _addTreatment(String treatment) {
    final trimmed = treatment.trim();
    if (trimmed.isEmpty) {
      return;
    }

    final treatments = List<String>.from(widget.selectedTreatments);
    if (!treatments.contains(trimmed)) {
      treatments.add(trimmed);
      widget.onChanged(treatments);
    }

    widget.controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompactLayout = constraints.maxWidth < 420;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isCompactLayout) ...[
              _buildModernTextField(
                controller: widget.controller,
                hint: '输入治疗项目',
                icon: Icons.healing_rounded,
              ),
              const SizedBox(height: 12),
              _buildSuggestionDropdown(),
            ] else
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _buildModernTextField(
                      controller: widget.controller,
                      hint: '输入治疗项目',
                      icon: Icons.healing_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: _buildSuggestionDropdown()),
                ],
              ),
            if (widget.selectedTreatments.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children:
                    widget.selectedTreatments.map((treatment) {
                      return Chip(
                        label: Text(treatment),
                        deleteIcon: const Icon(Icons.close, size: 16),
                        onDeleted: () {
                          setState(() {
                            final treatments = List<String>.from(
                              widget.selectedTreatments,
                            )..remove(treatment);
                            widget.onChanged(treatments);
                            widget.controller.clear();
                          });
                        },
                        backgroundColor: AppTheme.primaryColor.withValues(
                          alpha: 0.1,
                        ),
                        labelStyle: const TextStyle(
                          color: AppTheme.primaryText,
                        ),
                      );
                    }).toList(),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSuggestionDropdown() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            focusColor: theme.colorScheme.primary.withValues(alpha: .06),
            hoverColor: theme.colorScheme.primary.withValues(alpha: .06),
          ),
          child: PopupMenuButton<String>(
            tooltip: '选择已有项目',
            enabled: widget.suggestions.isNotEmpty,
            position: PopupMenuPosition.under,
            color: theme.cardColor,
            surfaceTintColor: Colors.transparent,
            elevation: 6,
            menuPadding: const EdgeInsets.all(6),
            constraints: BoxConstraints(
              minWidth: constraints.maxWidth,
              maxWidth: constraints.maxWidth,
              maxHeight: 280,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.borderRadius),
              side: BorderSide(color: theme.dividerColor),
            ),
            onSelected: (value) => setState(() => _addTreatment(value)),
            itemBuilder:
                (context) =>
                    widget.suggestions.map((item) {
                      final selected = widget.selectedTreatments.contains(item);
                      return PopupMenuItem<String>(
                        value: item,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color:
                                selected
                                    ? AppTheme.primaryColor.withValues(
                                      alpha: .07,
                                    )
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              AppTheme.smallBorderRadius,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected
                                    ? Icons.check_circle_rounded
                                    : Icons.healing_outlined,
                                size: 18,
                                color:
                                    selected
                                        ? AppTheme.primaryColor
                                        : AppTheme.secondaryText,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  item,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color:
                                        selected
                                            ? AppTheme.primaryColor
                                            : AppTheme.primaryText,
                                    fontWeight:
                                        selected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: '选择已有项目',
                labelStyle: theme.textTheme.bodySmall,
                filled: true,
                fillColor: AppTheme.backgroundColor,
                prefixIcon: const Icon(
                  Icons.playlist_add_rounded,
                  size: 20,
                  color: AppTheme.primaryColor,
                ),
                enabled: widget.suggestions.isNotEmpty,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.borderRadius),
                  borderSide: BorderSide(
                    color: Colors.grey.withValues(alpha: .2),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.borderRadius),
                  borderSide: BorderSide(
                    color: Colors.grey.withValues(alpha: .2),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.suggestions.isEmpty ? '暂无可选项目' : '请选择治疗项目',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  const Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: AppTheme.secondaryText,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildModernTextField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
      ),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        onFieldSubmitted: (_) {
          setState(() {
            _addTreatment(controller.text);
          });
        },
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: AppTheme.secondaryText),
          prefixIcon: Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: AppTheme.primaryColor, size: 18),
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
        style: const TextStyle(fontSize: 16, color: AppTheme.primaryText),
      ),
    );
  }
}
