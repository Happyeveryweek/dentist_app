import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'material_option_picker.dart';

/// 单位输入 + 常用单位下拉；高度/边框对齐 [MaterialFormField]。
class MaterialUnitDropdown extends StatelessWidget {
  final TextEditingController controller;
  final List<String> options;
  final Function(String) onSelected;

  const MaterialUnitDropdown({
    Key? key,
    required this.controller,
    required this.options,
    required this.onSelected,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: tokens.border),
    );
    final focused = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: tokens.primaryAccent, width: 1.5),
    );

    return Builder(
        builder: (anchorContext) => TextField(
              controller: controller,
              style: TextStyle(
                fontSize: 13,
                height: 1.25,
                color: context.colors.onSurface,
              ),
              decoration: InputDecoration(
                hintText: '例如: 个',
                hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
                border: border,
                enabledBorder: border,
                focusedBorder: focused,
                disabledBorder: border,
                filled: true,
                fillColor: tokens.inputBackground,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                suffixIcon: IconButton(
                  tooltip: '常用单位',
                  padding: EdgeInsets.zero,
                  onPressed: options.isEmpty
                      ? null
                      : () async {
                          final selected = await showMaterialOptionPicker(
                              anchorContext,
                              title: '常用单位',
                              value: controller.text,
                              items: options,
                              columns: 3);
                          if (selected != null && anchorContext.mounted) {
                            onSelected(selected);
                          }
                        },
                  icon: Icon(Icons.expand_more_rounded,
                      size: 20, color: tokens.textMuted),
                ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 36,
                  minHeight: 36,
                ),
              ),
            ));
  }
}
