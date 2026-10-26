import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/material.dart' as material_models;
import '../../../widgets/success_toast.dart';
import 'material_form_field.dart';
import 'material_dropdown_field.dart';

/// 材料详情对话框（只读），布局对齐 materials_dialog_proto/view。
class MaterialDetailDialog extends StatefulWidget {
  final material_models.MaterialInfo material;
  final VoidCallback onEdit;
  final String Function(String?) fixMaybeDecoded;

  const MaterialDetailDialog({
    Key? key,
    required this.material,
    required this.onEdit,
    required this.fixMaybeDecoded,
  }) : super(key: key);

  @override
  State<MaterialDetailDialog> createState() => _MaterialDetailDialogState();
}

class _MaterialDetailDialogState extends State<MaterialDetailDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _supplierCtrl;
  late final TextEditingController _descCtrl;

  material_models.MaterialInfo get material => widget.material;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: material.materialName);
    _codeCtrl = TextEditingController(text: material.materialCode ?? '');
    _priceCtrl =
        TextEditingController(text: material.defaultPrice.toStringAsFixed(2));
    _qtyCtrl = TextEditingController(text: material.stockQuantity.toString());
    _unitCtrl = TextEditingController(text: material.unit ?? '');
    _supplierCtrl = TextEditingController(text: material.supplier ?? '');
    _descCtrl = TextEditingController(
        text: widget.fixMaybeDecoded(material.description ?? ''));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _priceCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    _supplierCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyCode() async {
    final code = material.materialCode?.trim() ?? '';
    if (code.isEmpty) {
      AppToastManager.showError(context, message: '暂无编码可复制');
      return;
    }
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    AppToastManager.showSuccess(context, message: '已复制编码 $code');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
        child: SizedBox(
          width: 640,
          child: Material(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildNote(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: MaterialFormField(
                                controller: _nameCtrl,
                                label: '材料名称',
                                hint: '',
                                icon: Icons.inventory_rounded,
                                isReadOnly: true,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: MaterialFormField(
                                controller: _codeCtrl,
                                label: '材料编码',
                                hint: '',
                                icon: Icons.qr_code_rounded,
                                isReadOnly: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: MaterialDropdownField(
                                value: material.materialType,
                                label: '材料类型',
                                icon: Icons.category_rounded,
                                items: [material.materialType],
                                isReadOnly: true,
                                onChanged: (_) {},
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: MaterialFormField(
                                controller: _priceCtrl,
                                label: '单价 (元)',
                                hint: '',
                                icon: Icons.attach_money_rounded,
                                isReadOnly: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: MaterialFormField(
                                controller: _qtyCtrl,
                                label: '数量',
                                hint: '',
                                icon: Icons.numbers_rounded,
                                isReadOnly: true,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: MaterialFormField(
                                controller: _unitCtrl,
                                label: '单位',
                                hint: '',
                                icon: Icons.straighten_rounded,
                                isReadOnly: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        MaterialFormField(
                          controller: _supplierCtrl,
                          label: '供应商',
                          hint: '',
                          icon: Icons.business_rounded,
                          isReadOnly: true,
                        ),
                        const SizedBox(height: 12),
                        MaterialFormField(
                          controller: _descCtrl,
                          label: '描述',
                          hint: '',
                          icon: Icons.description_rounded,
                          maxLines: 3,
                          isReadOnly: true,
                        ),
                        const SizedBox(height: 12),
                        _buildMeta(),
                      ],
                    ),
                  ),
                ),
                _buildFooter(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      decoration: BoxDecoration(gradient: context.tokens.primaryHeaderGradient),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.onPrimary.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.visibility_rounded,
                color: colors.onPrimary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '查看材料',
                  style: TextStyle(
                    color: colors.onPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '只读详情 · 可复制编码或进入编辑',
                  style: TextStyle(
                    color: colors.onPrimary.withValues(alpha: 0.88),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colors.onPrimary.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '只读',
              style: TextStyle(
                color: colors.onPrimary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.close_rounded, color: colors.onPrimary, size: 20),
            tooltip: '关闭',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildNote() {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.primaryAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '以下字段只读。需要修改请点「编辑」；编码可用「复制编码」快速粘贴。',
        style: TextStyle(fontSize: 11.5, color: tokens.textMuted, height: 1.35),
      ),
    );
  }

  Widget _buildMeta() {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.mutedBackground.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.divider),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '创建于 ${material.formattedCreatedAt}',
              style: TextStyle(fontSize: 11, color: tokens.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              '更新于 ${material.formattedUpdatedAt}',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, color: tokens.textMuted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.divider)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.cardBackground,
            tokens.mutedBackground.withValues(alpha: 0.55),
          ],
        ),
      ),
      child: Row(
        children: [
          const Spacer(),
          TextButton(
            key: const ValueKey('material-detail-close'),
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: tokens.border),
              ),
              foregroundColor: context.colors.onSurface,
            ),
            child: const Text('关闭',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            key: const ValueKey('material-detail-copy'),
            onPressed: _copyCode,
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('复制编码',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.primaryAccent,
              side: BorderSide(
                  color: tokens.primaryAccent.withValues(alpha: 0.45)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            key: const ValueKey('material-detail-edit'),
            onPressed: () {
              Navigator.of(context).pop();
              widget.onEdit();
            },
            icon: const Icon(Icons.edit_rounded, size: 16),
            label: const Text('编辑',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.primaryAccent,
              foregroundColor: tokens.cardBackground,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }
}
