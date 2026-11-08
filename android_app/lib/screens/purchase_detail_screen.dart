import '../services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/purchase_record.dart';
import '../models/purchase_item.dart';
import '../providers/purchase_provider.dart';
import 'package:dentist_app/features/purchases/widgets/purchase_item_dialog.dart';
import 'package:dentist_app/features/purchases/widgets/purchase_record_dialog.dart';
import '../widgets/toast_manager.dart';
import '../widgets/confirm_dialogs.dart';
import '../widgets/list_card_icon_action.dart';
import '../theme/app_theme.dart';
import '../utils/permission_utils.dart';
import '../utils/datetime_formatter.dart';
import '../features/purchases/widgets/purchase_basic_info_card.dart';
import '../features/purchases/widgets/purchase_items_card.dart';
import '../features/purchases/widgets/purchase_amount_card.dart';
import '../features/purchases/widgets/purchase_export_options_dialog.dart';
import '../features/purchases/widgets/purchase_ui_style.dart';
import '../features/purchases/services/purchase_export_service.dart';
import '../utils/app_logger.dart';

class PurchaseDetailScreen extends StatefulWidget {
  final PurchaseRecord record;

  const PurchaseDetailScreen({super.key, required this.record});

  @override
  State<PurchaseDetailScreen> createState() => _PurchaseDetailScreenState();
}

class _PurchaseDetailScreenState extends State<PurchaseDetailScreen> {
  late PurchaseRecord _purchaseRecord;
  List<PurchaseItem> _purchaseItems = [];
  bool _isLoading = false;
  bool _hasError = false;
  String _errorMessage = '';
  bool _dataChanged = false;

  int get _recordId {
    final id = widget.record.id;
    if (id == null) {
      throw Exception('采购记录ID无效');
    }
    return id;
  }

  @override
  void initState() {
    super.initState();
    _purchaseRecord = widget.record;
    _loadPurchaseItems();
  }

  Future<void> _loadPurchaseItems({bool refreshRecord = false}) async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final purchaseProvider = Provider.of<PurchaseProvider>(
        context,
        listen: false,
      );

      if (!purchaseProvider.isInitialized) {
        throw Exception('数据库未初始化，请检查数据库连接');
      }

      AppLogger.info('🔄 开始加载采购项目，记录ID: ${_purchaseRecord.id}');
      final items = await purchaseProvider.getPurchaseItemsByRecordId(
        _recordId,
      );
      final record =
          refreshRecord
              ? await purchaseProvider.getPurchaseRecordById(_recordId)
              : null;

