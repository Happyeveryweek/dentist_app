import 'package:flutter/material.dart';
import '../../../theme/theme_context_extensions.dart';
import 'material_option_picker.dart';

class MaterialDropdownContainer extends StatelessWidget {
  final String value;
  final List<String> items;
  final Function(String?) onChanged;
  final String? hintText;
  final double? width;

  const MaterialDropdownContainer({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hintText,
    this.width,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final tokens = context.tokens;
          final resolvedWidth = width ??
              (constraints.hasBoundedWidth ? constraints.maxWidth : 260);
          return Builder(
              builder: (anchorContext) => SizedBox(
                    width: resolvedWidth,
                    child: Material(
                      color: tokens.inputBackground,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: tokens.border),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        mouseCursor: SystemMouseCursors.click,
                        onTap: items.isEmpty
                            ? null
                            : () async {
                                final selected = await showMaterialOptionPicker(
                                    anchorContext,
                                    title: '材料类型',
                                    value: value,
                                    items: items);
                                if (selected != null && anchorContext.mounted) {
                                  onChanged(selected);
                                }
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 10),
                          child: Row(children: [
                            Expanded(
                                child: Text(
                                    value.trim().isEmpty
                                        ? (hintText ?? '请选择')
                                        : value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 13,
                                        height: 1.25,
                                        color: value.trim().isEmpty
                                            ? tokens.textMuted
                                            : context.colors.onSurface))),
                            const SizedBox(width: 8),
                            Icon(Icons.expand_more_rounded,
                                size: 18, color: tokens.textMuted),
                          ]),
                        ),
                      ),
                    ),
                  ));
        },
      );
}
