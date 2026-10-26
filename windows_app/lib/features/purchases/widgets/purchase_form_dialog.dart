import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

import '../../../models/purchase_record.dart';
import '../../../models/purchase_item.dart';
import '../../../providers/purchase_provider.dart';
import '../../../providers/material_provider.dart';
import '../../../providers/user_provider.dart';
import '../../../widgets/themed_dialog_shell.dart';
import '../../../widgets/success_toast.dart';
import '../widgets/material_selection_dialog.dart';
import 'purchase_form_basic_info_section.dart';
import 'purchase_form_item_list_section.dart';
import '../../../utils/log_manager.dart';

/// 采购记录表单对话框
/// 用于新增或编辑采购记录
class PurchaseFormDialog extends StatefulWidget {
  final PurchaseRecord? record;
  final VoidCallback? onSaved;
  final List<PurchaseItem> initialItems;
  final Future<List<PurchaseItem>>? pendingItems;

  const PurchaseFormDialog({
    super.key,
    this.record,
    this.onSaved,
    this.initialItems = const [],
    this.pendingItems,
  });

  @override
  State<PurchaseFormDialog> createState() => _PurchaseFormDialogState();
}

class _PurchaseFormDialogState extends State<PurchaseFormDialog>
    with ReplicaFormMixin<PurchaseFormDialog> {
  late TextEditingController _dateController;
  late TextEditingController _supplierController;
  late TextEditingController _doctorController;
  late TextEditingController _notesController;

  final List<Map<String, dynamic>> _purchaseItems = [];
  final List<TextEditingController> _materialNameControllers = [];
  final List<TextEditingController> _quantityControllers = [];
  final List<TextEditingController> _unitPriceControllers = [];
  final List<TextEditingController> _unitControllers = [];

  bool _isLoading = false;
  bool _itemsLoading = false;

  @override
  void initState() {
    super.initState();
    final initialReplicaRow = widget.record;
    initializeReplicaEdit(displayedRows: {
      if (initialReplicaRow != null && initialReplicaRow.id != null)
        'purchase_records:${initialReplicaRow.id}': initialReplicaRow.toMap(),
    });
    final existingRecord = widget.record;
    final isEditing = existingRecord != null;

    _dateController = TextEditingController(
      text: isEditing
          ? DateFormat('yyyy-MM-dd').format(existingRecord.purchaseDate)
          : DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    _supplierController =
        TextEditingController(text: widget.record?.supplier ?? '');

    // 设置医生字段的初始值
    String initialDoctorName = '';
    if (isEditing) {
      initialDoctorName = widget.record?.doctor ?? '';
    } else {
      // 新增模式：通过UserProvider获取当前用户信息作为默认值
      try {
        final userProvider = Provider.of<UserProvider>(context, listen: false);
        final currentUser = userProvider.currentUser;

        final doctorName = currentUser?.doctor;
        if (doctorName != null && doctorName.isNotEmpty) {
          initialDoctorName = doctorName;
        } else if (currentUser != null && currentUser.role == 'doctor') {
          initialDoctorName = currentUser.username;
        }
      } catch (e) {
        LogManager.e('PurchaseFormDialog', '通过UserProvider获取当前用户信息失败',
            error: e);
      }
    }

    _doctorController = TextEditingController(text: initialDoctorName);
    final defaultNotes = '${DateFormat('yyyyMMdd').format(DateTime.now())}采购单';
    _notesController = TextEditingController(
      text: isEditing ? (widget.record?.notes ?? '') : defaultNotes,
    );

    // 有预载则立即展示；无预载时显示加载态，避免误显示「暂无采购项目」。
    _applyItems(widget.initialItems, clearFirst: true);
    final pending = widget.pendingItems;
    final recordId = existingRecord?.id;
    if (_purchaseItems.isEmpty && (pending != null || recordId != null)) {
      _itemsLoading = true;
    }
    if (pending != null) {
      pending.then((items) {
        if (!mounted) return;
        _applyItems(items, clearFirst: true);
        setState(() => _itemsLoading = false);
      }).catchError((Object e, StackTrace st) {
        LogManager.e('PurchaseFormDialog', '加载采购项目失败', error: e);
        if (mounted) setState(() => _itemsLoading = false);
      });
    } else if (isEditing && _purchaseItems.isEmpty) {
      _loadExistingItems();
    }
  }

  void _applyItems(List<PurchaseItem> items, {required bool clearFirst}) {
    if (clearFirst) {
      final oldMaterial =
          List<TextEditingController>.from(_materialNameControllers);
      final oldQty = List<TextEditingController>.from(_quantityControllers);
      final oldPrice = List<TextEditingController>.from(_unitPriceControllers);
      final oldUnit = List<TextEditingController>.from(_unitControllers);
      _purchaseItems.clear();
      _materialNameControllers.clear();
      _quantityControllers.clear();
      _unitPriceControllers.clear();
      _unitControllers.clear();
      // 延后释放，避免仍挂在树上的旧 Controller 被同步 dispose。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in oldMaterial) {
          c.dispose();
        }
        for (final c in oldQty) {
          c.dispose();
        }
        for (final c in oldPrice) {
          c.dispose();
        }
        for (final c in oldUnit) {
          c.dispose();
        }
      });
    }
    for (final item in items) {
      _purchaseItems.add({
        'id': item.id,
        'createdAt': item.createdAt,
        'materialId': item.materialId,
        'materialName': item.materialName,
        'quantity': item.quantity,
        'unitPrice': item.unitPrice,
        'totalPrice': item.totalPrice,
        'unit': item.unit ?? '个',
      });
      _materialNameControllers
          .add(TextEditingController(text: item.materialName));
      _quantityControllers
          .add(TextEditingController(text: item.quantity.toString()));
      _unitPriceControllers.add(TextEditingController(
          text: item.unitPrice == 0.0 ? '' : item.unitPrice.toString()));
      _unitControllers.add(TextEditingController(text: item.unit ?? '个'));
    }
  }

  Future<void> _loadExistingItems() async {
    final existingRecord = widget.record;
    final recordId = existingRecord?.id;
    if (existingRecord == null || recordId == null) {
      LogManager.w('PurchaseFormDialog', '加载采购明细时记录或ID为空');
      if (mounted) setState(() => _itemsLoading = false);
      return;
    }
    if (!_itemsLoading && _purchaseItems.isEmpty) {
      setState(() => _itemsLoading = true);
    }
    try {
      final purchaseProvider =
          Provider.of<PurchaseProvider>(context, listen: false);
      final items = await purchaseProvider.getPurchaseItemsByRecordId(recordId);
      if (!mounted) return;
      _applyItems(items, clearFirst: true);
      setState(() => _itemsLoading = false);
    } catch (e) {
      LogManager.e('PurchaseFormDialog', '加载采购项目失败', error: e);
      if (mounted) setState(() => _itemsLoading = false);
    }
  }

  void _addItem(int index) {
    setState(() {
      _purchaseItems.insert(index, {
        'materialId': null,
        'materialName': '',
        'quantity': 1,
        'unitPrice': 0.0,
        'totalPrice': 0.0,
        'unit': '个',
      });
      _materialNameControllers.insert(index, TextEditingController(text: ''));
      _quantityControllers.insert(index, TextEditingController(text: '1'));
      _unitPriceControllers.insert(index, TextEditingController(text: ''));
      _unitControllers.insert(index, TextEditingController(text: '个'));
    });
  }

  void _removeItem(int index) {
    setState(() {
      _purchaseItems.removeAt(index);
      _materialNameControllers[index].dispose();
      _quantityControllers[index].dispose();
      _unitPriceControllers[index].dispose();
      _unitControllers[index].dispose();
      _materialNameControllers.removeAt(index);
      _quantityControllers.removeAt(index);
      _unitPriceControllers.removeAt(index);
      _unitControllers.removeAt(index);
    });
  }

  void _onMaterialNameChanged(int index, String value) {
    setState(() {
      _purchaseItems[index]['materialName'] = value;
    });
  }

  void _onQuantityChanged(int index, int quantity) {
    setState(() {
      _purchaseItems[index]['quantity'] = quantity;
      _purchaseItems[index]['totalPrice'] =
          quantity * (_purchaseItems[index]['unitPrice'] as double);
    });
  }

  void _onUnitChanged(int index, String value) {
    setState(() {
      _purchaseItems[index]['unit'] = value;
    });
  }

  void _onUnitPriceChanged(int index, double unitPrice) {
    setState(() {
      _purchaseItems[index]['unitPrice'] = unitPrice;
      _purchaseItems[index]['totalPrice'] =
          (_purchaseItems[index]['quantity'] as int) * unitPrice;
    });
  }

  Future<void> _onMaterialSelect(int index) async {
    final selectedMaterial = await MaterialSelectionDialog.show(context);
    if (selectedMaterial != null) {
      setState(() {
        _purchaseItems[index]['materialId'] = selectedMaterial.id;
        _purchaseItems[index]['materialName'] = selectedMaterial.materialName;
        _purchaseItems[index]['unit'] = selectedMaterial.unit ?? '个';
        if (selectedMaterial.defaultPrice > 0) {
          _purchaseItems[index]['unitPrice'] = selectedMaterial.defaultPrice;
          _purchaseItems[index]['totalPrice'] =
              (_purchaseItems[index]['quantity'] as int) *
                  selectedMaterial.defaultPrice;
        }
        _materialNameControllers[index].text = selectedMaterial.materialName;
        _unitControllers[index].text = selectedMaterial.unit ?? '个';
        if (selectedMaterial.defaultPrice > 0) {
          _unitPriceControllers[index].text =
              selectedMaterial.defaultPrice.toString();
        }
      });
    }
  }

  Future<void> _onSave() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    if (_purchaseItems.isEmpty) {
      final recordId = widget.record?.id;
      if (recordId == null) {
        AppToastManager.showError(context, message: '请添加至少一个有效的采购项目');
        return;
      }
      final confirmed = await DeleteConfirmDialogManager.show(context,
          title: '删除空采购单？',
          message: '已移除所有采购明细，保存将同时删除这张采购单。',
          confirmText: '删除采购单');
      if (!confirmed || !mounted) return;
      final deleted =
          await context.read<PurchaseProvider>().deletePurchaseRecord(recordId);
      if (!deleted) throw StateError('采购单不存在或未删除');
      if (!mounted) return;
      AppToastManager.showDelete(context, message: '采购明细及采购单已删除');
      Navigator.of(context).pop(true);
      widget.onSaved?.call();
      return;
    }
    // 验证基本信息
    if (_dateController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('采购日期不能为空'),
          backgroundColor: context.tokens.error,
        ),
      );
      return;
    }

    // 验证采购项目
    for (int i = 0; i < _purchaseItems.length; i++) {
      final item = _purchaseItems[i];
      final materialName = _materialNameControllers[i].text.trim();
      final quantity = int.tryParse(_quantityControllers[i].text) ?? 0;
      final unitPrice = double.tryParse(_unitPriceControllers[i].text) ?? 0.0;
      final unit = _unitControllers[i].text.trim();

      if (materialName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('第${i + 1}个项目的材料名称不能为空'),
            backgroundColor: context.tokens.error,
          ),
        );
        return;
      }
      if (quantity <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('第${i + 1}个项目的数量必须大于0'),
            backgroundColor: context.tokens.error,
          ),
        );
        return;
      }
      if (unitPrice < 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('第${i + 1}个项目的单价不能为负数'),
            backgroundColor: context.tokens.error,
          ),
        );
        return;
      }

      item['materialName'] = materialName;
      item['quantity'] = quantity;
      item['unitPrice'] = unitPrice;
      item['unit'] = unit;
      item['totalPrice'] = quantity * unitPrice;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final purchaseProvider =
          Provider.of<PurchaseProvider>(context, listen: false);

      final totalQuantity = _purchaseItems.fold<int>(
          0, (sum, item) => sum + (item['quantity'] as int));
      final totalAmount = _purchaseItems.fold<double>(
          0.0, (sum, item) => sum + (item['totalPrice'] as double));

      final purchaseRecord = PurchaseRecord(
        id: widget.record?.id,
        purchaseDate: DateFormat('yyyy-MM-dd').parse(_dateController.text),
        totalQuantity: totalQuantity,
        totalAmount: totalAmount,
        supplier: _supplierController.text.trim().isEmpty
            ? null
            : _supplierController.text.trim(),
        doctor: _doctorController.text.trim().isEmpty
            ? null
            : _doctorController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
      );

      if (boundReplicaSession != null) {
        final now = DateTime.now();
        await purchaseProvider.savePurchaseAggregate(
            purchaseRecord.copyWith(createdAt: widget.record?.createdAt ?? now),
            [
              for (final item in _purchaseItems)
                PurchaseItem(
                  id: item['id'] as int?,
                  purchaseRecordId: widget.record?.id ?? 0,
                  materialId: item['materialId'] as int?,
                  materialName: item['materialName'].toString().trim(),
                  quantity: item['quantity'] as int,
                  unitPrice: item['unitPrice'] as double,
                  totalPrice: item['totalPrice'] as double,
                  unit: item['unit'] as String?,
                  createdAt: item['createdAt'] as DateTime? ?? now,
                  updatedAt: now,
                )
            ]);
        if (!mounted) return;
        Navigator.of(context).pop(true);
        AppToastManager.showSuccess(context, message: '采购记录保存成功');
        widget.onSaved?.call();
        return;
      }
      bool success;
      int? recordId;
      final existingRecord = widget.record;

      if (existingRecord != null) {
        success = await purchaseProvider.updatePurchaseRecord(purchaseRecord);
        recordId = existingRecord.id;
      } else {
        recordId = await purchaseProvider.addPurchaseRecord(purchaseRecord);
        success = recordId > 0;
      }

      if (success && recordId != null) {
        List<PurchaseItem> oldItems = [];
        if (widget.record != null) {
          oldItems =
              await purchaseProvider.getPurchaseItemsByRecordId(recordId);
        }

        List<Map<String, dynamic>> itemsToAdd = [];
        List<PurchaseItem> itemsToUpdate = [];
        List<PurchaseItem> itemsToDelete = [];

        for (final newItem in _purchaseItems) {
          if (newItem['materialName'].toString().contains('请重新添加') ||
              newItem['materialName'].toString().contains('加载失败')) {
            continue;
          }

          bool foundMatch = false;
          for (final oldItem in oldItems) {
            if (oldItem.materialName ==
                newItem['materialName'].toString().trim()) {
              bool hasChanges = oldItem.quantity != newItem['quantity'] ||
                  oldItem.unitPrice != newItem['unitPrice'] ||
                  oldItem.unit != newItem['unit'] ||
                  oldItem.materialId != newItem['materialId'];

              if (hasChanges) {
                final updatedItem = PurchaseItem(
                  id: oldItem.id,
                  purchaseRecordId: recordId,
                  materialId: newItem['materialId'] as int?,
                  materialName: newItem['materialName'].toString().trim(),
                  quantity: newItem['quantity'] as int,
                  unitPrice: newItem['unitPrice'] as double,
                  totalPrice: newItem['totalPrice'] as double,
                  unit: newItem['unit'] as String?,
                  createdAt: oldItem.createdAt,
                  updatedAt: DateTime.now(),
                );
                itemsToUpdate.add(updatedItem);
              }

              oldItems.remove(oldItem);
              foundMatch = true;
              break;
            }
          }

          if (!foundMatch) {
            itemsToAdd.add(newItem);
          }
        }

        itemsToDelete.addAll(oldItems);

        for (final itemToUpdate in itemsToUpdate) {
          await purchaseProvider.updatePurchaseItem(itemToUpdate);
        }

        for (final itemToAdd in itemsToAdd) {
          final purchaseItem = PurchaseItem(
            purchaseRecordId: recordId,
            materialId: itemToAdd['materialId'] as int?,
            materialName: itemToAdd['materialName'].toString().trim(),
            quantity: itemToAdd['quantity'] as int,
            unitPrice: itemToAdd['unitPrice'] as double,
            totalPrice: itemToAdd['totalPrice'] as double,
            unit: itemToAdd['unit'] as String?,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          await purchaseProvider.addPurchaseItem(purchaseItem);
        }

        for (final itemToDelete in itemsToDelete) {
          final itemId = itemToDelete.id;
          if (itemId == null) continue;
          await purchaseProvider.deletePurchaseItem(itemId);
        }

        if (!mounted) return;
        Navigator.of(context).pop(true);
        AppToastManager.showSuccess(context,
            message: widget.record != null ? '采购记录更新成功' : '采购记录添加成功');
        widget.onSaved?.call();
      } else {
        if (!mounted) return;
        Navigator.of(context).pop();
        AppToastManager.showError(context, message: '保存失败');
      }
    } catch (e) {
      if (!mounted) return;
      if (boundReplicaSession == null) Navigator.of(context).pop();
      AppToastManager.showError(context, message: '保存失败: $e');
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _dateController.dispose();
    _supplierController.dispose();
    _doctorController.dispose();
    _notesController.dispose();
    for (var controller in _materialNameControllers) {
      controller.dispose();
    }
    for (var controller in _quantityControllers) {
      controller.dispose();
    }
    for (var controller in _unitPriceControllers) {
      controller.dispose();
    }
    for (var controller in _unitControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.record != null;

    return ThemedDialogShell(
      width: 700,
      header: ThemedDialogHeader(
        icon: isEditing ? Icons.edit_outlined : Icons.add_rounded,
        title: isEditing ? '编辑采购记录' : '新增采购记录',
        subtitle: isEditing ? '字段可改 · 项目表即时可见' : '基本信息 + 采购项目',
        badge: isEditing ? '编辑' : '添加',
        closeEnabled: !_isLoading,
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PurchaseFormBasicInfoSection(
              dateController: _dateController,
              supplierController: _supplierController,
              doctorController: _doctorController,
              notesController: _notesController,
              isEditing: isEditing,
              initialDate: widget.record?.purchaseDate,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: PurchaseFormItemListSection(
                purchaseItems: _purchaseItems,
                isLoading: _itemsLoading,
                materialNameControllers: _materialNameControllers,
                quantityControllers: _quantityControllers,
                unitPriceControllers: _unitPriceControllers,
                unitControllers: _unitControllers,
                onAddItem: _addItem,
                onRemoveItem: _removeItem,
                onMaterialNameChanged: _onMaterialNameChanged,
                onQuantityChanged: _onQuantityChanged,
                onUnitChanged: _onUnitChanged,
                onUnitPriceChanged: _onUnitPriceChanged,
                onMaterialSelect: _onMaterialSelect,
              ),
            ),
          ],
        ),
      ),
      footer: ThemedDialogFooter(
        cancelEnabled: !_isLoading,
        primaryLabel: _isLoading ? '保存中…' : '保存',
        primaryEnabled: !_isLoading,
        onPrimary: _isLoading ? null : _onSave,
      ),
    );
  }
}

