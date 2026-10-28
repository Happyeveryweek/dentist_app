import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/material.dart';
import '../../../providers/material_provider.dart';
import '../../../utils/app_logger.dart';
import 'purchase_ui_style.dart';

/// 采购项目只在确认后带入材料；取消保留原项目内容。
class PurchaseMaterialPicker extends StatefulWidget {
  const PurchaseMaterialPicker({super.key, this.selectedMaterialId});

  final int? selectedMaterialId;

  static Future<DentalMaterial?> show(
    BuildContext context, {
    int? selectedMaterialId,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    return showModalBottomSheet<DentalMaterial>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (_) => PurchaseMaterialPicker(selectedMaterialId: selectedMaterialId),
    );
  }

  @override
  State<PurchaseMaterialPicker> createState() => _PurchaseMaterialPickerState();
}

class _PurchaseMaterialPickerState extends State<PurchaseMaterialPicker> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  List<DentalMaterial> _materials = [];
  List<DentalMaterial> _filtered = [];
  DentalMaterial? _selected;
  bool _loading = true;
  bool _searching = false;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _loadMaterials();
  }

  Future<void> _loadMaterials() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final provider = context.read<MaterialProvider>();
      if (!await provider.ensureReady()) {
        if (mounted) setState(() => _error = '材料库正在初始化，请稍后重试');
        return;
      }
      final materials = await provider.getAllMaterials();
      if (!mounted) return;
      setState(() {
        _materials = materials;
        _filtered = List.from(materials);
        for (final material in materials) {
          if (widget.selectedMaterialId != null &&
              material.id == widget.selectedMaterialId) {
            _selected = material;
            break;
          }
        }
      });
    } catch (e) {
      AppLogger.info('加载材料失败: $e');
      if (mounted) setState(() => _error = '加载材料失败，请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _search(String input) async {
    final request = ++_requestId;
    final query = input.trim();
    setState(() {
      _searching = query.isNotEmpty;
      if (query.isEmpty) _filtered = List.from(_materials);
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    if (query.isEmpty) return;

    List<DentalMaterial> results;
    try {
      // 保留现有数据源／缓存搜索与本地回退，只接收最新输入的结果。
      results = await context.read<MaterialProvider>().searchMaterials(query);
    } catch (e) {
      AppLogger.info('搜索材料失败: $e');
      final keyword = query.toLowerCase();
      results =
          _materials
              .where(
                (material) => [
                  material.materialName,
                  material.materialCode ?? '',
                  material.supplier ?? '',
                ].any((text) => text.toLowerCase().contains(keyword)),
              )
              .toList();
    }
    if (!mounted || request != _requestId) return;
    setState(() {
      _filtered = results;
      _searching = false;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _search('');
  }

  void _close([DentalMaterial? material]) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(material);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder:
          (context, constraints) => Padding(
            padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
            child: SizedBox(
              height: (constraints.maxHeight - media.viewInsets.bottom) * .88,
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    _heading(compact: media.viewInsets.bottom > 0),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: TextField(
                        controller: _searchController,
                        enabled: !_loading && _error == null,
                        cursorColor: PurchaseUiStyle.accent,
                        style: const TextStyle(
                          fontSize: 13,
                          color: PurchaseUiStyle.pickerText,
                        ),
                        decoration: InputDecoration(
                          hintText: '搜索名称、编码或供应商',
                          hintStyle: const TextStyle(
                            color: PurchaseUiStyle.pickerMuted,
                          ),
                          prefixIcon: const Icon(
                            Icons.search,
                            color: PurchaseUiStyle.pickerMuted,
                            size: 21,
                          ),
                          suffixIcon:
                              _searchController.text.isEmpty
                                  ? null
                                  : IconButton(
                                    tooltip: '清空搜索',
                                    onPressed: _clearSearch,
                                    icon: const Icon(
                                      Icons.cancel_outlined,
                                      size: 18,
                                      color: PurchaseUiStyle.pickerMuted,
                                    ),
                                  ),
                          filled: true,
                          fillColor: PurchaseUiStyle.fieldBg,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          enabledBorder: _inputBorder(
                            PurchaseUiStyle.pickerBorder,
                          ),
                          disabledBorder: _inputBorder(
                            PurchaseUiStyle.pickerBorder,
                          ),
                          focusedBorder: _inputBorder(PurchaseUiStyle.accent),
                          border: _inputBorder(PurchaseUiStyle.pickerBorder),
                        ),
                        onChanged: _search,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _searching
                                  ? '正在搜索材料…'
                                  : _searchController.text.trim().isEmpty
                                  ? '材料库 · ${_materials.length} 项'
                                  : '找到 ${_filtered.length} 项材料',
                              style: const TextStyle(
                                fontSize: 11,
                                color: PurchaseUiStyle.pickerMuted,
                              ),
                            ),
                          ),
                          const Text(
                            '单次选择 1 项',
                            style: TextStyle(
                              fontSize: 10,
                              color: PurchaseUiStyle.pickerMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: _list()),
                    _footer(compact: media.viewInsets.bottom > 0),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  OutlineInputBorder _inputBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: BorderSide(color: color),
  );

  Widget _heading({required bool compact}) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 0, 12, 16),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: PurchaseUiStyle.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.inventory_2_outlined,
            color: PurchaseUiStyle.accent,
            size: 23,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '选择材料',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: PurchaseUiStyle.pickerText,
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 4),
                const Text(
                  '从材料库选择，自动带入采购项目信息',
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.7,
                    color: PurchaseUiStyle.pickerMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: '关闭选择材料',
          onPressed: _close,
          style: IconButton.styleFrom(
            backgroundColor: PurchaseUiStyle.fieldBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          icon: const Icon(
            Icons.close,
            color: PurchaseUiStyle.pickerMuted,
            size: 20,
          ),
        ),
      ],
    ),
  );

  Widget _list() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: PurchaseUiStyle.accent),
      );
    }
    if (_error case final error?) {
      return _message(Icons.error_outline, error, '重试', _loadMaterials);
    }
    if (_filtered.isEmpty) {
      if (_searching) {
        return const Center(
          child: CircularProgressIndicator(color: PurchaseUiStyle.accent),
        );
      }
      return _searchController.text.trim().isEmpty
          ? _message(Icons.inventory_2_outlined, '暂无材料', null, null)
          : _message(Icons.search_off, '没有找到匹配的材料', '清空搜索', _clearSearch);
    }
    return Scrollbar(
      controller: _scrollController,
      child: ListView.separated(
        controller: _scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
        itemCount: _filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) => _row(_filtered[index], index),
      ),
    );
  }

  Widget _message(
    IconData icon,
    String text,
    String? action,
    VoidCallback? onTap,
  ) => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        Icon(icon, size: 32, color: PurchaseUiStyle.pickerMuted),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            color: PurchaseUiStyle.pickerMuted,
          ),
        ),
        if (action != null)
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: PurchaseUiStyle.accent,
            ),
            child: Text(action),
          ),
      ],
    ),
  );

  Widget _row(DentalMaterial material, int index) {
    final selected =
        identical(material, _selected) ||
        material.id != null && material.id == _selected?.id;
    final details = [
      material.materialCode,
      material.specification,
    ].whereType<String>().where((text) => text.trim().isNotEmpty).join(' · ');
    final unit = material.unit ?? '个';
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? PurchaseUiStyle.accentSoft : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color:
                selected
                    ? PurchaseUiStyle.pickerSelectedBorder
                    : PurchaseUiStyle.pickerBorder,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('purchase-material-${material.id ?? index}'),
          onTap: () => setState(() => _selected = material),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 39,
                  height: 43,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : PurchaseUiStyle.fieldBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.inventory_2_outlined,
                    size: 23,
                    color:
                        selected
                            ? PurchaseUiStyle.accent
                            : PurchaseUiStyle.pickerMuted,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            material.materialName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: PurchaseUiStyle.pickerText,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: PurchaseUiStyle.fieldBg,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              material.materialType,
                              style: const TextStyle(
                                fontSize: 9,
                                color: PurchaseUiStyle.pickerMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (details.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            details,
                            style: const TextStyle(
                              fontSize: 10,
                              color: PurchaseUiStyle.pickerMuted,
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text:
                                        '¥${material.defaultPrice.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: PurchaseUiStyle.pickerPrice,
                                    ),
                                  ),
                                  TextSpan(
                                    text: ' / $unit',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: PurchaseUiStyle.pickerMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '库存 ${material.stockQuantity} $unit',
                              style: const TextStyle(
                                fontSize: 9,
                                color: PurchaseUiStyle.pickerMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 21,
                  color:
                      selected
                          ? PurchaseUiStyle.accent
                          : PurchaseUiStyle.pickerBorder,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer({required bool compact}) {
    final selected = _selected;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 11, 18, 16),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: PurchaseUiStyle.pickerBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            selected == null
                ? '选择材料后，可自动带入名称、单价与单位'
                : '已选 ${selected.materialName} · ${selected.unit ?? '个'} · 默认单价 ¥${selected.defaultPrice.toStringAsFixed(2)}',
            maxLines: compact ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              height: 1.8,
              color:
                  selected == null
                      ? PurchaseUiStyle.pickerMuted
                      : PurchaseUiStyle.accent,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _close,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PurchaseUiStyle.pickerMuted,
                    backgroundColor: PurchaseUiStyle.fieldBg,
                    side: const BorderSide(color: PurchaseUiStyle.pickerBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    minimumSize: const Size(0, 46),
                  ),
                  child: const Text('取消', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: selected == null ? null : () => _close(_selected),
                  style: FilledButton.styleFrom(
                    backgroundColor: PurchaseUiStyle.accent,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: PurchaseUiStyle.pickerDisabled,
                    disabledForegroundColor: PurchaseUiStyle.pickerMuted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    minimumSize: const Size(0, 46),
                  ),
                  child: const Text('使用所选材料', style: TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}
