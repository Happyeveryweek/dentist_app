import 'package:flutter/material.dart';

import 'material_ui_style.dart';

/// 材料类型筛选。标题和「全部」固定在顶部，其余类型在下面滚动。
class MaterialTypeFilterMenu extends StatelessWidget {
  const MaterialTypeFilterMenu({
    super.key,
    this.title = '材料类型',
    required this.value,
    required this.items,
    required this.onSelected,
  });

  final String title;
  final String value;
  final List<String> items;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final scrollableItems = [
      for (final item in items)
        if (item != '全部') item,
    ];
    final hasAll = items.contains('全部');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: MaterialUiStyle.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: MaterialUiStyle.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.category_outlined,
                  size: 20,
                  color: MaterialUiStyle.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: MaterialUiStyle.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '当前：$value',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: MaterialUiStyle.muted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: MaterialUiStyle.secondary,
                ),
              ),
            ],
          ),
        ),
        if (hasAll)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _TypeTile(
              label: '全部',
              selected: value == '全部',
              onTap: () => onSelected('全部'),
            ),
          ),
        if (hasAll) const SizedBox(height: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(13) / 13;
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount:
                      constraints.maxWidth < 340 || textScale > 1.3 ? 1 : 2,
                  mainAxisExtent:
                      48 + (textScale > 1 ? (textScale - 1) * 32 : 0),
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: scrollableItems.length,
                itemBuilder: (context, index) {
                  final label = scrollableItems[index];
                  return _TypeTile(
                    label: label,
                    selected: value == label,
                    onTap: () => onSelected(label),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? MaterialUiStyle.accent : MaterialUiStyle.text;
    final radius = BorderRadius.circular(10);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? MaterialUiStyle.accentSoft : MaterialUiStyle.fieldBg,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color:
                selected
                    ? MaterialUiStyle.accentBorder
                    : MaterialUiStyle.border,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.25,
                      color: color,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color:
                      selected ? MaterialUiStyle.accent : MaterialUiStyle.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<String?> showMaterialTypeFilter({
  required BuildContext context,
  required String value,
  required List<String> items,
}) {
  final height = MediaQuery.sizeOf(context).height * 0.7;
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) {
      return SafeArea(
        child: SizedBox(
          height: height > 520 ? 520 : height,
          child: MaterialTypeFilterMenu(
            value: value,
            items: items,
            onSelected: (selected) => Navigator.of(context).pop(selected),
          ),
        ),
      );
    },
  );
}