/// 显示采购记录表单对话框（对齐财务：预载 + pending，避免空「暂无」闪烁）。
Future<bool?> showPurchaseFormDialog({
  required BuildContext context,
  PurchaseRecord? record,
  VoidCallback? onSaved,
  List<PurchaseItem>? initialItems,
}) {
  final purchaseProvider = context.read<PurchaseProvider>();
  final materialProvider = context.read<MaterialProvider>();
  final userProvider = context.read<UserProvider>();
  final recordId = record?.id;
  var seed = List<PurchaseItem>.from(initialItems ?? const []);
  if (seed.isEmpty && recordId != null) {
    seed = purchaseProvider.peekPurchaseItemsByRecordId(recordId) ?? [];
  }
  if (seed.isNotEmpty && recordId != null) {
    purchaseProvider.cachePurchaseItemsForRecord(recordId, seed);
  }
  // 在弹窗打开前启动加载；首帧用 seed，无 seed 则显示加载态。
  final pendingItems = recordId == null
      ? null
      : purchaseProvider.getPurchaseItemsByRecordId(recordId);
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => MultiProvider(
      providers: [
        ChangeNotifierProvider<PurchaseProvider>.value(value: purchaseProvider),
        ChangeNotifierProvider<MaterialProvider>.value(value: materialProvider),
        ChangeNotifierProvider<UserProvider>.value(value: userProvider),
      ],
      child: PurchaseFormDialog(
        record: record,
        onSaved: onSaved,
        initialItems: seed,
        pendingItems: pendingItems,
      ),
    ),
  );
}
