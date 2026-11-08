import 'package:flutter/material.dart';

import '../../../theme/theme_context_extensions.dart';
import 'material_option_picker.dart';

/// 材料列表类型筛选，与表单类型／单位共用定位菜单。
class MaterialTypeFilterDropdown extends StatelessWidget {
  const MaterialTypeFilterDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final highlighted = value != '全部';
    return Builder(
        builder: (anchorContext) => Material(
              color: highlighted
                  ? tokens.selectedBackground
                  : tokens.cardBackground,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                    color: highlighted ? tokens.primaryAccent : tokens.border),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                mouseCursor: SystemMouseCursors.click,
                onTap: items.isEmpty
                    ? null
                    : () async {
                        final selected = await showMaterialOptionPicker(
                            anchorContext,
                            title: '材料类型',
                            value: value,
                            items: items,
                            pinAll: true,
                            alignEnd: true);
                        if (selected != null && anchorContext.mounted) {
                          onChanged(selected);
                        }
                      },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.filter_list_rounded,
                        size: 17,
                        color: highlighted
                            ? tokens.primaryAccent
                            : tokens.textMuted),
                    const SizedBox(width: 7),
                    Text(value,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: highlighted
                                ? tokens.primaryAccent
                                : context.colors.onSurface)),
                    const SizedBox(width: 8),
                    Icon(Icons.expand_more_rounded,
                        size: 17, color: tokens.textMuted),
                  ]),
                ),
              ),
            ));
  }
}
