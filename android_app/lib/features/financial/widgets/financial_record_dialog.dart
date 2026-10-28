import '../../../theme/app_theme.dart';
import '../../../services/data_sync/replica_form_mixin.dart';
import '../../../services/data_sync/replica_data_sources.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app/models/financial_record.dart';
import 'package:dentist_app/models/financial_item.dart';
import 'package:dentist_app/providers/financial_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/widgets/toast_manager.dart';
import 'package:dentist_app/utils/datetime_formatter.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';
import '../helpers/financial_payment_method_helper.dart';
import 'patient_search_dialog.dart';
import 'finance_amount_fields.dart';
import 'finance_ui_style.dart';
import 'payment_method_chips_field.dart';
import 'readonly_patient_identity_bar.dart';
import '../../../utils/app_logger.dart';

class FinancialRecordDialog extends StatefulWidget {
  final FinancialRecord? record;
  final bool isEditingNotesOnly;
  final Patient? initialPatient;

  const FinancialRecordDialog({
    super.key,
    this.record,
    this.isEditingNotesOnly = false,
    this.initialPatient,
  });

  /// 列表 FAB：整页添加
  static Future<bool?> openAddPage(BuildContext context, {Patient? patient}) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => FinancialRecordDialog(initialPatient: patient),
      ),
    );
  }

  /// 详情：编辑备注底部表单
  static Future<bool?> openNotesSheet(
    BuildContext context, {
    required FinancialRecord record,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (context) =>
              FinancialRecordDialog(record: record, isEditingNotesOnly: true),
    );
  }

  @override
  State<FinancialRecordDialog> createState() => _FinancialRecordDialogState();
}

