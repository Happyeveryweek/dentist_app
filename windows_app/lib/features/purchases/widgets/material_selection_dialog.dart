import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/material.dart' as material_models;
import '../../../providers/material_provider.dart';
import '../../../providers/purchase_provider.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../utils/log_manager.dart';
import '../../../widgets/desktop_tooltip.dart';
import '../../../widgets/themed_dialog_shell.dart';

/// 采购表单使用的材料选择对话框。
class MaterialSelectionDialog {
  static Future<material_models.MaterialInfo?> show(
      BuildContext context) async {
    final materialProvider =
        Provider.of<MaterialProvider>(context, listen: false);
    final purchaseProvider =
        Provider.of<PurchaseProvider>(context, listen: false);
    List<material_models.MaterialInfo> materials = [];
    try {
      materials = await materialProvider.getAllMaterialsInDataSource(
        purchaseProvider.dataSourceType,
      );
    } catch (e) {
      LogManager.e('MaterialSelectionDialog', '加载材料数据失败', error: e);
    }
    if (!context.mounted) return null;
    return showDialog<material_models.MaterialInfo>(
      context: context,
      builder: (_) => _MaterialSelectionPanel(materials: materials),
    );
  }
}

class _MaterialSelectionPanel extends StatefulWidget {
  const _MaterialSelectionPanel({required this.materials});
  final List<material_models.MaterialInfo> materials;

  @override
  State<_MaterialSelectionPanel> createState() =>
      _MaterialSelectionPanelState();
}

class _MaterialSelectionPanelState extends State<_MaterialSelectionPanel> {
  final _search = TextEditingController();
  final _scroll = ScrollController();

  void _searchChanged() {
    setState(() {});
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final query = _search.text.toLowerCase();
    final materials = widget.materials
        .where((material) =>
            material.materialName.toLowerCase().contains(query) ||
            (material.materialCode?.toLowerCase().contains(query) ?? false))
        .toList();
    final scaler = MediaQuery.textScalerOf(context);
    final rowHeight = math.max(
        50.0,
        19 +
            (scaler.scale(13) * 1.3).ceilToDouble() +
            (scaler.scale(11) * 1.3).ceilToDouble());
    return Dialog(
      alignment: Alignment.center,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: tokens.elevatedCardBackground,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        key: const ValueKey('purchase-material-picker-panel'),
        width: 480,
        height: 440,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const ThemedDialogHeader(
            icon: Icons.inventory_2_outlined,
            title: '选择材料',
            subtitle: '选择后带入采购明细',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: TextField(
              controller: _search,
              autofocus: true,
              style: TextStyle(fontSize: 13, color: tokens.textPrimary),
              onChanged: (_) => _searchChanged(),
              decoration: InputDecoration(
                hintText: '搜索材料名称或编码',
                hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
                prefixIcon:
                    Icon(Icons.search, size: 20, color: tokens.iconMuted),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        icon: Icon(Icons.close,
                            size: 18, color: tokens.iconMuted),
                        onPressed: () {
                          _search.clear();
                          _searchChanged();
                        },
                      ),
                isDense: true,
                filled: true,
                fillColor: tokens.inputBackground,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: _border(tokens.border),
                enabledBorder: _border(tokens.border),
                focusedBorder: _border(tokens.primaryAccent),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
                '${materials.length} 项材料${query.isEmpty ? '' : ' · 搜索结果'}',
                style: TextStyle(fontSize: 11, color: tokens.textMuted)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                  color: tokens.tableHeaderBackground,
                  borderRadius: BorderRadius.circular(8)),
              child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 11, color: tokens.textMuted),
                child: _columns(const Text('材料'), const Text('单位'),
                    const Text('参考单价', textAlign: TextAlign.right)),
              ),
            ),
          ),
          Expanded(
            child: materials.isEmpty
                ? Center(
                    child: Text(query.isEmpty ? '暂无材料' : '未找到匹配的材料',
                        style:
                            TextStyle(fontSize: 13, color: tokens.textMuted)))
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Scrollbar(
                        controller: _scroll,
                        child: ListView.builder(
                          controller: _scroll,
                          itemExtent: rowHeight,
                          itemCount: materials.length,
                          itemBuilder: (_, index) =>
                              _materialRow(materials[index], index),
                        )),
                  ),
          ),
          Divider(height: 1, color: tokens.divider),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Expanded(
                  child: Text('点击材料行直接带入',
                      style: TextStyle(fontSize: 11, color: tokens.textMuted))),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.textMuted,
                    side: BorderSide(color: tokens.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                    minimumSize: const Size(64, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: const Text('取消', style: TextStyle(fontSize: 11)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: BorderSide(color: color));

  Widget _columns(Widget name, Widget unit, Widget price) => Row(children: [
        Expanded(child: name),
        const SizedBox(width: 10),
        SizedBox(width: 48, child: unit),
        const SizedBox(width: 10),
        SizedBox(width: 82, child: price),
      ]);

  Widget _materialRow(material_models.MaterialInfo material, int index) {
    final tokens = context.tokens;
    return Material(
      color: tokens.elevatedCardBackground,
      child: InkWell(
        key: ValueKey(
            'purchase-material-choice-${material.id ?? 'index-$index'}'),
        mouseCursor: SystemMouseCursors.click,
        hoverColor: tokens.listItemHoverBackground,
        onTap: () => Navigator.of(context).pop(material),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.divider))),
          child: _columns(
            Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DesktopTooltip(
                      message: material.materialName,
                      child: Text(material.materialName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.3,
                              fontWeight: FontWeight.w500,
                              color: tokens.textPrimary))),
                  const SizedBox(height: 2),
                  Text(material.materialCode ?? '未设置编码',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11, height: 1.3, color: tokens.textMuted)),
                ]),
            Text(
                material.unit?.isNotEmpty == true ? material.unit ?? '' : '未设置',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: tokens.textMuted)),
            FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text('¥${material.defaultPrice.toStringAsFixed(2)}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.textPrimary))),
          ),
        ),
      ),
    );
  }
}
