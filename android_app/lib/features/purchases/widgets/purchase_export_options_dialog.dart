import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'purchase_ui_style.dart';

/// 采购记录导出内容选择面板；只返回原有三个选项。
class PurchaseExportOptionsDialog extends StatefulWidget {
  const PurchaseExportOptionsDialog({
    super.key,
    required this.recordId,
    required this.purchaseDate,
  });

  final int recordId;
  final DateTime purchaseDate;

  static Future<Map<String, bool>?> show(
    BuildContext context, {
    required int recordId,
    required DateTime purchaseDate,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<Map<String, bool>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => PurchaseExportOptionsDialog(
            recordId: recordId,
            purchaseDate: purchaseDate,
          ),
    );
  }

  @override
  State<PurchaseExportOptionsDialog> createState() =>
      _PurchaseExportOptionsDialogState();
}

class _PurchaseExportOptionsDialogState
    extends State<PurchaseExportOptionsDialog> {
  final Map<String, bool> _exportOptions = {
    'purchaseRecord': false,
    'purchaseSummary': true,
    'purchaseDetails': true,
  };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder:
          (context, constraints) => ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * .9),
            child: Material(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 32,
                      child: Center(
                        child: Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                            color: PurchaseUiStyle.fieldBorder,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                    _header(),
                    const Divider(height: 1, color: PurchaseUiStyle.cardBorder),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 17, 20, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              '选择要包含在图片中的内容',
                              style: TextStyle(
                                fontSize: 11,
                                color: PurchaseUiStyle.pickerPrice,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _option(
                              'purchaseRecord',
                              '采购记录基本信息',
                              '记录 ID、日期、供应商、备注等',
                              Icons.description_outlined,
                            ),
                            const SizedBox(height: 10),
                            _option(
                              'purchaseSummary',
                              '采购汇总统计',
                              '总数量、总金额、项目数等',
                              Icons.assessment_outlined,
                            ),
                            const SizedBox(height: 10),
                            _option(
                              'purchaseDetails',
                              '采购项目明细',
                              '材料名称、数量、单价、总价等',
                              Icons.list_alt_outlined,
                            ),
                          ],
                        ),
                      ),
                    ),
                    _footer(),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 12, 20),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (MediaQuery.textScalerOf(context).scale(1) < 1.6) ...[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: PurchaseUiStyle.accentSoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.image_outlined,
              size: 23,
              color: PurchaseUiStyle.accentDeep,
            ),
          ),
          const SizedBox(width: 11),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '导出采购记录',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: PurchaseUiStyle.pickerText,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '采购记录 #${widget.recordId} · '
                '${DateFormat('yyyy-MM-dd').format(widget.purchaseDate)}',
                style: const TextStyle(
                  fontSize: 10,
                  color: PurchaseUiStyle.pickerMuted,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: '关闭导出选项',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close, color: PurchaseUiStyle.pickerMuted),
        ),
      ],
    ),
  );

  Widget _option(String key, String title, String subtitle, IconData icon) {
    final selected = _exportOptions[key] == true;
    return Material(
      color: selected ? PurchaseUiStyle.exportSelectedBg : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color:
              selected
                  ? PurchaseUiStyle.pickerSelectedBorder
                  : PurchaseUiStyle.fieldBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        key: ValueKey('purchase-export-$key'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        activeColor: PurchaseUiStyle.accent,
        checkColor: Colors.white,
        side: const BorderSide(color: PurchaseUiStyle.pickerMuted),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: PurchaseUiStyle.pickerText,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            subtitle,
            style: const TextStyle(
              fontSize: 10,
              color: PurchaseUiStyle.pickerMuted,
            ),
          ),
        ),
        secondary: Container(
          width: 32,
          height: 35,
          decoration: BoxDecoration(
            color:
                selected ? PurchaseUiStyle.accentSoft : PurchaseUiStyle.fieldBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            icon,
            size: 20,
            color:
                selected
                    ? PurchaseUiStyle.accentDeep
                    : PurchaseUiStyle.pickerMuted,
          ),
        ),
        value: selected,
        onChanged:
            (value) => setState(() => _exportOptions[key] = value ?? true),
        controlAffinity: ListTileControlAffinity.trailing,
      ),
    );
  }

  Widget _footer() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.check_circle_outline,
              color: PurchaseUiStyle.accent,
              size: 14,
            ),
            const SizedBox(width: 5),
            Text(
              '已选择 ${_exportOptions.values.where((value) => value).length} 项内容',
              style: const TextStyle(
                fontSize: 10,
                color: PurchaseUiStyle.pickerPrice,
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PurchaseUiStyle.pickerPrice,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: PurchaseUiStyle.fieldBorder),
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: PurchaseUiStyle.accent,
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed:
                      () => Navigator.of(
                        context,
                      ).pop(Map<String, bool>.of(_exportOptions)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (MediaQuery.textScalerOf(context).scale(1) < 1.6) ...[
                        const Icon(Icons.image_outlined, size: 18),
                        const SizedBox(width: 7),
                      ],
                      const Flexible(child: Text('导出图片')),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
