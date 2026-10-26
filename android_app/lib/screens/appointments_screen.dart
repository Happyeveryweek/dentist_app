import 'package:dentist_app/utils/refresh_with_sync.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/appointments_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_form_sheet.dart';
import 'package:dentist_app/features/appointments/widgets/appointments_screen_body.dart';
import 'package:dentist_app/features/appointments/widgets/appointment_search_filter_bar.dart';
import 'dart:convert';
import 'package:dentist_app/widgets/toast_manager.dart';
import 'package:dentist_app/widgets/confirm_dialogs.dart';
import '../utils/app_logger.dart';
import 'package:dentist_app/utils/pinyin_util.dart'; // 添加拼音工具类
import 'package:dentist_app/utils/permission_utils.dart'; // 添加权限工具类导入
import 'package:dentist_app/widgets/home_tab_scope.dart';

class AppointmentsScreen extends StatefulWidget {
  final String? initialFilterStatus;
  final ValueNotifier<AppointmentOpenRequest?>? openRequest;

  const AppointmentsScreen({
    super.key,
    this.initialFilterStatus,
    this.openRequest,
  });

  @override
  State<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends State<AppointmentsScreen>
    with SingleTickerProviderStateMixin {
  List<Appointment> _appointments = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String _filterStatus = '全部';
  DateTime _selectedDay = DateTime.now();
  DateTime _focusedDay = DateTime.now();
  final bool _showCalendar = false;
  bool _isInitialLoad = true;

  // 新增：用于日期范围筛选
  DateTime? _startDate;
  DateTime? _endDate;
  AppointmentTimePreset _timePreset = AppointmentTimePreset.all;

  TabController? _tabController;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  final ScrollController _allScrollController = ScrollController();
  final ScrollController _todayScrollController = ScrollController();
  bool _showScrollToTop = false;
  static const int _pageSize = 40;
  int _allPage = 1;
  int _todayPage = 1;
  String _currentSort = 'time'; // time | status | patient
  bool _ascending = false;
  bool _pagingInProgress = false;

  Map<DateTime, List<Appointment>> _appointmentsByDay = {};
  Map<int, String> _patientGenderById = {};

  final CalendarFormat _calendarFormat = CalendarFormat.month;
  int _lastOpenRequestId = 0;

  @override
  void initState() {
    super.initState();
    _filterStatus = widget.initialFilterStatus ?? '全部';
    _tabController = TabController(length: 2, vsync: this);
    _tabController!.addListener(() {
      if (!mounted) return;
      if (!_tabController!.indexIsChanging) {
        setState(() {});
        _updateScrollToTopVisibility();
      }
    });
    _allScrollController.addListener(_onAllScroll);
    _todayScrollController.addListener(_onTodayScroll);
    final pending = widget.openRequest?.value;
    if (pending != null) {
      _applyOpenRequest(pending);
    }
    widget.openRequest?.addListener(_onOpenRequest);
    _loadAppointments();
  }

  void _onOpenRequest() {
    final req = widget.openRequest?.value;
    if (req == null) return;
    _applyOpenRequest(req);
  }

  void _applyOpenRequest(AppointmentOpenRequest req) {
    if (req.id == _lastOpenRequestId) return;
    _lastOpenRequestId = req.id;
    if (!mounted) return;
    setState(() {
      if (req.filterStatus != null) {
        _filterStatus = req.filterStatus!;
        _allPage = 1;
        _todayPage = 1;
      }
      if (req.listTab != null && _tabController != null) {
        final tab = req.listTab!.clamp(0, 1);
        if (_tabController!.index != tab) {
          _tabController!.index = tab;
        }
      }
    });
  }

  ScrollController get _activeScrollController {
    final tab = _tabController;
    if (tab != null && tab.index == 1) {
      return _todayScrollController;
    }
    return _allScrollController;
  }

  void _updateScrollToTopVisibility() {
    final c = _activeScrollController;
    if (!c.hasClients) return;
    final show = c.offset > 360;
    if (show != _showScrollToTop && mounted) {
      setState(() {
        _showScrollToTop = show;
      });
    }
  }

  void _onAllScroll() {
    _updateScrollToTopVisibility();
    _maybeLoadNextPage(
      controller: _allScrollController,
      currentPage: _allPage,
      totalPages: _pagesFor(_filteredAppointments.length),
      go: _goAllPage,
    );
  }

  void _onTodayScroll() {
    _updateScrollToTopVisibility();
    _maybeLoadNextPage(
      controller: _todayScrollController,
      currentPage: _todayPage,
      totalPages: _pagesFor(_filteredTodayAppointments.length),
      go: _goTodayPage,
    );
  }

  void _maybeLoadNextPage({
    required ScrollController controller,
    required int currentPage,
    required int totalPages,
    required void Function(int) go,
  }) {
    if (_isLoading || _pagingInProgress) return;
    if (!controller.hasClients) return;
    final pos = controller.position;
    if (pos.maxScrollExtent <= 0) return;
    if (pos.pixels < pos.maxScrollExtent - 64) return;
    if (currentPage >= totalPages) return;
    go(currentPage + 1);
  }

  void _scrollToTop() {
    final c = _activeScrollController;
    if (!c.hasClients) return;
    c.animateTo(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }

  int _pagesFor(int total) {
    if (total <= 0) return 1;
    return ((total + _pageSize - 1) / _pageSize).floor();
  }

  List<Appointment> _pageSlice(List<Appointment> source, int page) {
    if (source.isEmpty) return const [];
    final pages = _pagesFor(source.length);
    final p = page.clamp(1, pages);
    final start = (p - 1) * _pageSize;
    final end = (start + _pageSize).clamp(0, source.length);
    return source.sublist(start, end);
  }

  bool get _filterActive =>
      _filterStatus != '全部' ||
      _timePreset != AppointmentTimePreset.all ||
      (_startDate != null && _endDate != null);

  Future<void> _applyAppointmentFilter({
    required AppointmentTimePreset preset,
    DateTime? start,
    DateTime? end,
    required String status,
  }) async {
    setState(() {
      _timePreset = preset;
      _filterStatus = status;
      if (preset == AppointmentTimePreset.all) {
        _startDate = null;
        _endDate = null;
      } else {
        _startDate = start;
        _endDate = end;
      }
      _allPage = 1;
      _todayPage = 1;
    });
  }

  void _clearAppointmentFilter() {
    setState(() {
      _timePreset = AppointmentTimePreset.all;
      _startDate = null;
      _endDate = null;
      _filterStatus = '全部';
      _allPage = 1;
      _todayPage = 1;
    });
  }

  void _clearAllAppointmentFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _searchQuery = '';
      _searchController.clear();
      _timePreset = AppointmentTimePreset.all;
      _startDate = null;
      _endDate = null;
      _filterStatus = '全部';
      _allPage = 1;
      _todayPage = 1;
    });
  }

  void _goAllPage(int page) {
    final pages = _pagesFor(_filteredAppointments.length);
    if (page < 1 || page > pages || page == _allPage) return;
    if (_pagingInProgress) return;
    _pagingInProgress = true;
    try {
      setState(() {
        _allPage = page;
      });
      if (_allScrollController.hasClients) {
        _allScrollController.jumpTo(0);
      }
    } finally {
      _pagingInProgress = false;
    }
  }

  void _goTodayPage(int page) {
    final pages = _pagesFor(_filteredTodayAppointments.length);
    if (page < 1 || page > pages || page == _todayPage) return;
    if (_pagingInProgress) return;
    _pagingInProgress = true;
    try {
      setState(() {
        _todayPage = page;
      });
      if (_todayScrollController.hasClients) {
        _todayScrollController.jumpTo(0);
      }
    } finally {
      _pagingInProgress = false;
    }
  }

  void _applySort(String field, bool ascending) {
    setState(() {
      _currentSort = field;
      _ascending = ascending;
      _allPage = 1;
      _todayPage = 1;
    });
  }

  void _sortAppointments(List<Appointment> list) {
    int cmp(Appointment a, Appointment b) {
      switch (_currentSort) {
        case 'status':
          return a.status.compareTo(b.status);
        case 'patient':
          return (a.patientName ?? '').compareTo(b.patientName ?? '');
        case 'time':
        default:
          return a.appointmentDate.compareTo(b.appointmentDate);
      }
    }

    list.sort((a, b) => _ascending ? cmp(a, b) : cmp(b, a));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 逻辑简化，避免循环加载
    if (_isInitialLoad) {
      _isInitialLoad = false;
    }
  }

  @override
  void dispose() {
    widget.openRequest?.removeListener(_onOpenRequest);
    _searchDebounce?.cancel();
    _allScrollController.removeListener(_onAllScroll);
    _todayScrollController.removeListener(_onTodayScroll);
    _allScrollController.dispose();
    _todayScrollController.dispose();
    _tabController?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() {
        _searchQuery = value.trim();
        _allPage = 1;
        _todayPage = 1;
      });
    });
  }

  void _submitSearch(String value) {
    _searchDebounce?.cancel();
    setState(() {
      _searchQuery = value.trim();
      _allPage = 1;
      _todayPage = 1;
    });
  }

  Future<void> _loadAppointments({bool isRefresh = false}) async {
    AppLogger.info('_loadAppointments 被调用，isRefresh: $isRefresh'); // 调试输出

    // 只有在手动刷新时才显示提示并重置筛选
    if (isRefresh) {
      if (!mounted) return;
      setState(() {
        _searchQuery = '';
        _filterStatus = '全部';
        _timePreset = AppointmentTimePreset.all;
        _startDate = null;
        _endDate = null;
        _searchController.clear();
        _allPage = 1;
        _todayPage = 1;
      });
    }

    try {
      final dbProvider = Provider.of<DatabaseProvider>(context, listen: false);

      final appointmentsProvider = Provider.of<AppointmentsProvider>(
        context,
        listen: false,
      );
      final userProvider = Provider.of<UserProvider>(context, listen: false);

      if (!appointmentsProvider.initialized) {
        // 只有在初始化时才显示加载动画
        setState(() {
          _isLoading = true;
        });
        await appointmentsProvider.initializeFromDatabase(
          dbProvider,
          userProvider: userProvider,
        );
        if (!mounted) return;
      }

      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      if (!patientProvider.initialized) {
        // 只有在初始化时才显示加载动画
        setState(() {
          _isLoading = true;
        });
        await patientProvider.initializeFromDatabase(
          dbProvider,
          userProvider: userProvider,
        );
      }

      // 如果是刷新操作，强制清除缓存并显示加载动画
      if (isRefresh) {
        setState(() {
          _isLoading = true;
        });
        appointmentsProvider.forceRefreshAppointments();
        patientProvider.forceRefreshPatients();
      }

      final appointments = await appointmentsProvider.getAllAppointments();

      // 批量获取所有患者信息（使用缓存）
      final allPatients = await patientProvider.getAllPatients();
      final patientMap = {for (var p in allPatients) p.id: p};

      // 快速关联患者信息
      final List<Appointment> appointmentsWithPatients =
          appointments.map((appointment) {
            final patient = patientMap[appointment.patientId];
            if (patient != null) {
              return appointment.copyWith(patientName: patient.name);
            }
            return appointment;
          }).toList();

      Map<DateTime, List<Appointment>> appointmentMap = {};
      for (var appointment in appointmentsWithPatients) {
        final dateOnly = DateTime(
          appointment.appointmentDate.year,
          appointment.appointmentDate.month,
          appointment.appointmentDate.day,
        );

        var list = appointmentMap[dateOnly];
        if (list == null) {
          list = [];
          appointmentMap[dateOnly] = list;
        }
        list.add(appointment);
      }

      if (mounted) {
        setState(() {
          _appointments = appointmentsWithPatients;
          _appointmentsByDay = appointmentMap;
          _patientGenderById = {
            for (final patient in allPatients)
              if (patient.id != null) patient.id!: patient.gender,
          };
          _isLoading = false;
        });
        if (isRefresh && mounted) {
          AppLogger.info('显示刷新成功提示'); // 调试输出
          SuccessToastManager.show(context, message: '刷新成功');
        }
      }
    } catch (e) {
      AppLogger.info('加载预约数据错误: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        if (isRefresh && mounted) {
          SuccessToastManager.showError(context, message: '刷新失败: $e');
        }
      }
    }
  }

  List<Appointment> get _filteredAppointments {
    List<Appointment> filtered = _appointments;

    if (_filterStatus != '全部') {
      String status;
      switch (_filterStatus) {
        case '已预约':
          status = 'scheduled';
          break;
        case '已完成':
          status = 'completed';
          break;
        case '已取消':
          status = 'cancelled';
          break;
        case '未到诊':
          status = 'no_show';
          break;
        default:
          status = '';
      }

      if (status.isNotEmpty) {
        filtered =
            filtered
                .where(
                  (appointment) =>
                      appointment.status == status ||
                      (status == 'no_show' &&
                          (appointment.status == 'missed' ||
                              appointment.status == '未到诊')),
                )
                .toList();
      }
    }

    final startDate = _startDate;
    final endDate = _endDate;
    if (startDate != null && endDate != null) {
      final endDateEndOfDay = DateTime(
        endDate.year,
        endDate.month,
        endDate.day,
        23,
        59,
        59,
      );
      filtered =
          filtered.where((appointment) {
            return !appointment.appointmentDate.isBefore(startDate) &&
                !appointment.appointmentDate.isAfter(endDateEndOfDay);
          }).toList();
    }

    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where(_matchesSearchQuery).toList();
    }

    _sortAppointments(filtered);

    return filtered;
  }

  bool _matchesSearchQuery(Appointment appointment) {
    final patientName = appointment.patientName ?? '';
    final treatmentType = appointment.treatmentType ?? '';
    final query = _searchQuery.toLowerCase();

    // 支持多种搜索方式
    bool nameMatch = patientName.toLowerCase().contains(query);
    bool treatmentMatch = treatmentType.toLowerCase().contains(query);

    // 拼音搜索支持
    bool pinyinMatch = false;
    bool initialsMatch = false;

    if (patientName.isNotEmpty) {
      try {
        // 获取完整拼音（无空格）
        final pinyin =
            PinyinUtil.toPinyin(patientName, separator: '').toLowerCase();
        // 获取拼音首字母
        final initials = PinyinUtil.getInitials(patientName).toLowerCase();

        pinyinMatch = pinyin.contains(query);
        initialsMatch = initials.contains(query);
      } catch (e) {
        AppLogger.info('拼音搜索错误: $e');
      }
    }

    return nameMatch || treatmentMatch || pinyinMatch || initialsMatch;
  }

  List<Appointment> get _selectedDayAppointments {
    final dateOnly = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
    );

    return _appointmentsByDay[dateOnly] ?? [];
  }

  List<Appointment> get _todayAppointments {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final appointments = List<Appointment>.from(
      _appointmentsByDay[today] ?? const <Appointment>[],
    );
    _sortAppointments(appointments);
    return appointments;
  }

  List<Appointment> get _filteredTodayAppointments {
    final appointments = List<Appointment>.from(_todayAppointments);
    if (_searchQuery.isNotEmpty) {
      return appointments.where(_matchesSearchQuery).toList();
    }
    return appointments;
  }

  String _formatTreatmentType(dynamic treatmentType) {
    if (treatmentType == null) {
      return '常规复诊';
    }

    if (treatmentType is int) {
      return '治疗项目 $treatmentType';
    }

    if (treatmentType is String) {
      if (treatmentType.isEmpty) {
        return '常规复诊';
      }

      try {
        final data = json.decode(treatmentType);

        if (data is Map &&
            data.containsKey('treatments') &&
            data['treatments'] is List &&
            (data['treatments'] as List).isNotEmpty) {
          final treatments = (data['treatments'] as List);
          return treatments.join('、');
        }

        return '常规复诊';
      } catch (e) {
        AppLogger.info('解析治疗类型JSON失败: $e');
        return treatmentType;
      }
    }

    return treatmentType.toString();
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
      body: AppointmentsScreenBody(
        isLoading: _isLoading,
        tabController: _tabController,
        showCalendar: _showCalendar,
        calendarFormat: _calendarFormat,
        selectedDay: _selectedDay,
        focusedDay: _focusedDay,
        appointmentsByDay: _appointmentsByDay,
        patientGenderById: _patientGenderById,
        selectedDayAppointments: _selectedDayAppointments,
        filteredAppointments: _pageSlice(_filteredAppointments, _allPage),
        todayAppointments: _pageSlice(_filteredTodayAppointments, _todayPage),
        searchController: _searchController,
        searchQuery: _searchQuery,
        onSearchChanged: (value) {
          _scheduleSearch(value);
        },
        onSearchSubmitted: (value) {
          _submitSearch(value);
        },
        onClearSearch: () {
          _searchDebounce?.cancel();
          setState(() {
            _searchQuery = '';
            _searchController.clear();
            _allPage = 1;
            _todayPage = 1;
          });
        },
        timePreset: _timePreset,
        startDate: _startDate,
        endDate: _endDate,
        filterStatus: _filterStatus,
        filterActive: _filterActive,
        allTotalCount: _filteredAppointments.length,
        allCurrentPage: _allPage,
        allTotalPages: _pagesFor(_filteredAppointments.length),
        todayTotalCount: _filteredTodayAppointments.length,
        todayCurrentPage: _todayPage,
        todayTotalPages: _pagesFor(_filteredTodayAppointments.length),
        allScrollController: _allScrollController,
        todayScrollController: _todayScrollController,
        onApplyFilter: _applyAppointmentFilter,
        onClearFilter: _clearAppointmentFilter,
        onClearAllFilters: _clearAllAppointmentFilters,
        currentSort: _currentSort,
        ascending: _ascending,
        onApplySort: _applySort,
        onDaySelected: (selectedDay, focusedDay) {
          setState(() {
            _selectedDay = selectedDay;
            _focusedDay = focusedDay;
          });
        },
        onAddAppointment: (date) {
          _showAppointmentDialog(context, initialDate: date);
        },
        onRefreshAll:
            () => refreshWithSync(
              context,
              () => _loadAppointments(isRefresh: true),
            ),
        formatTreatmentType: _formatTreatmentType,
        getAppointmentPatientDoctor: _getAppointmentPatientDoctor,
        onEditAppointment: (appointment) {
          _showAppointmentDialog(context, appointment: appointment);
        },
        onDeleteAppointment: (appointment) {
          _showDeleteConfirmation(appointment);
        },
        onDetailUpdated: () {
          _loadAppointments();
        },
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_showScrollToTop) ...[
            FloatingActionButton.small(
              onPressed: _scrollToTop,
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.primaryColor,
              tooltip: '回到顶部',
              heroTag: 'appointment_scroll_top',
              child: const Icon(Icons.vertical_align_top),
            ),
            const SizedBox(height: 12),
          ],
          PermissionWrapper(
            module: 'appointments',
            action: 'create',
            hideWhenDenied: true,
            child: FloatingActionButton(
              onPressed: () {
                _showAppointmentDialog(context);
              },
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
              tooltip: '添加预约',
              heroTag: 'appointment_add_button',
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
    );
  }

  void _showAppointmentDialog(
    BuildContext context, {
    DateTime? initialDate,
    Appointment? appointment,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) => Scaffold(
              resizeToAvoidBottomInset: true,
              body: SafeArea(
                child: AppointmentFormSheet(
                  onSaved: (isSuccess, message) {
                    if (isSuccess) {
                      _loadAppointments(isRefresh: true);
                      SuccessToastManager.show(context, message: message);
                    } else {
                      SuccessToastManager.showError(context, message: message);
                    }
                  },
                  initialDate: initialDate ?? appointment?.appointmentDate,
                  appointment: appointment,
                ),
              ),
            ),
      ),
    );
  }

  Future<void> _showDeleteConfirmation(Appointment appointment) async {
    final patientName = appointment.patientName ?? '未知患者';
    final appointmentInfo =
        '患者: $patientName\n日期: ${DateFormat('yyyy-MM-dd HH:mm').format(appointment.appointmentDate)}';

    final confirmed = await ModernDeleteDialogManager.showAppointmentDelete(
      context,
      appointmentInfo: appointmentInfo,
    );

    if (confirmed == true) {
      _deleteAppointment(appointment);
    }
  }

  Future<void> _deleteAppointment(Appointment appointment) async {
    final appointmentId = appointment.id;
    if (appointmentId == null) {
      if (!mounted) return;
      SuccessToastManager.showError(context, message: '无法删除：预约ID无效');
      return;
    }

    try {
      final appointmentsProvider = Provider.of<AppointmentsProvider>(
        context,
        listen: false,
      );
      await appointmentsProvider.deleteAppointment(appointmentId);

      _loadAppointments(isRefresh: true);

      if (!mounted) return;
      SuccessToastManager.show(context, message: '预约已删除');
    } catch (e) {
      AppLogger.info('删除预约错误: $e');

      if (!mounted) return;
      SuccessToastManager.showError(context, message: '删除预约失败: $e');
    }
  }

  /// 获取预约关联患者的医生字段，用于权限检查
  Future<String?> _getAppointmentPatientDoctor(Appointment appointment) async {
    try {
      final patientProvider = Provider.of<PatientProvider>(
        context,
        listen: false,
      );
      final patient = await patientProvider.getPatientById(
        appointment.patientId,
      );

      return patient?.doctor;
    } catch (e) {
      AppLogger.info('获取预约患者医生信息失败: $e');
      return null;
    }
  }
}