      items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      AppLogger.info('✅ 成功加载 ${items.length} 个采购项目，按更新时间排序');
      if (!mounted) return;
      setState(() {
        _purchaseItems = items;
        if (record != null) {
          _purchaseRecord = record;
        }
        _isLoading = false;
      });
    } catch (e) {
      AppLogger.info('❌ 加载采购项目失败: $e');
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _errorMessage = '加载采购项目失败: $e';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          Navigator.of(context).pop(_dataChanged);
        }
      },
      child: Scaffold(
        backgroundColor: PurchaseUiStyle.pageBg,
        appBar: AppBar(
          title: Text(
            '采购详情 #${_purchaseRecord.id}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          centerTitle: true,
          backgroundColor: Colors.white,
          foregroundColor: AppTheme.primaryText,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            onPressed: () => Navigator.of(context).pop(_dataChanged),
            tooltip: '返回',
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Center(
                child: ListCardIconAction(
                  icon: Icons.image_outlined,
                  iconColor: PurchaseUiStyle.accent,
                  borderColor: PurchaseUiStyle.accent.withValues(alpha: 0.3),
                  onPressed: () => _showExportOptions(context),
                  tooltip: '导出为图片',
                ),
              ),
            ),
            PermissionWrapper(
              module: 'purchase',
              action: 'edit',
              recordDoctor: _purchaseRecord.doctor,
              onPermissionDenied: () {
                PermissionUtils.showPermissionDeniedMessage(
                  context,
                  customMessage: '您只能编辑自己的采购记录',
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Center(
                  child: ListCardIconAction(
                    icon: Icons.edit_outlined,
                    iconColor: PurchaseUiStyle.accent,
                    borderColor: PurchaseUiStyle.accent.withValues(alpha: 0.3),
                    onPressed: () => _editPurchaseRecord(context),
                    tooltip: '编辑整单',
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(
                child: ListCardIconAction(
                  icon: Icons.delete_outline,
                  iconColor: AppTheme.errorColor,
                  borderColor: AppTheme.errorColor.withValues(alpha: 0.3),
                  onPressed: () => _deletePurchaseRecord(context),
                  tooltip: '删除整条',
                ),
              ),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBasicInfoCard(),
              const SizedBox(height: 10),
              _buildAmountCard(),
              const SizedBox(height: 10),
              _buildItemsCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBasicInfoCard() {
    return PurchaseBasicInfoCard(record: _purchaseRecord);
  }

  Widget _buildItemsCard() {
    return PurchaseItemsCard(
      purchaseItems: _purchaseItems,
      isLoading: _isLoading,
      hasError: _hasError,
      errorMessage: _errorMessage,
      onRetry: _loadPurchaseItems,
      onAddItem: () => _addPurchaseItem(context),
      onEditItem: (item) => _editPurchaseItem(context, item),
      onDeleteItem: (item) => _deletePurchaseItem(context, item),
    );
  }

  Widget _buildAmountCard() {
    return PurchaseAmountCard(
      record: _purchaseRecord,
      itemCount: _purchaseItems.length,
    );
  }

  void _addPurchaseItem(BuildContext context) async {
    final result = await PurchaseItemDialog.show(
      context,
      purchaseRecordId: _recordId,
      persistImmediately: true,
    );

    if (result != null) {
      if (!context.mounted) return;
      try {
        final purchaseProvider = Provider.of<PurchaseProvider>(
          context,
          listen: false,
        );

        final now = DateTimeFormatter.nowLocal();
        final purchaseItem = result.copyWith(
          purchaseRecordId: _recordId,
          createdAt: now,
          updatedAt: now,
        );

        final itemId = await purchaseProvider.addPurchaseItem(purchaseItem);
        if (itemId > 0 || (itemId < 0 && boundReplicaSession != null)) {
          await _loadPurchaseItems(refreshRecord: true);
          _dataChanged = true;

          if (context.mounted) {
            SuccessToastManager.show(
              context,
              message: '采购项目添加成功',
              duration: const Duration(seconds: 2),
            );
          }
        } else {
          throw Exception('添加失败：返回ID无效');
        }
      } catch (e) {
        AppLogger.info('添加采购项目失败: $e');
        if (context.mounted) {
          SuccessToastManager.showError(
            context,
            message: '添加失败: $e',
            duration: const Duration(seconds: 3),
          );
        }
      }
    }
  }

  void _editPurchaseItem(BuildContext context, PurchaseItem item) async {
    final result = await PurchaseItemDialog.show(
      context,
      item: item,
      isEditing: true,
      purchaseRecordId: _recordId,
      persistImmediately: true,
    );

    if (result == null || !context.mounted) return;

    try {
      final purchaseProvider = Provider.of<PurchaseProvider>(
        context,
        listen: false,
      );
      final updated = result.copyWith(
        id: item.id,
        purchaseRecordId: _recordId,
        createdAt: item.createdAt,
        updatedAt: DateTimeFormatter.nowLocal(),
      );
      final ok = await purchaseProvider.updatePurchaseItem(updated);
      if (ok > 0 || (ok < 0 && boundReplicaSession != null)) {
        await _loadPurchaseItems(refreshRecord: true);
        _dataChanged = true;
        if (context.mounted) {
          SuccessToastManager.show(
            context,
            message: '采购项目已更新',
            duration: const Duration(seconds: 2),
          );
        }
      } else {
        throw Exception('更新失败');
      }
    } catch (e) {
      AppLogger.info('更新采购项目失败: $e');
      if (context.mounted) {
        SuccessToastManager.showError(context, message: '更新失败: $e');
      }
    }
  }

  void _deletePurchaseItem(BuildContext context, PurchaseItem item) async {
    if (!allowWriteEntry(context)) return;
    final itemId = item.id;
    if (itemId == null) {
      SuccessToastManager.showError(context, message: '项目ID无效');
      return;
    }

    final confirmed = await DeleteConfirmDialogManager.show(
      context,
      title: '删除采购项目？',
      message: '确定删除「${item.materialName}」吗？此操作不可撤销。',
      confirmText: '删除',
    );
    if (confirmed != true || !context.mounted) return;

    try {
      final purchaseProvider = Provider.of<PurchaseProvider>(
        context,
        listen: false,
      );
      final ok = await purchaseProvider.deletePurchaseItem(
        itemId,
        purchaseRecordId: _recordId,
      );
      if (ok > 0 || (ok < 0 && boundReplicaSession != null)) {
        await _loadPurchaseItems(refreshRecord: true);
        _dataChanged = true;
        if (context.mounted) {
          SuccessToastManager.show(context, message: '采购项目已删除');
        }
      } else {
        throw Exception('删除失败');
      }
    } catch (e) {
      AppLogger.info('删除采购项目失败: $e');
      if (context.mounted) {
        SuccessToastManager.showError(context, message: '删除失败: $e');
      }
    }
  }

  void _editPurchaseRecord(BuildContext context) async {
    final result = await PurchaseRecordDialog.openEditPage(
      context,
      record: _purchaseRecord,
    );

    if (result == true) {
      await _loadPurchaseItems(refreshRecord: true);
      _dataChanged = true;
      if (!context.mounted) return;
      SuccessToastManager.show(
        context,
        message: '采购记录已更新',
        duration: const Duration(seconds: 2),
      );
    }
  }

  void _deletePurchaseRecord(BuildContext context) async {
    if (!allowWriteEntry(context)) return;
    final confirmed = await ModernDeleteDialogManager.showPurchaseDelete(
      context,
      purchaseInfo: '采购记录 #${_purchaseRecord.id}',
    );

    if (confirmed == true) {
      if (!context.mounted) return;
      try {
        final purchaseProvider = Provider.of<PurchaseProvider>(
          context,
          listen: false,
        );
        final success = await purchaseProvider.deletePurchaseRecord(_recordId);

        if (success > 0) {
          if (context.mounted) {
            Navigator.of(context).pop(true);
            DeleteSuccessToastManager.show(context, message: '采购记录已删除');
          }
        } else {
          if (context.mounted) {
            SuccessToastManager.showError(context, message: '删除失败');
          }
        }
      } catch (e) {
        if (context.mounted) {
          SuccessToastManager.showError(context, message: '删除失败: $e');
        }
      }
    }
  }

  Future<void> _showExportOptions(BuildContext context) async {
    final result = await PurchaseExportOptionsDialog.show(
      context,
      recordId: _recordId,
      purchaseDate: _purchaseRecord.purchaseDate,
    );

    if (result != null) {
      _exportPurchaseRecordAsImage(result);
    }
  }

  Future<void> _exportPurchaseRecordAsImage(
    Map<String, bool> exportOptions,
  ) async {
    try {
      SuccessToastManager.showInfo(context, message: '正在生成图片...');

      final exportService = PurchaseExportService();
      final imageData = await exportService.generatePurchaseRecordImage(
        _purchaseRecord,
        _purchaseItems,
        exportOptions,
      );

      final result = await exportService.saveImageToDownloads(imageData);

      if (mounted) {
        if (result != null) {
          SuccessToastManager.show(context, message: '图片已保存到: $result');
        } else {
          SuccessToastManager.showError(context, message: '图片保存失败');
        }
      }
    } catch (e) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '导出失败: $e');
      }
    }
  }
}
