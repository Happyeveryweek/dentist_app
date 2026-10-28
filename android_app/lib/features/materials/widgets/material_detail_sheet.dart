import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/material.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/list_card_icon_action.dart';
import '../services/material_catalog.dart';
import 'material_sheet_header.dart';
import 'material_ui_style.dart';

enum MaterialDetailOutcome { updated, deleted }

class MaterialDetailPage extends StatelessWidget {
  const MaterialDetailPage({
    super.key,
    required this.material,
    required this.onEdit,
    required this.onDelete,
  });
  final DentalMaterial material;
  final Future<bool> Function() onEdit;
  final Future<bool> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final code = _present(material.materialCode);
    final unit = material.unit ?? '未设置';
    final price = MaterialUiStyle.currency(material.defaultPrice);
    final total = MaterialUiStyle.currency(
      material.defaultPrice * material.stockQuantity,
    );
    final created = DateFormat('yyyy-MM-dd HH:mm').format(material.createdAt);
    final updated = DateFormat('yyyy-MM-dd HH:mm').format(material.updatedAt);
    return Scaffold(
      backgroundColor: MaterialUiStyle.pageBg,
      appBar: AppBar(
        title: const Text(
          '材料详情',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        backgroundColor: Colors.white,
        foregroundColor: MaterialUiStyle.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: '返回',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Center(
              child: ListCardIconAction(
                icon: Icons.edit_outlined,
                iconColor: MaterialUiStyle.accent,
                borderColor: MaterialUiStyle.accentBorder,
                tooltip: '编辑材料',
                onPressed: () async {
                  final saved = await onEdit();
                  if (saved && context.mounted) {
                    Navigator.of(context).pop(MaterialDetailOutcome.updated);
                  }
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: ListCardIconAction(
                icon: Icons.delete_outline,
                iconColor: MaterialUiStyle.danger,
                borderColor: MaterialUiStyle.dangerBorder,
                tooltip: '删除材料',
                onPressed: () async {
                  final confirmed = await confirmDeleteMaterial(
                    context,
                    material,
                  );
                  if (!confirmed || !context.mounted) return;
                  final deleted = await onDelete();
                  if (deleted && context.mounted) {
                    Navigator.of(context).pop(MaterialDetailOutcome.deleted);
                  }
                },
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _SummaryCard(material: material, code: code, unit: unit),
          const SizedBox(height: 11),
          MaterialSectionCard(
            title: '材料概览',
            icon: Icons.bar_chart,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: MaterialMetricTile(
                        label: '参考价值',
                        value: total,
                        color: MaterialUiStyle.accentDeep,
                        background: MaterialUiStyle.priceBg,
                        border: MaterialUiStyle.priceBorder,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MaterialMetricTile(
                        label: '数量',
                        value:
                            '${material.stockQuantity} ${material.unit ?? ''}'
                                .trim(),
                        color: MaterialUiStyle.quantity,
                        background: MaterialUiStyle.quantityBg,
                        border: MaterialUiStyle.quantityBorder,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MaterialMetricTile(
                        label: '默认价格',
                        value: price,
                        color: MaterialUiStyle.price,
                        background: MaterialUiStyle.priceBg,
                        border: MaterialUiStyle.priceBorder,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                const Text(
                  '参考价值按当前数量 × 默认价格计算。',
                  style: TextStyle(fontSize: 10, color: MaterialUiStyle.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          MaterialSectionCard(
            title: '基本信息',
            icon: Icons.info_outline,
            child: Column(
              children: [
                MaterialInfoLine(
                  icon: Icons.qr_code,
                  label: '材料编码',
                  value: code,
                ),
                const Divider(height: 1, color: MaterialUiStyle.cardBorder),
                MaterialInfoLine(
                  icon: Icons.category_outlined,
                  label: '材料类型',
                  value: material.materialType,
                ),
                const Divider(height: 1, color: MaterialUiStyle.cardBorder),
                MaterialInfoLine(
                  icon: Icons.straighten,
                  label: '单位',
                  value: unit,
                ),
                const Divider(height: 1, color: MaterialUiStyle.cardBorder),
                MaterialInfoLine(
                  icon: Icons.business_outlined,
                  label: '供应商',
                  value: _present(material.supplier),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          MaterialSectionCard(
            title: '材料描述',
            icon: Icons.description_outlined,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: MaterialUiStyle.fieldBg,
                border: Border.all(color: MaterialUiStyle.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _present(fixMaybeDecoded(material.description)),
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.9,
                  color: MaterialUiStyle.secondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 11),
          MaterialSectionCard(
            title: '记录时间',
            icon: Icons.schedule,
            child: Column(
              children: [
                MaterialInfoLine(
                  icon: Icons.calendar_today_outlined,
                  label: '创建时间',
                  value: created,
                ),
                MaterialInfoLine(
                  icon: Icons.update,
                  label: '更新时间',
                  value: updated,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.material,
    required this.code,
    required this.unit,
  });
  final DentalMaterial material;
  final String code;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: MaterialUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 47,
                height: 47,
                decoration: BoxDecoration(
                  color: MaterialUiStyle.accent,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: Colors.white,
                  size: 27,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      material.materialName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: MaterialUiStyle.text,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '材料编码 · $code',
                      style: const TextStyle(
                        fontSize: 11,
                        color: MaterialUiStyle.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Chip(
                icon: Icons.category_outlined,
                text: material.materialType,
                accent: true,
              ),
              _Chip(icon: Icons.straighten, text: '单位：$unit'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text, this.accent = false});
  final IconData icon;
  final String text;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final color =
        accent ? MaterialUiStyle.accentDeep : MaterialUiStyle.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: accent ? MaterialUiStyle.accentSoft : MaterialUiStyle.pageBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text, style: TextStyle(fontSize: 10, color: color)),
          ),
        ],
      ),
    );
  }
}

String _present(String? value) {
  if (value == null || value.trim().isEmpty) return '未填写';
  return value;
}

Future<bool> confirmDeleteMaterial(
  BuildContext context,
  DentalMaterial material,
) {
  final code = material.materialCode;
  final details = [
    material.materialName,
    if (code != null && code.isNotEmpty) code,
    material.materialType,
    material.unit ?? '未设置',
  ].join(' · ');
  return ModernDeleteDialogManager.show(
    context,
    title: '删除材料',
    message: '您确定要删除材料"${material.materialName}"吗？此操作不可撤销。',
    itemType: '库存材料',
    itemName: details,
    icon: Icons.inventory_2_rounded,
    accentColor: AppTheme.errorColor,
  );
}
