import 'finance_ui_style.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app/utils/patient_search.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import '../../../utils/app_logger.dart';
import '../../patients/widgets/patient_picker_dialog.dart';

/// 患者搜索对话框
/// 职责：显示患者搜索对话框，支持按姓名、拼音搜索
class PatientSearchDialog extends StatefulWidget {
  const PatientSearchDialog({super.key, this.selectedPatientId});

  final int? selectedPatientId;

  @override
  State<PatientSearchDialog> createState() => _PatientSearchDialogState();
}

class _PatientSearchDialogState extends State<PatientSearchDialog> {
  final _searchController = TextEditingController();
  List<Patient> _allPatients = []; // 存储所有患者数据（使用 Patient 对象）
  List<Patient> _filteredPatients = []; // 过滤后的患者数据（Patient 对象）
  String _searchQuery = '';
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPatients();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 从 PatientProvider 加载患者数据（使用 provider 的缓存与动态连接）
  Future<void> _loadPatients() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      final patients = await patientProvider.getAllPatients();
      if (!mounted) return;
      _allPatients = patients;
      // 初始化过滤后的列表
      _filteredPatients = List.from(_allPatients);
      if (_searchQuery.isNotEmpty) _filterPatients(_searchQuery);
    } catch (e) {
      AppLogger.info('加载患者数据失败: $e');
      if (!mounted) return;
      _errorMessage = '加载患者失败';
      _allPatients = [];
      _filteredPatients = [];
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// 过滤患者列表
  void _filterPatients(String query) {
    setState(() {
      _searchQuery = query;

      if (query.isEmpty) {
        // 如果搜索框为空，显示所有患者，按更新时间倒序排列
        _filteredPatients = List.from(_allPatients)..sort((a, b) {
          final aDate = a.updatedAt;
          final bDate = b.updatedAt;
          return bDate.compareTo(aDate);
        });
      } else {
        _filteredPatients =
            _allPatients.where((patient) {
                return PatientSearch.matchesPatient(patient, query) ||
                    (patient.id?.toString().contains(query.trim()) ?? false);
              }).toList()
              ..sort((a, b) {
                final aDate = a.updatedAt;
                final bDate = b.updatedAt;
                return bDate.compareTo(aDate);
              });
      }
    });
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: FinanceUiStyle.theme(Theme.of(context)),
    child: PatientPickerDialog(
      description: '为财务记录选择所属患者',
      accentColor: FinanceUiStyle.accent,
      accentSurface: FinanceUiStyle.accentSoft,
      searchController: _searchController,
      onSearch: _filterPatients,
      patients: _filteredPatients,
      isLoading: _isLoading,
      errorMessage: _errorMessage,
      selectedPatientId: widget.selectedPatientId,
      onRetry: _loadPatients,
    ),
  );
}
