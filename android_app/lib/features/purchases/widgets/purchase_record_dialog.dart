import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../../models/purchase_record.dart';
import '../../../models/purchase_item.dart';
import '../../../providers/purchase_provider.dart';
import '../../../providers/material_provider.dart';
import '../../../providers/user_provider.dart';
import 'purchase_item_dialog.dart';
import 'purchase_item_row.dart';
import 'purchase_ui_style.dart';
import '../services/purchase_amount_formatter.dart';
import '../../../widgets/toast_manager.dart';
import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/modern_date_picker.dart';
import '../../../utils/datetime_formatter.dart';
import '../../../utils/app_logger.dart';

class PurchaseRecordDialog extends StatefulWidget {
  final PurchaseRecord? record;

  const PurchaseRecordDialog({super.key, this.record});

  /// 列表 FAB：整页添加
  static Future<bool?> openAddPage(BuildContext context) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (context) => const PurchaseRecordDialog()),
    );
  }

  /// 详情顶栏：整页编辑
  static Future<bool?> openEditPage(
    BuildContext context, {
    required PurchaseRecord record,
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => PurchaseRecordDialog(record: record),
      ),
    );
  }

  @override
  State<PurchaseRecordDialog> createState() => _PurchaseRecordDialogState();
}

class _PurchaseRecordDialogState extends State<PurchaseRecordDialog>
    with ReplicaFormMixin<PurchaseRecordDialog> {
  PurchaseRecord get _record {
    final record = widget.record;
    if (record == null) {
      throw Exception('采购记录不能为空');
    }
    return record;
  }

  int get _recordId {
    final id = _record.id;
    if (id == null) {
      throw Exception('采购记录ID无效');
    }
    return id;
  }

  final _formKey = GlobalKey<FormState>();
  final _purchaseDateController = TextEditingController();
  final _supplierController = TextEditingController();
  final _notesController = TextEditingController();
  final _doctorController = TextEditingController();

  List<PurchaseItem> _purchaseItems = [];
  bool _isEditing = false;
  bool _isSaving = false;
  bool _loadingItems = false;
  bool _itemsLoadFailed = false;

  @override
  void initState() {
    super.initState();
    final original = widget.record;
    initializeReplicaEdit(
      childTables: const {'purchase_items'},
      displayedRows: {
        if (original != null && original.id != null)
          'purchase_records:${original.id}': original.toMap(),
      },
    );
    _isEditing = widget.record != null;
    _initializeControllers();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isEditing || _notesController.text.trim().isNotEmpty) {
        return;
      }
      _notesController.text =
          '${DateFormat('yyyyMMdd').format(DateTime.now())}采购单';
    });
    _loadMaterials();
    if (_isEditing) {
      _loadPurchaseItems();
    }
  }

  void _initializeControllers() {
    if (_isEditing) {
      final record = _record;
      _purchaseDateController.text = DateFormat(
        'yyyy-MM-dd',
      ).format(record.purchaseDate);
      _supplierController.text = record.supplier ?? '';
      _notesController.text = record.notes ?? '';
      _doctorController.text = record.doctor ?? '';
    } else {
      _purchaseDateController.text = DateFormat(
        'yyyy-MM-dd',
      ).format(DateTime.now());
      _notesController.text =
          '${DateFormat('yyyyMMdd').format(DateTime.now())}采购单';
      _setDefaultDoctorName();
    }
  }

  void _setDefaultDoctorName() {
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final currentUser = userProvider.currentUser;

      final doctorName = currentUser?.doctor;
      if (doctorName != null && doctorName.isNotEmpty) {
        _doctorController.text = doctorName;
        AppLogger.info('设置采购医生默认值: $doctorName');
      } else {
        AppLogger.info('当前用户未设置医生姓名，采购医生字段保持为空');
      }
    } catch (e) {
      AppLogger.info('设置采购医生默认值失败: $e');
    }
  }

  Future<void> _loadMaterials() async {
    try {
      final materialProvider = Provider.of<MaterialProvider>(
        context,
        listen: false,
      );
      await materialProvider.getAllMaterials();
    } catch (e) {
      AppLogger.info('加载材料失败: $e');
    }
  }

  Future<void> _loadPurchaseItems() async {
    if (!_isEditing) return;
    setState(() {
      _loadingItems = true;
      _itemsLoadFailed = false;
    });

    try {
      final purchaseProvider = Provider.of<PurchaseProvider>(
        context,
        listen: false,
      );
      final items = await purchaseProvider.getPurchaseItemsByRecordId(
        _recordId,
      );
      if (!mounted) return;
      setState(() {
        _purchaseItems = items;
      });
    } catch (e) {
      AppLogger.info('加载采购项目失败: $e');
      if (mounted) setState(() => _itemsLoadFailed = true);
    } finally {
      if (mounted) setState(() => _loadingItems = false);
    }
  }

  Future<void> _addPurchaseItem() async {
    final result = await PurchaseItemDialog.show(
      context,
      persistImmediately: false,
    );

    if (result != null) {
      final newItem = result.copyWith(
        id: null,
        purchaseRecordId: null,
        createdAt: DateTimeFormatter.nowLocal(),
        updatedAt: DateTimeFormatter.nowLocal(),
      );

      setState(() {
        _purchaseItems.add(newItem);
        _purchaseItems.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      });

      AppLogger.info('🔄 添加采购项目到内存: ${newItem.materialName}');
      _debugPurchaseItems();
    }
  }

  Future<void> _editPurchaseItem(PurchaseItem item, int index) async {
    final result = await PurchaseItemDialog.show(
      context,
      item: item,
      isEditing: true,
      purchaseRecordId: item.purchaseRecordId,
      persistImmediately: false,
    );

    if (result != null) {
      setState(() {
        if (index >= 0 && index < _purchaseItems.length) {
          _purchaseItems[index] = result;
        } else {
          final found = _purchaseItems.indexWhere(
            (element) => identical(element, item) || element.id == item.id,
          );
          if (found != -1) {
            _purchaseItems[found] = result;
          }
        }
      });
    }
  }

  void _removePurchaseItem(PurchaseItem item) {
    setState(() {
      _purchaseItems.remove(item);
    });
    AppLogger.info('🗑️ 从内存中移除采购项目: ${item.materialName}');
  }

  bool _validatePurchaseItems() {
    if (_purchaseItems.isEmpty) {
      return false;
    }

    for (int i = 0; i < _purchaseItems.length; i++) {
      final item = _purchaseItems[i];
      if (item.materialName.isEmpty || item.quantity <= 0) {
        AppLogger.info('❌ 采购项目 ${i + 1} 数据无效: ${item.materialName}');
        return false;
      }

      if (item.id != null) {
        AppLogger.info('⚠️ 警告：采购项目 ${i + 1} 已有ID: ${item.id}');
      }
    }

    return true;
  }

  InputDecoration _inputDecoration({String? hintText, Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(
        color: Color(0xFF9CA3AF),
        fontWeight: FontWeight.w600,
        fontSize: 14.5,
      ),
      filled: true,
      fillColor: PurchaseUiStyle.fieldBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: PurchaseUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: PurchaseUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PurchaseUiStyle.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
      ),
      suffixIcon: suffixIcon,
    );
  }

  Widget _fieldLabel(String text, {IconData? icon, bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: const Color(0xFF9CA3AF)),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF9CA3AF),
            ),
          ),
          if (required)
            const Text(
              ' *',
              style: TextStyle(
                color: Color(0xFFDC2626),
                fontWeight: FontWeight.w800,
                fontSize: 11.5,
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required IconData icon,
    required String title,
    String? hint,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: PurchaseUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: PurchaseUiStyle.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 16, color: PurchaseUiStyle.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (hint != null)
                Text(
                  hint,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PurchaseUiStyle.pageBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        elevation: 0,
        centerTitle: true,
        title: Text(
          _isEditing ? '编辑采购记录' : '添加采购记录',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                14,
                12,
                14,
                20 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    _sectionCard(
                      icon: Icons.shopping_cart_outlined,
                      title: '基本信息',
                      hint: _isEditing ? '#$_recordId' : '主记录字段',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel(
                            '采购日期',
                            icon: Icons.calendar_today_outlined,
                            required: true,
                          ),
                          TextFormField(
                            controller: _purchaseDateController,
                            readOnly: true,
                            decoration: _inputDecoration(
                              suffixIcon: IconButton(
                                icon: const Icon(
                                  Icons.calendar_month_outlined,
                                  color: PurchaseUiStyle.accent,
                                ),
                                onPressed: _pickPurchaseDate,
                              ),
                            ),
                            onTap: _pickPurchaseDate,
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return '请选择采购日期';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          _fieldLabel(
                            '供应商',
                            icon: Icons.business_outlined,
                            required: true,
                          ),
                          TextFormField(
                            controller: _supplierController,
                            decoration: _inputDecoration(hintText: '请输入供应商'),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return '请输入供应商名称';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 10),
                          _fieldLabel('采购医生', icon: Icons.person_outline),
                          TextFormField(
                            controller: _doctorController,
                            decoration: _inputDecoration(hintText: '请输入采购医生'),
                          ),
                          const SizedBox(height: 10),
                          _fieldLabel('备注', icon: Icons.sticky_note_2_outlined),
                          TextFormField(
                            controller: _notesController,
                            maxLines: 2,
                            decoration: _inputDecoration(hintText: '可选备注'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildItemsSection(),
                    const SizedBox(height: 8),
                    _buildSumBar(),
                  ],
                ),
              ),
            ),
          ),
          _buildFixedFooter(),
        ],
      ),
    );
  }

  Future<void> _pickPurchaseDate() async {
    final date = await showPickerSheet<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return ModernDatePickerDialog(
          accentColor: PurchaseUiStyle.accent,
          initialDate:
              DateTime.tryParse(_purchaseDateController.text) ??
              (_isEditing ? _record.purchaseDate : DateTime.now()),
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          title: '选择采购日期',
        );
      },
    );
    if (date != null && mounted) {
      setState(() {
        _purchaseDateController.text = DateFormat('yyyy-MM-dd').format(date);
      });
    }
  }

  Widget _buildItemsSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: PurchaseUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '采购项目 (${_purchaseItems.length})',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Material(
                color: PurchaseUiStyle.accent,
                borderRadius: BorderRadius.circular(10),
                elevation: 2,
                shadowColor: PurchaseUiStyle.accent.withValues(alpha: 0.35),
                child: InkWell(
                  onTap:
                      _loadingItems || _itemsLoadFailed
                          ? null
                          : _addPurchaseItem,
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 16, color: Colors.white),
                        SizedBox(width: 2),
                        Text(
                          '添加项目',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loadingItems)
            const Center(child: CircularProgressIndicator())
          else if (_itemsLoadFailed)
            Column(
              children: [
                const Text('采购明细读取失败，请重试'),
                TextButton(
                  onPressed: _loadPurchaseItems,
                  child: const Text('重试'),
                ),
              ],
            )
          else if (_purchaseItems.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB), width: 1.5),
              ),
              child: const Text(
                '暂无采购项目\n点击「添加项目」用底部表单填写',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF9CA3AF),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                ),
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < _purchaseItems.length; i++)
                  PurchaseItemRow(
                    item: _purchaseItems[i],
                    onEdit: () => _editPurchaseItem(_purchaseItems[i], i),
                    onDelete: () => _removePurchaseItem(_purchaseItems[i]),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildSumBar() {
    final totalQty = _purchaseItems.fold<int>(
      0,
      (sum, item) => sum + item.quantity,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: PurchaseUiStyle.accentSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PurchaseUiStyle.totalGreenBorder),
      ),
      child: Row(
        children: [
          const Text(
            '预估合计 (自动)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: PurchaseUiStyle.accentDeep,
            ),
          ),
          const Spacer(),
          Text(
            '¥${_calculateTotalAmount()} · $totalQty 件',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: PurchaseUiStyle.accentDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFixedFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00F3F5F9), Color(0xFFF3F5F9), Color(0xFFF3F5F9)],
          stops: [0.0, 0.28, 1.0],
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            height: 48,
            child: OutlinedButton(
              onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF4B5563),
                side: const BorderSide(color: Color(0xFFE5E7EB), width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                '取消',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed:
                    _isSaving || _loadingItems || _itemsLoadFailed
                        ? null
                        : _savePurchaseRecord,
                style: ElevatedButton.styleFrom(
                  backgroundColor: PurchaseUiStyle.accent,
                  foregroundColor: Colors.white,
                  elevation: 4,
                  shadowColor: PurchaseUiStyle.accent.withValues(alpha: 0.35),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child:
                    _isSaving
                        ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                        : Text(
                          _isEditing ? '更新' : '添加',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _calculateTotalAmount() {
    final totalAmount = _purchaseItems.fold<double>(
      0.0,
      (sum, item) => sum + item.totalPrice,
    );
    return PurchaseAmountFormatter.format(totalAmount);
  }

  Future<void> _savePurchaseRecord() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    if (_loadingItems || _itemsLoadFailed) return;
    if (_isEditing && _purchaseItems.isEmpty) {
      final confirmed = await DeleteConfirmDialogManager.show(
        context,
        title: '删除空采购单？',
        message: '已移除所有采购明细，保存将同时删除这张采购单。',
        confirmText: '删除采购单',
      );
      if (!confirmed || !mounted) return;
      final provider = context.read<PurchaseProvider>();
      final deleted = await provider.deletePurchaseRecord(_recordId);
      if (deleted == 0) throw StateError('采购单不存在或未删除');
      if (!mounted) return;
      SuccessToastManager.show(context, message: '采购明细及采购单已删除');
      Navigator.of(context).pop(true);
      return;
    }
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    if (!_validatePurchaseItems()) {
      SuccessToastManager.showError(context, message: '请添加至少一个有效的采购项目');
      return;
    }

    setState(() => _isSaving = true);
    try {
      final purchaseProvider = Provider.of<PurchaseProvider>(
        context,
        listen: false,
      );

      final totalQuantity = _purchaseItems.fold<int>(
        0,
        (sum, item) => sum + item.quantity,
      );
      final totalAmount = _purchaseItems.fold<double>(
        0.0,
        (sum, item) => sum + item.totalPrice,
      );

      final purchaseRecord = PurchaseRecord(
        id: widget.record?.id,
        purchaseDate: DateTimeFormatter.fromDbString(
          '${_purchaseDateController.text} 00:00:00',
        ),
        totalQuantity: totalQuantity,
        totalAmount: totalAmount,
        supplier: _supplierController.text.trim(),
        notes:
            _notesController.text.trim().isEmpty
                ? null
                : _notesController.text.trim(),
        doctor:
            _doctorController.text.trim().isEmpty
                ? null
                : _doctorController.text.trim(),
        createdAt:
            _isEditing ? _record.createdAt : DateTimeFormatter.nowLocal(),
        updatedAt: DateTimeFormatter.nowLocal(),
      );

      if (boundReplicaSession != null) {
        await purchaseProvider.savePurchaseAggregate(
          purchaseRecord,
          _purchaseItems,
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
        SuccessToastManager.show(context, message: '采购记录保存成功');
        return;
      }
      int recordId;
      int success;

      if (_isEditing) {
        success = await purchaseProvider.updatePurchaseRecord(purchaseRecord);
        recordId = _recordId;
      } else {
        final newRecordId = await purchaseProvider.addPurchaseRecord(
          purchaseRecord,
        );
        recordId = newRecordId;
        success = newRecordId;
      }

      if (success > 0 && recordId > 0) {
        AppLogger.info('🔄 采购记录保存成功，ID: $recordId');

        if (_isEditing) {
          AppLogger.info('🔧 编辑模式：智能处理采购项目...');

          final existingItems = await purchaseProvider
              .getPurchaseItemsByRecordId(recordId);
          final existingItemsMap = {
            for (var item in existingItems) item.id: item,
          };

          for (final currentItem in _purchaseItems) {
            if (currentItem.id == null) {
              AppLogger.info('➕ 新增项目: ${currentItem.materialName}');
              final newItem = PurchaseItem(
                purchaseRecordId: recordId,
                materialId: currentItem.materialId,
                materialName: currentItem.materialName,
                quantity: currentItem.quantity,
                unitPrice: currentItem.unitPrice,
                totalPrice: currentItem.totalPrice,
                unit: currentItem.unit,
                createdAt: DateTimeFormatter.nowLocal(),
                updatedAt: DateTimeFormatter.nowLocal(),
              );
              await purchaseProvider.addPurchaseItem(newItem);
            } else if (existingItemsMap.containsKey(currentItem.id)) {
              final existingItem = existingItemsMap[currentItem.id];
              if (existingItem == null) continue;
              bool hasChanged =
                  existingItem.materialName != currentItem.materialName ||
                  existingItem.quantity != currentItem.quantity ||
                  existingItem.unitPrice != currentItem.unitPrice ||
                  existingItem.totalPrice != currentItem.totalPrice ||
                  existingItem.unit != currentItem.unit ||
                  existingItem.materialId != currentItem.materialId;

              if (hasChanged) {
                AppLogger.info('✏️ 更新项目: ${currentItem.materialName}');
                final updatedItem = PurchaseItem(
                  id: currentItem.id,
                  purchaseRecordId: recordId,
                  materialId: currentItem.materialId,
                  materialName: currentItem.materialName,
                  quantity: currentItem.quantity,
                  unitPrice: currentItem.unitPrice,
                  totalPrice: currentItem.totalPrice,
                  unit: currentItem.unit,
                  createdAt: existingItem.createdAt,
                  updatedAt: DateTimeFormatter.nowLocal(),
                );
                await purchaseProvider.updatePurchaseItem(updatedItem);
              } else {
                AppLogger.info('⏭️ 跳过未修改的项目: ${currentItem.materialName}');
              }
            }
          }

          final currentItemIds =
              _purchaseItems
                  .where((item) => item.id != null)
                  .map((item) => item.id)
                  .whereType<int>()
                  .toSet();
          for (final existingItem in existingItems) {
            final existingItemId = existingItem.id;
            if (existingItemId != null &&
                !currentItemIds.contains(existingItemId)) {
              AppLogger.info('🗑️ 删除已移除的项目: ${existingItem.materialName}');
              await purchaseProvider.deletePurchaseItem(
                existingItemId,
                purchaseRecordId: recordId,
              );
            }
          }
        } else {
          AppLogger.info('🔄 新增模式：添加所有 ${_purchaseItems.length} 个采购项目...');
          for (final item in _purchaseItems) {
            final purchaseItem = PurchaseItem(
              purchaseRecordId: recordId,
              materialId: item.materialId,
              materialName: item.materialName,
              quantity: item.quantity,
              unitPrice: item.unitPrice,
              totalPrice: item.totalPrice,
              unit: item.unit,
              createdAt: DateTimeFormatter.nowLocal(),
              updatedAt: DateTimeFormatter.nowLocal(),
            );
            await purchaseProvider.addPurchaseItem(purchaseItem);
          }
        }

        if (mounted) {
          Navigator.of(context).pop(true);
          SuccessToastManager.show(
            context,
            message: _isEditing ? '采购记录已更新' : '采购记录已添加',
          );
        }
      } else {
        if (mounted) {
          SuccessToastManager.showError(context, message: '保存失败');
        }
      }
    } catch (e) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '保存失败: $e');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _purchaseDateController.dispose();
    _supplierController.dispose();
    _notesController.dispose();
    _doctorController.dispose();
    super.dispose();
  }

  void _debugPurchaseItems() {
    AppLogger.info('🔍 调试采购项目数据:');
    AppLogger.info('总数量: ${_purchaseItems.length}');

    for (int i = 0; i < _purchaseItems.length; i++) {
      final item = _purchaseItems[i];
      AppLogger.info('项目 ${i + 1}:');
      AppLogger.info('  ID: ${item.id}');
      AppLogger.info('  材料名称: ${item.materialName}');
      AppLogger.info('  数量: ${item.quantity}');
      AppLogger.info('  单价: ${item.unitPrice}');
      AppLogger.info('  采购记录ID: ${item.purchaseRecordId}');
      AppLogger.info('  ---');
    }
  }
}
