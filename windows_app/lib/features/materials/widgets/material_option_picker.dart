import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/desktop_picker.dart';

/// 材料类型及单位共用的定位菜单，以完整控件为锚点。
Future<String?> showMaterialOptionPicker(
  BuildContext anchor, {
  required String title,
  required String value,
  required List<String> items,
  int columns = 2,
  bool pinAll = false,
  bool alignEnd = false,
}) {
  final box = anchor.findRenderObject();
  final anchorWidth = box is RenderBox && box.hasSize ? box.size.width : 300.0;
  final hasAll = pinAll && items.contains('全部');
  final count = items.length - (hasAll ? 1 : 0);
  final rows = (count / columns).ceil();
  return DesktopPicker.at(
      anchor,
      () => DesktopPicker.show<String>(
            anchor,
            width: math.max(280, anchorWidth),
            height: math.min(320, 80 + (hasAll ? 50 : 0) + rows * 44),
            alignEnd: alignEnd,
            fitToAvailableSide: true,
            child: _MaterialOptionPanel(
                title: title,
                value: value,
                items: items,
                columns: columns,
                pinAll: hasAll),
          ));
}

class _MaterialOptionPanel extends StatefulWidget {
  const _MaterialOptionPanel(
      {required this.title,
      required this.value,
      required this.items,
      required this.columns,
      required this.pinAll});
  final String title;
  final String value;
  final List<String> items;
  final int columns;
  final bool pinAll;

  @override
  State<_MaterialOptionPanel> createState() => _MaterialOptionPanelState();
}

class _MaterialOptionPanelState extends State<_MaterialOptionPanel> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scale =
        math.max(1.0, MediaQuery.textScalerOf(context).scale(12) / 12);
    final items = widget.pinAll
        ? widget.items.where((item) => item != '全部').toList()
        : widget.items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DesktopPickerHeader(title: widget.title),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Text('当前：${widget.value.isEmpty ? '未设置' : widget.value}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.textMuted)),
        ),
        if (widget.pinAll)
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child:
                  SizedBox(height: 38 * scale, child: _option(context, '全部'))),
        Expanded(
          child: Scrollbar(
            controller: _scrollController,
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              itemExtent: 38 * scale + 6,
              itemCount: (items.length / widget.columns).ceil(),
              itemBuilder: (context, row) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  for (var column = 0; column < widget.columns; column++) ...[
                    if (column != 0) const SizedBox(width: 8),
                    Expanded(
                        child: row * widget.columns + column < items.length
                            ? _option(
                                context, items[row * widget.columns + column])
                            : const SizedBox.shrink()),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _option(BuildContext context, String label) {
    final tokens = context.tokens;
    final selected = widget.value == label;
    return Semantics(
      selected: selected,
      button: true,
      child: Tooltip(
        message: label,
        child: OutlinedButton(
          onPressed: () => DesktopPicker.close(context, label),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            backgroundColor:
                selected ? tokens.selectedBackground : tokens.inputBackground,
            foregroundColor:
                selected ? tokens.primaryAccent : context.colors.onSurface,
            side: BorderSide(
                color: selected ? tokens.primaryAccent : tokens.border),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400))),
            if (selected) ...[
              const SizedBox(width: 4),
              const Icon(Icons.check_rounded, size: 14),
            ],
          ]),
        ),
      ),
    );
  }
}
