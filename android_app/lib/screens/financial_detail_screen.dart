import 'package:dentist_app/utils/refresh_with_sync.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import '../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/financial_record.dart';
import '../models/financial_item.dart';
import '../models/database_models.dart';
import '../providers/financial_provider.dart';
import '../providers/patient_provider.dart';
import '../widgets/toast_manager.dart';
import '../widgets/confirm_dialogs.dart';
import '../features/financial/widgets/financial_record_dialog.dart';
import '../utils/permission_utils.dart';
import '../features/financial/widgets/financial_item_edit_dialog.dart';
import '../features/financial/widgets/financial_item_add_dialog.dart';
import '../features/financial/widgets/patient_info_card.dart';
import '../features/financial/widgets/financial_summary_card.dart';
import '../features/financial/widgets/payment_history_card.dart';
import '../features/financial/widgets/financial_item_card.dart';
import '../features/financial/widgets/finance_outlined_icon_button.dart';
import '../features/financial/widgets/finance_ui_style.dart';
import '../utils/app_logger.dart';

/// 财务记录详情页面
class FinancialDetailScreen extends StatefulWidget {
  final FinancialRecord record;

  const FinancialDetailScreen({super.key, required this.record});

  @override
  State<FinancialDetailScreen> createState() => _FinancialDetailScreenState();
}

class _FinancialDetailScreenState extends State<FinancialDetailScreen> {
  List<FinancialItem> _items = [];
  Patient? _patient;
  bool _isLoading = false;
  bool _dataChanged = false;
  late final Future<String?> _recordPatientDoctorFuture;

  int get _recordId {
    final id = widget.record.id;
    if (id == null) {
      throw Exception('财务记录ID无效');
    }
    return id;
  }

