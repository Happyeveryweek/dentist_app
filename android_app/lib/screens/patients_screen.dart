import 'package:dentist_app/utils/refresh_with_sync.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/screens/patient_detail_screen.dart';
import 'package:dentist_app/features/patients/widgets/patient_form_sheet.dart';
import 'package:dentist_app/features/patients/widgets/patients_screen_body.dart';
import 'package:dentist_app/features/patients/widgets/patient_search_filter_bar.dart';
import 'package:dentist_app/widgets/toast_manager.dart';
import 'package:dentist_app/widgets/confirm_dialogs.dart';
import 'package:dentist_app/utils/permission_utils.dart';
import '../utils/app_logger.dart';
import '../features/patients/widgets/patient_statistics_page.dart';

class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen>
    with SingleTickerProviderStateMixin {
  List<Patient> _patients = [];
  bool _isLoading = true;
  bool _openingPatientForm = false;
  int _loadRequestId = 0;
  String _searchQuery = '';
  bool _showScrollToTop = false;
  bool _pagingInProgress = false;
  String _currentSort = 'updated'; // 'updated', 'age', 'medical_record'
  bool _ascending = false;
  AnimationController? _animationController;

  int _currentPage = 1;
  final int _pageSize = 60;
  final ScrollController _scrollController = ScrollController();

  final TextEditingController _searchController = TextEditingController();

  PatientTimePreset _timePreset = PatientTimePreset.all;
  String _dateFilterType = 'first_visit_date';
  DateTime? _startDate;
  DateTime? _endDate;
  bool _isDateRangeFiltering = false;

  int _totalPatientsInDatabase = 0;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _scrollController.addListener(_scrollListener);
    _loadPatients();
  }

  void _scrollListener() {
    if (!_scrollController.hasClients) return;
    final show = _scrollController.offset > 360;
    if (show != _showScrollToTop && mounted) {
      setState(() {
        _showScrollToTop = show;
      });
    }
    _maybeLoadNextPage();
  }

  void _maybeLoadNextPage() {
    if (_isLoading || _pagingInProgress) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0) return;
    if (pos.pixels < pos.maxScrollExtent - 64) return;
    if (_currentPage >= _totalPages) return;
    _goToPage(_currentPage + 1);
  }

  int get _totalPages {
    if (_totalPatientsInDatabase <= 0) return 1;
    return ((_totalPatientsInDatabase + _pageSize - 1) / _pageSize).floor();
  }

  Future<void> _goToPage(int page) async {
    final pages = _totalPages;
    if (page < 1 || page > pages || page == _currentPage) return;
    if (_pagingInProgress) return;
    _pagingInProgress = true;
    try {
      setState(() {
        _currentPage = page;
      });
      await _loadPatients(keepPage: true);
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    } finally {
      _pagingInProgress = false;
    }
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _animationController?.dispose();
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadPatients({bool keepPage = false}) async {
    if (!mounted) return;
    final requestId = ++_loadRequestId;
    final query = _searchQuery;
    setState(() {
      _isLoading = true;
      if (!keepPage) {
        _currentPage = 1;
      }
    });

    try {
      final dbProvider = Provider.of<DatabaseProvider>(context, listen: false);
      AppLogger.info('加载患者列表，数据源: ${dbProvider.dataSourceLabel}');

      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      final userProvider = Provider.of<UserProvider>(context, listen: false);

      if (!patientProvider.initialized) {
        await patientProvider.initializeFromDatabase(dbProvider);
      }
      if (!mounted || requestId != _loadRequestId) return;

      patientProvider.setUserProvider(userProvider);

      List<Patient> patients = [];

      if (query.isEmpty && !_isDateRangeFiltering) {
        final count = await patientProvider.getPatientCount();
        if (!mounted || requestId != _loadRequestId) return;
        _totalPatientsInDatabase = count;
        final pages = _totalPages;
        if (_currentPage > pages) {
          _currentPage = pages;
        }
        patients = await patientProvider.getPatientsPage(
          _currentPage,
          _pageSize,
          sortField: _currentSort,
          ascending: _ascending,
        );
      } else {
        if (query.isEmpty) {
          patients = await patientProvider.getAllPatients();
          AppLogger.info('获取所有患者数据用于时间筛选: ${patients.length} 个患者');
        } else {
          patients = await patientProvider.searchPatients(query);
          AppLogger.info('搜索 "$query" 返回 ${patients.length} 个结果');
        }
        if (!mounted || requestId != _loadRequestId) return;

        if (_isDateRangeFiltering && _startDate != null && _endDate != null) {
          patients = _applyTimeFilterToPatients(patients);
          AppLogger.info('应用时间筛选后剩余 ${patients.length} 个患者');
        }

        _sortPatientsInMemory(patients);
        _totalPatientsInDatabase = patients.length;
        final pages = _totalPages;
        if (_currentPage > pages) {
          _currentPage = pages;
        }
        final start = (_currentPage - 1) * _pageSize;
        final end = (start + _pageSize).clamp(0, patients.length);
        patients =
            start < patients.length
                ? patients.sublist(start, end)
                : <Patient>[];
      }

      if (!mounted || requestId != _loadRequestId) return;
      setState(() {
        _patients = patients;
        _isLoading = false;
      });
    } catch (e) {
      AppLogger.info('加载患者数据错误: $e');
      if (mounted && requestId == _loadRequestId) {
        setState(() {
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('加载患者失败，请重试'),
            action: SnackBarAction(
              label: '重试',
              onPressed: () => _loadPatients(),
            ),
          ),
        );
      }
    }
  }

  Future<void> _refreshPatients() async {
    if (!mounted) return;
    AppLogger.info('刷新患者列表...');

    await Provider.of<PatientProvider>(
      context,
      listen: false,
    ).forceRefreshPatients();

    if (mounted) {
      setState(() {
        _currentPage = 1;
        _patients = [];
        _showScrollToTop = false;
      });
    }

    await _loadPatients();

    if (mounted) {
      SuccessToastManager.show(context, message: '刷新成功');
    }

    AppLogger.info('患者列表刷新完成，加载了 ${_patients.length} 个患者');
  }

  void _sortPatientsInMemory(List<Patient> patients) {
    switch (_currentSort) {
      case 'name':
        patients.sort(
          (a, b) =>
              _ascending ? a.name.compareTo(b.name) : b.name.compareTo(a.name),
        );
        break;
      case 'age':
        patients.sort(
          (a, b) =>
              _ascending ? a.age.compareTo(b.age) : b.age.compareTo(a.age),
        );
        break;
      case 'medical_record':
        patients.sort((a, b) {
          final aRecord = a.medicalRecordNumber ?? 0;
          final bRecord = b.medicalRecordNumber ?? 0;
          return _ascending
              ? aRecord.compareTo(bRecord)
              : bRecord.compareTo(aRecord);
        });
        break;
      case 'updated':
        patients.sort(
          (a, b) =>
              _ascending
                  ? a.updatedAt.compareTo(b.updatedAt)
                  : b.updatedAt.compareTo(a.updatedAt),
        );
        break;
    }
  }

  void _applySort(String field, bool ascending) {
    setState(() {
      _currentSort = field;
      _ascending = ascending;
      _currentPage = 1;
    });
    _loadPatients();
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<void> _applyTimeFilter({
    required String dateFilterType,
    required PatientTimePreset preset,
    DateTime? start,
    DateTime? end,
  }) async {
    setState(() {
      _dateFilterType = dateFilterType;
      _timePreset = preset;
      if (preset == PatientTimePreset.all) {
        _startDate = null;
        _endDate = null;
        _isDateRangeFiltering = false;
      } else {
        _startDate = start == null ? null : _dateOnly(start);
        _endDate = end == null ? null : _dateOnly(end);
        _isDateRangeFiltering = _startDate != null && _endDate != null;
      }
      _currentPage = 1;
    });
    await _loadPatients();
  }

  void _clearTimeFilter() {
    setState(() {
      _timePreset = PatientTimePreset.all;
      _startDate = null;
      _endDate = null;
      _isDateRangeFiltering = false;
      _currentPage = 1;
    });
    _loadPatients();
  }

  void _clearAllFilters() {
    setState(() {
      _searchQuery = '';
      _searchController.clear();
      _timePreset = PatientTimePreset.all;
      _startDate = null;
      _endDate = null;
      _isDateRangeFiltering = false;
      _currentPage = 1;
    });
    _loadPatients();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        toolbarHeight: 0,
      ),
      body: PatientsScreenBody(
        isLoading: _isLoading,
        patients: _patients,
        totalPatientsInDatabase: _totalPatientsInDatabase,
        currentPage: _currentPage,
        totalPages: _totalPages,
        searchQuery: _searchQuery,
        timePreset: _timePreset,
        dateFilterType: _dateFilterType,
        startDate: _startDate,
        endDate: _endDate,
        isDateRangeFiltering: _isDateRangeFiltering,
        currentSort: _currentSort,
        ascending: _ascending,
        searchController: _searchController,
        onSearch: (query) {
          setState(() {
            _searchQuery = query;
          });
          _loadPatients();
        },
        onClearSearch: () {
          setState(() {
            _searchQuery = '';
            _searchController.clear();
          });
          _loadPatients();
        },
        onApplyTimeFilter: _applyTimeFilter,
        onClearTimeFilter: _clearTimeFilter,
        onClearAllFilters: _clearAllFilters,
        onRefresh: () => refreshWithSync(context, _refreshPatients),
        scrollController: _scrollController,
        onAddPatient: () => _showPatientDialog(context),
        onShowStatistics: () async {
          final provider = context.read<PatientProvider>();
          provider.setUserProvider(context.read<UserProvider>());
          await Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder:
                  (_) => PatientStatisticsPage(
                    loadPatients: () async {
                      if (!provider.initialized) {
                        throw StateError('患者数据尚未就绪');
                      }
                      return provider.getAllPatients();
                    },
                  ),
            ),
          );
          if (mounted) _loadPatients(keepPage: true);
        },
        onShowPatientDetail: (patient) => _showPatientDetail(context, patient),
        onApplySort: _applySort,
        onEditPatient:
            (patient) => _showPatientDialog(context, patient: patient),
        onDeletePatient: (patient) => _confirmDeletePatient(context, patient),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_showScrollToTop) ...[
            FloatingActionButton.small(
              onPressed: _scrollToTop,
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.pagePatient,
              tooltip: '回到顶部',
              heroTag: 'patient_scroll_top',
              child: const Icon(Icons.vertical_align_top),
            ),
            const SizedBox(height: 12),
          ],
          PermissionWrapper(
            module: 'patients',
            action: 'create',
            hideWhenDenied: true,
            child: FloatingActionButton(
              onPressed:
                  _openingPatientForm
                      ? null
                      : () => _showPatientDialog(context),
              backgroundColor: AppTheme.pagePatient,
              foregroundColor: Colors.white,
              tooltip: _openingPatientForm ? '正在打开患者表单' : '添加新患者',
              heroTag: 'patient_add_button',
              child:
                  _openingPatientForm
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Icon(Icons.person_add_alt_1),
            ),
          ),
        ],
      ),
    );
  }

  void _showPatientDetail(BuildContext context, Patient patient) {
    AppLogger.info(
      '查看患者详情: id=${patient.id}, name=${patient.name}, age=${patient.age}, gender=${patient.gender}',
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PatientDetailScreen(patient: patient),
      ),
    ).then((result) {
      if (result == true) {
        AppLogger.info('从患者详情页返回，刷新患者列表');
        _refreshPatients();
      }
    });
  }

  void _showPatientDialog(BuildContext context, {Patient? patient}) async {
    if (_openingPatientForm) return;
    setState(() => _openingPatientForm = true);
    try {
      await _openPatientDialog(context, patient: patient);
    } finally {
      if (mounted) setState(() => _openingPatientForm = false);
    }
  }

  Future<void> _openPatientDialog(
    BuildContext context, {
    Patient? patient,
  }) async {
    if (patient == null) {
      try {
        final int maxMedicalRecordNumber =
            await Provider.of<PatientProvider>(
              context,
              listen: false,
            ).getMaxMedicalRecordNumber();
        final int nextMedicalRecordNumber = maxMedicalRecordNumber + 1;

        AppLogger.info('当前最大病历号: $maxMedicalRecordNumber');
        AppLogger.info('将使用默认病历号: $nextMedicalRecordNumber');

        if (context.mounted) {
          AppLogger.info(
            '构建PatientFormSheet，传入初始病历号: $nextMedicalRecordNumber',
          );
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder:
                  (context) => Scaffold(
                    resizeToAvoidBottomInset: true,
                    body: SafeArea(
                      child: PatientFormSheet(
                        patient: null,
                        initialMedicalRecordNumber: nextMedicalRecordNumber,
                        onSaved: (isSuccess, message) {
                          if (isSuccess) {
                            AppLogger.info('患者表单保存成功，直接刷新患者列表');
                            _loadPatients();
                            SuccessToastManager.show(context, message: message);
                          } else {
                            SuccessToastManager.showError(
                              context,
                              message: message,
                            );
                          }
                        },
                      ),
                    ),
                  ),
            ),
          );
        }
      } catch (error) {
        AppLogger.info('获取最大病历号出错: $error');
        if (context.mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder:
                  (context) => Scaffold(
                    resizeToAvoidBottomInset: true,
                    body: SafeArea(
                      child: PatientFormSheet(
                        patient: null,
                        initialMedicalRecordNumber: null,
                        onSaved: (isSuccess, message) {
                          if (isSuccess) {
                            AppLogger.info('患者表单保存成功，直接刷新患者列表');
                            _loadPatients();
                            SuccessToastManager.show(context, message: message);
                          } else {
                            SuccessToastManager.showError(
                              context,
                              message: message,
                            );
                          }
                        },
                      ),
                    ),
                  ),
            ),
          );
        }
      }
    } else {
      final id = patient.id;
      if (id == null) {
        SuccessToastManager.showError(context, message: '患者 ID 无效，无法编辑');
        return;
      }
      final Patient? fullPatient;
      try {
        fullPatient = await context.read<PatientProvider>().getPatientById(id);
      } catch (error) {
        if (context.mounted) {
          SuccessToastManager.showError(context, message: '患者完整资料读取失败，请重试');
        }
        return;
      }
      if (!context.mounted) return;
      if (fullPatient == null) {
        SuccessToastManager.showError(context, message: '患者不存在或无法读取，请刷新后重试');
        return;
      }
      final Patient patientForEdit = fullPatient;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (context) => Scaffold(
                resizeToAvoidBottomInset: true,
                body: SafeArea(
                  child: PatientFormSheet(
                    patient: patientForEdit,
                    initialMedicalRecordNumber:
                        patientForEdit.medicalRecordNumber,
                    onSaved: (isSuccess, message) {
                      if (isSuccess) {
                        AppLogger.info('患者表单保存成功，直接刷新患者列表');
                        _loadPatients();
                        SuccessToastManager.show(context, message: message);
                      } else {
                        SuccessToastManager.showError(
                          context,
                          message: message,
                        );
                      }
                    },
                  ),
                ),
              ),
        ),
      );
    }
  }

  void _confirmDeletePatient(BuildContext context, Patient patient) async {
    if (!allowWriteEntry(context)) return;
    final confirmed = await ModernDeleteDialogManager.showPatientDelete(
      context,
      patientName: patient.name,
    );

    final patientId = patient.id;
    if (patientId == null) {
      if (context.mounted) {
        SuccessToastManager.showError(context, message: '患者ID无效，无法删除');
      }
      return;
    }
    if (confirmed == true) {
      if (!context.mounted) return;
      try {
        await Provider.of<PatientProvider>(
          context,
          listen: false,
        ).deletePatient(patientId);
        _loadPatients();

        if (context.mounted) {
          SuccessToastManager.show(context, message: '患者删除成功');
        }
      } catch (e) {
        if (context.mounted) {
          SuccessToastManager.showError(context, message: '删除失败: $e');
        }
      }
    }
  }

  List<Patient> _applyTimeFilterToPatients(List<Patient> patients) {
    if (!_isDateRangeFiltering || _startDate == null || _endDate == null) {
      return patients;
    }

    return patients.where((patient) {
      DateTime? patientDate;

      if (_dateFilterType == 'first_visit_date') {
        patientDate = patient.firstVisitDate;
      } else if (_dateFilterType == 'updated_at') {
        patientDate = patient.updatedAt;
      }

      if (patientDate == null) {
        return false;
      }

      final patientDateOnly = DateTime(
        patientDate.year,
        patientDate.month,
        patientDate.day,
      );
      final startDate = _startDate;
      final endDate = _endDate;
      if (startDate == null || endDate == null) {
        return false;
      }
      final startDateOnly = DateTime(
        startDate.year,
        startDate.month,
        startDate.day,
      );
      final endDateOnly = DateTime(endDate.year, endDate.month, endDate.day);

      return patientDateOnly.compareTo(startDateOnly) >= 0 &&
          patientDateOnly.compareTo(endDateOnly) <= 0;
    }).toList();
  }
}