class _FinancialRecordDialogState extends State<FinancialRecordDialog>
    with ReplicaFormMixin<FinancialRecordDialog> {
  FinancialRecord get _record {
    final record = widget.record;
    if (record == null) {
      throw Exception('财务记录不能为空');
    }
    return record;
  }

  int get _recordId {
    final id = _record.id;
    if (id == null) {
      throw Exception('财务记录ID无效');
    }
    return id;
  }

  final _formKey = GlobalKey<FormState>();
  final _patientIdController = TextEditingController();
  final _patientNameController = TextEditingController();
  final _chargeDateController = TextEditingController();
  final _notesController = TextEditingController();
  final _patientSearchController = TextEditingController();
  final _itemNameController = TextEditingController();

  // 新增金额输入控制器
  final _receivableAmountController = TextEditingController();
  final _processingFeeController = TextEditingController();
  final _collectedAmountController = TextEditingController();
  String? _paymentMethod = FinancialPaymentMethodHelper.nonePaymentMethod;

  // 焦点控制器
  final _receivableFocusNode = FocusNode();
  final _processingFocusNode = FocusNode();
  final _collectedFocusNode = FocusNode();
  // 欠费金额控制器已移除，UI中不再显示欠费字段

  List<FinancialItem> _financialItems = [];
  bool _isLoading = false;
  bool _isEditing = false;
  Patient? _selectedPatient;

  @override
  void initState() {
    super.initState();
    final original = widget.record;
    initializeReplicaEdit(
      childTables: const {'financial_items'},
      displayedRows: {
        if (original != null && original.id != null)
          'financial_records:${original.id}': original.toMap(),
      },
    );
    _isEditing = widget.record != null;
    _initializeControllers();
    if (widget.isEditingNotesOnly) {
      // 仅备注：身份卡只读，异步补齐病历号/首诊用于展示
      final record = _record;
      _selectedPatient = Patient(
        id: record.patientId,
        name: record.patientName ?? '未知患者',
        age: 0,
        gender: '',
        phone: '',
        firstVisitDate: DateTimeFormatter.nowLocal(),
        medicalRecordNumber: null,
      );
      _loadSelectedPatientForNotes();
    } else if (widget.initialPatient case final patient?) {
      _selectedPatient = patient;
      _patientIdController.text = patient.id?.toString() ?? '';
      _patientNameController.text = patient.name;
    } else {
      _loadPatients();
    }
    if (_isEditing) {
      _loadFinancialItems();
    }
  }

  @override
  void dispose() {
    _patientIdController.dispose();
    _patientNameController.dispose();
    _chargeDateController.dispose();
    _notesController.dispose();
    _patientSearchController.dispose();
    _itemNameController.dispose();

    // 释放金额控制器
    _receivableAmountController.dispose();
    _processingFeeController.dispose();
    _collectedAmountController.dispose();

    // 释放焦点控制器
    _receivableFocusNode.dispose();
    _processingFocusNode.dispose();
    _collectedFocusNode.dispose();

    super.dispose();
  }

  void _initializeControllers() {
    if (_isEditing) {
      final record = _record;
      _patientIdController.text = record.patientId.toString();
      _patientNameController.text = record.patientName ?? ''; // 设置患者姓名
      _chargeDateController.text = DateFormat(
        'yyyy-MM-dd',
      ).format(record.createdAt);
      _notesController.text = record.notes ?? '';

      // 如果有财务项目，使用第一个项目的数据初始化金额控制器
      if (_financialItems.isNotEmpty) {
        final firstItem = _financialItems.first;
        String fmt(double v) =>
            (v % 1 == 0) ? v.toInt().toString() : v.toString();
        _receivableAmountController.text = fmt(firstItem.itemPrice);
        _processingFeeController.text = fmt(firstItem.processingFee);
        _collectedAmountController.text = fmt(firstItem.totalPrice);
        _itemNameController.text = firstItem.itemName;
        _paymentMethod = FinancialPaymentMethodHelper.uiValue(
          firstItem.paymentMethod,
        );
      } else {
        // 如果没有项目，设置默认值
        _receivableAmountController.text = '0';
        _processingFeeController.text = '0';
        _collectedAmountController.text = '0';
        _itemNameController.text = '';
        _paymentMethod = FinancialPaymentMethodHelper.nonePaymentMethod;
      }
      // 不再初始化欠费金额显示
    } else {
      _chargeDateController.text = DateFormat(
        'yyyy-MM-dd',
      ).format(DateTimeFormatter.nowLocal());

      // 初始化金额控制器；收费方式默认与现网一致（未选）
      _receivableAmountController.text = '0';
      _processingFeeController.text = '0';
      _collectedAmountController.text = '0';
      _itemNameController.text = '综合收费';
      _paymentMethod = FinancialPaymentMethodHelper.nonePaymentMethod;
    }

    // 设置焦点行为：聚焦时如果值为'0'则清空，失焦时如果为空则恢复'0'
    _receivableFocusNode.addListener(() {
      if (_receivableFocusNode.hasFocus) {
        if ((_receivableAmountController.text).trim() == '0') {
          _receivableAmountController.clear();
        }
      } else {
        if ((_receivableAmountController.text).trim().isEmpty) {
          _receivableAmountController.text = '0';
        }
      }
    });

    _processingFocusNode.addListener(() {
      if (_processingFocusNode.hasFocus) {
        if ((_processingFeeController.text).trim() == '0') {
          _processingFeeController.clear();
        }
      } else {
        if ((_processingFeeController.text).trim().isEmpty) {
          _processingFeeController.text = '0';
        }
      }
    });

    _collectedFocusNode.addListener(() {
      if (_collectedFocusNode.hasFocus) {
        if ((_collectedAmountController.text).trim() == '0') {
          _collectedAmountController.clear();
        }
      } else {
        if ((_collectedAmountController.text).trim().isEmpty) {
          _collectedAmountController.text = '0';
        }
      }
    });
  }

  /// 更新财务记录的收费项数量和更新时间
  Future<void> _updateFinancialRecordAfterItemChange(
    FinancialProvider provider,
    FinancialRecord record,
  ) async {
    final recordId = record.id;
    if (recordId == null) {
      AppLogger.info('❌ 更新财务记录失败：记录ID无效');
      return;
    }
    try {
      // 获取该财务记录的所有收费项，重新计算总数量
      final items = await provider.getFinancialItemsByRecordId(recordId);
      final totalQuantity = items.fold<int>(
        0,
        (sum, item) => sum + item.quantity,
      );

      // 更新财务记录
      final updatedRecord = record.copyWith(
        totalQuantity: totalQuantity,
        updatedAt: DateTimeFormatter.nowLocal(),
      );

      await provider.updateFinancialRecord(updatedRecord);
      AppLogger.info('✅ 财务记录更新成功：总数量 = $totalQuantity');
    } catch (e) {
      AppLogger.info('❌ 更新财务记录失败: $e');
    }
  }

  Future<void> _loadPatients() async {
    try {
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      await patientProvider.getAllPatients();
    } catch (e) {
      AppLogger.info('加载患者失败: $e');
    }
  }

  Future<void> _loadSelectedPatientForNotes() async {
    try {
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      final patient = await patientProvider.getPatientById(_record.patientId);
      if (!mounted || patient == null) return;
      setState(() {
        _selectedPatient = patient;
        _patientNameController.text = patient.name;
      });
    } catch (e) {
      AppLogger.info('加载备注编辑患者信息失败: $e');
    }
  }

  Future<void> _loadFinancialItems() async {
    if (!_isEditing) return;

    try {
      final financialProvider = Provider.of<FinancialProvider>(
        context,
        listen: false,
      );
      final items = await financialProvider.getFinancialItemsByRecordId(
        _recordId,
      );
      setState(() {
        _financialItems = items;
        if (_financialItems.isNotEmpty) {
          final firstItem = _financialItems.first;
          String fmt(double v) =>
              (v % 1 == 0) ? v.toInt().toString() : v.toString();
          _receivableAmountController.text = fmt(firstItem.itemPrice);
          _processingFeeController.text = fmt(firstItem.processingFee);
          _collectedAmountController.text = fmt(firstItem.totalPrice);
          _itemNameController.text = firstItem.itemName;
          _paymentMethod = FinancialPaymentMethodHelper.uiValue(
            firstItem.paymentMethod,
          );
        }
      });
    } catch (e) {
      AppLogger.info('加载财务项目失败: $e');
    }
  }

  /// 显示患者搜索对话框
  void _showPatientSearchDialog() {
    if (widget.initialPatient != null) return;
    showDialog(
      context: context,
      builder:
          (context) =>
              PatientSearchDialog(selectedPatientId: _selectedPatient?.id),
    ).then((result) {
      if (mounted && result is Patient) {
        setState(() {
          _selectedPatient = result;
          _patientIdController.text = result.id.toString();
          _patientNameController.text = result.name;
        });
      }
    });
  }

  Future<void> _saveFinancialRecord() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    // 只在非编辑备注模式下验证患者选择
    final selectedPatientId = _selectedPatient?.id;
    if (!widget.isEditingNotesOnly) {
      if (selectedPatientId == null || selectedPatientId == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('请选择有效的患者'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    // 验证患者是否存在
    try {
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      final existingPatient =
          selectedPatientId == null
              ? null
              : await patientProvider.getPatientById(selectedPatientId);
      if (existingPatient == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('选择的患者不存在，请重新选择'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('验证患者失败: $e'), backgroundColor: Colors.red),
        );
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    if (!mounted) return;
    try {
      final financialProvider = Provider.of<FinancialProvider>(
        context,
        listen: false,
      );

      if (boundReplicaSession != null) {
        final now = DateTimeFormatter.nowLocal();
        final old = widget.record;
        final patientId = selectedPatientId ?? old?.patientId;
        if (patientId == null) throw StateError('请选择患者');
        final record = FinancialRecord(
          id: old?.id,
          patientId: patientId,
          totalQuantity: old?.totalQuantity ?? 0,
          notes: _notesController.text.trim(),
          createdAt: old?.createdAt ?? now,
          updatedAt: now,
        );
        final previous = _financialItems.isEmpty ? null : _financialItems.first;
        final date = DateTimeFormatter.fromDbString(
          '${_chargeDateController.text} 00:00:00',
        );
        await financialProvider.saveFinancialAggregate(
          record,
          widget.isEditingNotesOnly
              ? <FinancialItem>[]
              : [
                FinancialItem(
                  id: previous?.id,
                  financialRecordId: old?.id ?? 0,
                  itemName: _itemNameController.text.trim(),
                  paymentMethod: FinancialPaymentMethodHelper.toStorageValue(
                    _paymentMethod,
                  ),
                  itemPrice:
                      double.tryParse(_receivableAmountController.text) ?? 0,
                  processingFee:
                      double.tryParse(_processingFeeController.text) ?? 0,
                  quantity: previous?.quantity ?? 1,
                  totalPrice:
                      double.tryParse(_collectedAmountController.text) ?? 0,
                  chargeDate: date,
                  createdAt: previous?.createdAt ?? now,
                  updatedAt: now,
                ),
              ],
        );
        if (!mounted) return;
        Navigator.of(context).pop(true);
        SuccessToastManager.show(context, message: '财务记录保存成功');
        return;
      }
      if (_isEditing) {
        // 更新现有记录
        final selectedPatient = _selectedPatient;
        final selectedPatientId = selectedPatient?.id;
        if (selectedPatientId == null) {
          if (mounted) {
            SuccessToastManager.showError(context, message: '请选择患者');
          }
          setState(() {
            _isLoading = false;
          });
          return;
        }
        final record = _record;
        final updatedRecord = record.copyWith(
          patientId: selectedPatientId,
          notes: _notesController.text.trim(),
          updatedAt: DateTimeFormatter.nowLocal(),
          createdAt: DateTimeFormatter.fromDbString(
            "${_chargeDateController.text} 00:00:00",
          ),
        );

        await financialProvider.updateFinancialRecord(updatedRecord);

        // 如果不是仅编辑备注模式，更新财务项目
        if (!widget.isEditingNotesOnly) {
          // 更新第一个财务项目，如果没有则创建新的
          if (_financialItems.isNotEmpty) {
            final updatedItem = _financialItems.first.copyWith(
              itemName: _itemNameController.text.trim(),
              paymentMethod: FinancialPaymentMethodHelper.toStorageValue(
                _paymentMethod,
              ),
              itemPrice:
                  double.tryParse(_receivableAmountController.text) ?? 0.0,
              processingFee:
                  double.tryParse(_processingFeeController.text) ?? 0.0,
              totalPrice:
                  double.tryParse(_collectedAmountController.text) ?? 0.0,
              chargeDate: DateTimeFormatter.fromDbString(
                "${_chargeDateController.text} 00:00:00",
              ),
              updatedAt: DateTimeFormatter.nowLocal(),
            );
            await financialProvider.updateFinancialItem(updatedItem);
          } else {
            // 如果没有项目，创建新的
            final newItem = FinancialItem(
              financialRecordId: _recordId,
              itemName: '诊疗费用',
              paymentMethod: FinancialPaymentMethodHelper.toStorageValue(
                _paymentMethod,
              ),
              itemPrice:
                  double.tryParse(_receivableAmountController.text) ?? 0.0,
              processingFee:
                  double.tryParse(_processingFeeController.text) ?? 0.0,
              quantity: 1,
              totalPrice:
                  double.tryParse(_collectedAmountController.text) ?? 0.0,
              chargeDate: DateTimeFormatter.fromDbString(
                "${_chargeDateController.text} 00:00:00",
              ),
              createdAt: DateTimeFormatter.nowLocal(),
              updatedAt: DateTimeFormatter.nowLocal(),
            );
            await financialProvider.addFinancialItem(newItem);
          }

          // 更新财务记录的收费项数量和更新时间
          await _updateFinancialRecordAfterItemChange(
            financialProvider,
            _record,
          );
        }

        if (mounted) {
          Navigator.of(context).pop(true);
          SuccessToastManager.show(context, message: '财务记录更新成功');
        }
      } else {
        // 创建新记录
        final newRecordPatientId = _selectedPatient?.id;
        if (newRecordPatientId == null) {
          if (mounted) {
            SuccessToastManager.showError(context, message: '请选择有效的患者');
          }
          setState(() {
            _isLoading = false;
          });
          return;
        }
        final newRecord = FinancialRecord(
          patientId: newRecordPatientId,
          totalQuantity: 1, // 固定为1，因为我们是直接创建一个项目
          notes: _notesController.text.trim(),
          createdAt: DateTimeFormatter.fromDbString(
            "${_chargeDateController.text} 00:00:00",
          ), // 使用选择的日期
          updatedAt: DateTimeFormatter.nowLocal(),
        );

        final recordId = await financialProvider.addFinancialRecord(newRecord);

        // 创建新的财务项目
        final newItem = FinancialItem(
          financialRecordId: recordId,
          itemName: _itemNameController.text.trim(), // 使用用户输入的项目名称
          paymentMethod: FinancialPaymentMethodHelper.toStorageValue(
            _paymentMethod,
          ),
          itemPrice: double.tryParse(_receivableAmountController.text) ?? 0.0,
          processingFee: double.tryParse(_processingFeeController.text) ?? 0.0,
          quantity: 1,
          totalPrice: double.tryParse(_collectedAmountController.text) ?? 0.0,
          chargeDate: DateTimeFormatter.fromDbString(
            "${_chargeDateController.text} 00:00:00",
          ),
          createdAt: DateTimeFormatter.nowLocal(),
          updatedAt: DateTimeFormatter.nowLocal(),
        );

        await financialProvider.addFinancialItem(newItem);

        if (mounted) {
          Navigator.of(context).pop(true);
          SuccessToastManager.show(context, message: '财务记录添加成功');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: FinanceUiStyle.theme(Theme.of(context)),
    child:
        widget.isEditingNotesOnly
            ? _buildNotesSheet(context)
            : _buildAddPage(context),
  );

  Widget _buildAddPage(BuildContext context) {
    return Scaffold(
      backgroundColor: FinanceUiStyle.pageBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        elevation: 0,
        centerTitle: true,
        title: const Text(
          '添加财务记录',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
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
                    _buildSectionCard(
                      icon: Icons.person_outline,
                      iconBg: FinanceUiStyle.accentSoft,
                      iconColor: FinanceUiStyle.accent,
                      title: '患者信息',
                      hint: '必选',
                      child: _buildPatientPicker(),
                    ),
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      icon: Icons.receipt_long_outlined,
                      iconBg: const Color(0xFFECFDF5),
                      iconColor: const Color(0xFF059669),
                      title: '收费信息',
                      hint: '首条明细',
                      child: _buildChargeFields(),
                    ),
                    const SizedBox(height: 10),
                    _buildSectionCard(
                      icon: Icons.sticky_note_2_outlined,
                      iconBg: const Color(0xFFFFF7ED),
                      iconColor: const Color(0xFFEA580C),
                      title: '备注信息',
                      hint: '可选 · 记在整条记录',
                      child: TextFormField(
                        controller: _notesController,
                        maxLines: 3,
                        decoration: _inputDecoration(hintText: '请输入备注（可选）'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _buildFixedFooter(
            cancelLabel: '取消',
            confirmLabel: '添加',
            filledCancel: false,
          ),
        ],
      ),
    );
  }

  Widget _buildNotesSheet(BuildContext context) {
    final name =
        (_selectedPatient?.name ?? widget.record?.patientName ?? '未知患者').trim();
    final mrn =
        _selectedPatient?.medicalRecordNumber?.toString() ??
        _selectedPatient?.id?.toString() ??
        widget.record?.patientId.toString() ??
        '';
    final visit = _selectedPatient?.firstVisitDate;
    final visitText =
        visit == null ? '' : ' · 首诊 ${DateFormat('yyyy-MM-dd').format(visit)}';
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E7EB),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: FinanceUiStyle.accentSoft,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.sticky_note_2_outlined,
                      size: 16,
                      color: FinanceUiStyle.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '编辑备注',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed:
                        _isLoading ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Color(0xFF9CA3AF)),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF3F5F9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Text(
                          '备注属于整条财务记录，与单条收费项无关。患者不可在此更换（对齐 Windows 身份卡）。',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ReadonlyPatientIdentityBar(
                        patientName: name.isEmpty ? '未知患者' : name,
                        subtitle: '病历号 $mrn$visitText',
                        badgeLabel: '只读',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '备注内容',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey[500],
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _notesController,
                        maxLines: 4,
                        decoration: _inputDecoration(hintText: '请输入备注（可选）'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _buildFixedFooter(
              cancelLabel: '取消',
              confirmLabel: '更新',
              filledCancel: true,
              sheetStyle: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String hint,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: FinanceUiStyle.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 16, color: iconColor),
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
              Text(
                hint,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey[400],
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

  Widget _buildPatientPicker() {
    final selected = _selectedPatient;
    return InkWell(
      onTap: widget.initialPatient == null ? _showPatientSearchDialog : null,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: FinanceUiStyle.fieldBg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: FinanceUiStyle.fieldBorder, width: 1.5),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                color: FinanceUiStyle.accentSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                selected == null
                    ? '+'
                    : selected.name.trim().isEmpty
                    ? '?'
                    : selected.name.trim().substring(0, 1),
                style: const TextStyle(
                  color: FinanceUiStyle.accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child:
                  selected == null
                      ? Text(
                        '点击选择患者',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey[400],
                        ),
                      )
                      : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected.name,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '病历号 ${selected.medicalRecordNumber ?? selected.id ?? ''}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
            ),
            Icon(
              widget.initialPatient == null ? Icons.search : Icons.lock_outline,
              color: FinanceUiStyle.accent,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChargeFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '收费日期',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Colors.grey[500],
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () async {
            final date = await showPickerSheet<DateTime>(
              context: context,
              builder: (BuildContext context) {
                return ModernDatePickerDialog(
                  accentColor: FinanceUiStyle.accent,
                  initialDate:
                      DateTime.tryParse(_chargeDateController.text) ??
                      DateTimeFormatter.nowLocal(),
                  firstDate: DateTime(2020),
                  lastDate: DateTimeFormatter.nowLocal().add(
                    const Duration(days: 365),
                  ),
                  title: '选择收费日期',
                );
              },
            );
            if (date != null && mounted) {
              setState(() {
                _chargeDateController.text = DateFormat(
                  'yyyy-MM-dd',
                ).format(date);
              });
            }
          },
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: _inputDecoration(
              suffixIcon: const Icon(
                Icons.calendar_today,
                size: 18,
                color: FinanceUiStyle.accent,
              ),
            ),
            child: Text(
              _chargeDateController.text,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '项目名称',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Colors.grey[500],
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: _itemNameController,
          decoration: _inputDecoration(hintText: '综合收费'),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return '请输入收费项目名称';
            }
            return null;
          },
        ),
        const SizedBox(height: 10),
        FinanceAmountFields(
          receivableController: _receivableAmountController,
          collectedController: _collectedAmountController,
          processingController: _processingFeeController,
          receivableFocusNode: _receivableFocusNode,
          collectedFocusNode: _collectedFocusNode,
          processingFocusNode: _processingFocusNode,
          onChanged: () => setState(() {}),
          receivableValidator: (value) {
            if (value == null || value.isEmpty) return '请输入金额';
            if (double.tryParse(value) == null) return '无效金额';
            return null;
          },
          collectedValidator: (value) {
            if (value == null || value.isEmpty) return '请输入金额';
            if (double.tryParse(value) == null) return '无效金额';
            return null;
          },
          processingValidator: (value) {
            if (value == null || value.isEmpty) return '请输入加工费';
            if (double.tryParse(value) == null) return '无效金额';
            return null;
          },
        ),
        const SizedBox(height: 12),
        PaymentMethodChipsField(
          value: _paymentMethod,
          onChanged: (value) {
            setState(() {
              _paymentMethod = value;
            });
          },
        ),
      ],
    );
  }

  Widget _buildFixedFooter({
    required String cancelLabel,
    required String confirmLabel,
    required bool filledCancel,
    bool sheetStyle = false,
  }) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        sheetStyle ? 16 : 14,
        10,
        sheetStyle ? 16 : 14,
        sheetStyle ? 12 : 16,
      ),
      decoration: BoxDecoration(
        color: sheetStyle ? Colors.white : FinanceUiStyle.pageBg,
        border:
            sheetStyle
                ? null
                : Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            SizedBox(
              width: 96,
              height: 48,
              child:
                  filledCancel
                      ? ElevatedButton(
                        onPressed:
                            _isLoading
                                ? null
                                : () => Navigator.of(context).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: FinanceUiStyle.cancelSurface,
                          foregroundColor: AppTheme.secondaryText,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          cancelLabel,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      )
                      : OutlinedButton(
                        onPressed:
                            _isLoading
                                ? null
                                : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4B5563),
                          side: const BorderSide(
                            color: Color(0xFFE5E7EB),
                            width: 1.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          cancelLabel,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _saveFinancialRecord,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: FinanceUiStyle.accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child:
                      _isLoading
                          ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          )
                          : Text(
                            confirmLabel,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({String? hintText, Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hintText,
      filled: true,
      fillColor: FinanceUiStyle.fieldBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: FinanceUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: FinanceUiStyle.fieldBorder,
          width: 1.5,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: FinanceUiStyle.accent, width: 1.5),
      ),
    );
  }
}