  @override
  void initState() {
    super.initState();
    _recordPatientDoctorFuture = _getRecordPatientDoctor();
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FinanceUiStyle.theme(Theme.of(context)),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) {
            Navigator.of(context).pop(_dataChanged ? true : null);
          }
        },
        child: Scaffold(
          backgroundColor: FinanceUiStyle.pageBg,
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => Navigator.of(context).pop(_dataChanged),
              tooltip: '返回',
            ),
            title: Text(
              '${widget.record.patientName ?? _patient?.name ?? '患者'} · 财务',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            centerTitle: true,
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF111827),
            elevation: 0,
            actions: [
              FutureBuilder<String?>(
                future: _recordPatientDoctorFuture,
                builder: (context, snapshot) {
                  final patientDoctor = snapshot.data;
                  return PermissionWrapper(
                    module: 'financial',
                    action: 'edit',
                    recordDoctor: patientDoctor,
                    onPermissionDenied: () {
                      PermissionUtils.showPermissionDeniedMessage(
                        context,
                        customMessage: '您只能编辑自己负责患者的财务记录',
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: FinanceOutlinedIconButton.edit(
                        onPressed: () => _editRecord(context),
                        tooltip: '编辑备注',
                      ),
                    ),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: FinanceOutlinedIconButton.delete(
                  onPressed: () => _deleteRecord(context),
                  tooltip: '删除记录',
                ),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => refreshWithSync(context, _loadData),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isLoading) const LinearProgressIndicator(),
                  if (_isLoading) const SizedBox(height: 16),

                  // 患者基本信息卡片
                  PatientInfoCard(
                    patient: _patient,
                    record: widget.record,
                    onEditNotes: () => _editRecord(context),
                  ),

                  const SizedBox(height: 16),

                  // 财务统计卡片
                  FinancialSummaryCard(items: _items),

                  const SizedBox(height: 16),

                  // 收费记录历史卡片
                  PaymentHistoryCard(
                    items: _items,
                    isLoading: _isLoading,
                    onAddItem: _addItem,
                    itemBuilder:
                        (item) => FinancialItemCard(
                          item: item,
                          onEdit: () => _editItem(item),
                          onDelete: () => _deleteItem(item),
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 加载数据
  Future<void> _loadData() async {
    final recordId = widget.record.id;
    if (recordId == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('财务记录ID无效'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _isLoading = true;
    });

    try {
      final financialProvider = Provider.of<FinancialProvider>(
        context,
        listen: false,
      );
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );

      final items = await financialProvider.getFinancialItemsByRecordId(
        recordId,
      );
      final patient = await patientProvider.getPatientById(
        widget.record.patientId,
      );

      if (!mounted) return;
      setState(() {
        _items = items;
        _patient = patient;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('加载数据失败: $e'), backgroundColor: Colors.red),
      );
    }
  }

  /// 获取财务记录关联患者的医生字段，用于权限检查
  Future<String?> _getRecordPatientDoctor() async {
    try {
      final loadedPatient = _patient;
      if (loadedPatient != null) {
        return loadedPatient.doctor;
      }

      // 如果患者数据还没加载，尝试获取
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      final patient = await patientProvider.getPatientById(
        widget.record.patientId,
      );
      return patient?.doctor;
    } catch (e) {
      AppLogger.info('获取财务记录患者医生信息失败: $e');
      return null;
    }
  }

  /// 更新财务记录的收费项数量和更新时间
  Future<void> _updateFinancialRecordAfterItemChange() async {
    if (boundReplicaSession != null) return;
    try {
      final provider = Provider.of<FinancialProvider>(context, listen: false);

      // 获取该财务记录的所有收费项，重新计算总数量
      final items = await provider.getFinancialItemsByRecordId(_recordId);
      final totalQuantity = items.fold<int>(
        0,
        (sum, item) => sum + item.quantity,
      );

      // 更新财务记录
      final updatedRecord = widget.record.copyWith(
        totalQuantity: totalQuantity,
        updatedAt: DateTime.now(),
      );

      await provider.updateFinancialRecord(updatedRecord);
      AppLogger.info('✅ 财务记录更新成功：总数量 = $totalQuantity');
    } catch (e) {
      AppLogger.info('❌ 更新财务记录失败: $e');
      rethrow;
    }
  }

  /// 编辑记录（仅备注）— 底部表单，只读身份
  void _editRecord(BuildContext context) {
    FinancialRecordDialog.openNotesSheet(context, record: widget.record).then((
      result,
    ) {
      if (result == true) {
        _dataChanged = true;
        _loadData(); // 刷新数据以显示更新后的备注
        // 通知父页面有修改
        if (context.mounted) {
          Navigator.of(context).pop(true);
        }
      }
    });
  }

  /// 删除整个财务记录
  void _deleteRecord(BuildContext context) async {
    if (!allowWriteEntry(context)) return;
    final patientName =
        (_patient?.name ?? widget.record.patientName ?? '').trim();
    final financialInfo =
        patientName.isNotEmpty ? '患者"$patientName"的整条财务记录' : '该患者的整条财务记录';

    final confirmed = await ModernDeleteDialogManager.showFinancialDelete(
      context,
      financialInfo: financialInfo,
    );

    if (confirmed == true) {
      if (!context.mounted) return;
      try {
        final provider = Provider.of<FinancialProvider>(context, listen: false);
        // 注意：这里我们假设有一个 `deleteFinancialRecordByPatientId` 方法
        // 但从 `financial_management_screen.dart` 来看，更可能是按 `record.id` 删除
        await provider.deleteFinancialRecord(_recordId);

        if (context.mounted) {
          DeleteSuccessToastManager.show(context, message: '财务记录删除成功');
          Navigator.of(context).pop(true); // 返回并通知列表刷新
        }
      } catch (e) {
        if (context.mounted) {
          SuccessToastManager.showError(context, message: '删除失败: $e');
        }
      }
    }
  }

  String get _patientDisplayName =>
      (_patient?.name ?? widget.record.patientName ?? '当前患者').trim();

  /// 添加收费项目
  void _addItem() {
    FinancialItemAddDialog.show(
      context: context,
      financialRecordId: _recordId,
      patientName: _patientDisplayName,
      onSave: (newItem) async {
        try {
          final provider = Provider.of<FinancialProvider>(
            context,
            listen: false,
          );
          await provider.addFinancialItem(newItem);

          // 更新财务记录的收费项数量和更新时间
          await _updateFinancialRecordAfterItemChange();
          _dataChanged = true;

          if (mounted) {
            SuccessToastManager.show(context, message: '收费项目添加成功');
            Navigator.of(context).pop(); // 关闭添加表单
            _loadData(); // 重新加载数据
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('添加失败: $e'), backgroundColor: Colors.red),
            );
          }
        }
      },
    );
  }

  /// 编辑收费项目
  void _editItem(FinancialItem item) {
    FinancialItemEditDialog.show(
      context: context,
      item: item,
      patientName: _patientDisplayName,
      onSave: (updatedItem) async {
        try {
          final provider = Provider.of<FinancialProvider>(
            context,
            listen: false,
          );
          await provider.updateFinancialItem(updatedItem);

          // 更新财务记录的收费项数量和更新时间
          await _updateFinancialRecordAfterItemChange();
          _dataChanged = true;

          if (mounted) {
            SuccessToastManager.show(context, message: '收费项目更新成功');
            Navigator.of(context).pop(); // 关闭编辑表单
            _loadData(); // 重新加载数据
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('更新失败: $e'), backgroundColor: Colors.red),
            );
          }
        }
      },
    );
  }

  /// 删除收费项目
  void _deleteItem(FinancialItem item) async {
    final financialInfo = [
      '收费项目"${item.itemName}"',
      '应收费 ¥${item.itemPrice.toStringAsFixed(2)}',
      '已收费 ¥${item.totalPrice.toStringAsFixed(2)}',
      '加工费 ¥${item.processingFee.toStringAsFixed(2)}',
    ].join('\n');

    // 使用公共的删除确认框组件
    final confirmed = await ModernDeleteDialogManager.showFinancialDelete(
      context,
      financialInfo: '$financialInfo\n若为最后一条明细，将同时删除对应收费记录。',
    );

    if (confirmed == true) {
      await _confirmDeleteItem(item);
    }
  }

  /// 确认删除收费项目
  Future<void> _confirmDeleteItem(FinancialItem item) async {
    if (!allowWriteEntry(context)) return;
    final itemId = item.id;
    if (itemId == null) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '收费项目ID无效，无法删除');
      }
      return;
    }
    try {
      final provider = Provider.of<FinancialProvider>(context, listen: false);
      final deleted = await provider.deleteFinancialItem(itemId);
      if (deleted == 0) throw StateError('收费项目不存在或未删除');
      final remaining = await provider.getFinancialItemsByRecordId(_recordId);
      _dataChanged = true;
      if (!mounted) return;
      if (remaining.isEmpty) {
        DeleteSuccessToastManager.show(context, message: '最后一条收费明细及收费记录已删除');
        Navigator.of(context).pop(true);
        return;
      }
      await _updateFinancialRecordAfterItemChange();

      if (mounted) {
        // 使用公共组件的删除成功提示
        DeleteSuccessToastManager.show(context, message: '收费项目删除成功');
        _loadData(); // 重新加载数据
      }
    } catch (e) {
      if (mounted) {
        // 使用公共组件的错误提示
        SuccessToastManager.showError(context, message: '删除失败: $e');
      }
    }
  }
}
