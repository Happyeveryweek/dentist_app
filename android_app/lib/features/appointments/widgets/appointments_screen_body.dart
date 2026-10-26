import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/list_pagination_bar.dart';
import 'appointment_search_filter_bar.dart';
import 'appointment_calendar_view.dart';
import 'appointment_card.dart';
import 'package:dentist_app/widgets/unified_page_header.dart';

class AppointmentsScreenBody extends StatelessWidget {
  final bool isLoading;
  final TabController? tabController;
  final bool showCalendar;
  final CalendarFormat calendarFormat;
  final DateTime selectedDay;
  final DateTime focusedDay;
  final Map<DateTime, List<Appointment>> appointmentsByDay;
  final Map<int, String> patientGenderById;
  final List<Appointment> selectedDayAppointments;
  final List<Appointment> filteredAppointments;
  final List<Appointment> todayAppointments;
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onClearSearch;
  final AppointmentTimePreset timePreset;
  final DateTime? startDate;
  final DateTime? endDate;
  final String filterStatus;
  final bool filterActive;
  final int allTotalCount;
  final int allCurrentPage;
  final int allTotalPages;
  final int todayTotalCount;
  final int todayCurrentPage;
  final int todayTotalPages;
  final ScrollController allScrollController;
  final ScrollController todayScrollController;
  final Future<void> Function({
    required AppointmentTimePreset preset,
    DateTime? start,
    DateTime? end,
    required String status,
  })
  onApplyFilter;
  final VoidCallback onClearFilter;
  final VoidCallback onClearAllFilters;
  final String currentSort;
  final bool ascending;
  final void Function(String field, bool ascending) onApplySort;
  final Function(DateTime, DateTime) onDaySelected;
  final Function(DateTime) onAddAppointment;
  final Future<void> Function() onRefreshAll;
  final String Function(dynamic) formatTreatmentType;
  final Future<String?> Function(Appointment) getAppointmentPatientDoctor;
  final Function(Appointment) onEditAppointment;
  final Function(Appointment) onDeleteAppointment;
  final VoidCallback onDetailUpdated;

  const AppointmentsScreenBody({
    super.key,
    required this.isLoading,
    required this.tabController,
    required this.showCalendar,
    required this.calendarFormat,
    required this.selectedDay,
    required this.focusedDay,
    required this.appointmentsByDay,
    required this.patientGenderById,
    required this.selectedDayAppointments,
    required this.filteredAppointments,
    required this.todayAppointments,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onClearSearch,
    required this.timePreset,
    required this.startDate,
    required this.endDate,
    required this.filterStatus,
    required this.filterActive,
    required this.allTotalCount,
    required this.allCurrentPage,
    required this.allTotalPages,
    required this.todayTotalCount,
    required this.todayCurrentPage,
    required this.todayTotalPages,
    required this.allScrollController,
    required this.todayScrollController,
    required this.onApplyFilter,
    required this.onClearFilter,
    required this.onClearAllFilters,
    required this.currentSort,
    required this.ascending,
    required this.onApplySort,
    required this.onDaySelected,
    required this.onAddAppointment,
    required this.onRefreshAll,
    required this.formatTreatmentType,
    required this.getAppointmentPatientDoctor,
    required this.onEditAppointment,
    required this.onDeleteAppointment,
    required this.onDetailUpdated,
  });

  @override
  Widget build(BuildContext context) {
    final tabController = this.tabController;
    if (tabController == null) {
      return const SizedBox.shrink();
    }
    final isTodayTab = tabController.index == 1;
    final totalCount = isTodayTab ? todayTotalCount : allTotalCount;
    final currentPage = isTodayTab ? todayCurrentPage : allCurrentPage;
    final totalPages = isTodayTab ? todayTotalPages : allTotalPages;

    return Column(
      children: [
        _buildHeader(tabController),
        Expanded(
          child:
              isLoading
                  ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppTheme.primaryColor,
                          ),
                        ),
                        SizedBox(height: 16),
                        Text(
                          '加载预约数据中...',
                          style: TextStyle(color: AppTheme.secondaryText),
                        ),
                      ],
                    ),
                  )
                  : Column(
                    children: [
                      AppointmentSearchFilterBar(
                        searchController: searchController,
                        searchQuery: searchQuery,
                        onSearchChanged: onSearchChanged,
                        onSearchSubmitted: onSearchSubmitted,
                        onClearSearch: onClearSearch,
                        timePreset: timePreset,
                        startDate: startDate,
                        endDate: endDate,
                        filterStatus: filterStatus,
                        totalCount: totalCount,
                        currentPage: currentPage,
                        totalPages: totalPages,
                        filterActive: filterActive,
                        onApplyFilter: onApplyFilter,
                        onClearFilter: onClearFilter,
                        currentSort: currentSort,
                        ascending: ascending,
                        onApplySort: onApplySort,
                      ),
                      if (searchQuery.isNotEmpty || filterActive)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  searchQuery.isNotEmpty
                                      ? '搜索结果 · 共 $totalCount 条'
                                      : '已筛选 · 共 $totalCount 条',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.secondaryText,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: onClearAllFilters,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppTheme.pageAppointment,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: const Size(0, 28),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: const Text(
                                  '清除',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child:
                            showCalendar
                                ? AppointmentCalendarView(
                                  focusedDay: focusedDay,
                                  selectedDay: selectedDay,
                                  calendarFormat: calendarFormat,
                                  appointmentsByDay: appointmentsByDay,
                                  selectedDayAppointments:
                                      selectedDayAppointments,
                                  onDaySelected: onDaySelected,
                                  buildAppointmentCard: _buildAppointmentCard,
                                  onAddAppointment: onAddAppointment,
                                )
                                : TabBarView(
                                  controller: tabController,
                                  children: [
                                    RefreshIndicator(
                                      onRefresh: onRefreshAll,
                                      child: _buildAppointmentList(
                                        context,
                                        filteredAppointments,
                                        scrollController: allScrollController,
                                        emptyIcon: Icons.search_off,
                                        emptyText: '没有找到符合条件的预约',
                                      ),
                                    ),
                                    RefreshIndicator(
                                      onRefresh: onRefreshAll,
                                      child: _buildAppointmentList(
                                        context,
                                        todayAppointments,
                                        scrollController: todayScrollController,
                                        emptyIcon: Icons.today,
                                        emptyText: '今日无预约',
                                      ),
                                    ),
                                  ],
                                ),
                      ),
                      if (!showCalendar && totalCount > 0)
                        ListPaginationBar(
                          totalCount: totalCount,
                          currentPage: currentPage,
                          totalPages: totalPages,
                          unitLabel: '条',
                          accentColor: AppTheme.pageAppointment,
                        ),
                    ],
                  ),
        ),
      ],
    );
  }

  Widget _buildHeader(TabController tabController) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const UnifiedPageHeader(
            title: '预约管理',
            accent: AppTheme.pageAppointment,
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEEF0F4)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(3),
              child: TabBar(
                controller: tabController,
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                indicator: BoxDecoration(
                  color: const Color(0xFFE8F0FF),
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.pageAppointment.withValues(alpha: 0.12),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                labelColor: AppTheme.pageAppointment,
                unselectedLabelColor: AppTheme.secondaryText,
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                tabs: const [Tab(text: '全部预约'), Tab(text: '今日预约')],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppointmentList(
    BuildContext context,
    List<Appointment> appointments, {
    required ScrollController scrollController,
    required IconData emptyIcon,
    required String emptyText,
  }) {
    if (appointments.isEmpty) {
      return ListView(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.45,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    emptyIcon,
                    size: 56,
                    color: AppTheme.lightText.withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    emptyText,
                    style: const TextStyle(
                      fontSize: 15,
                      color: AppTheme.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
      itemCount: appointments.length,
      separatorBuilder:
          (_, __) => Divider(
            height: 1,
            thickness: 1,
            indent: 68,
            color: Colors.grey.shade200,
          ),
      itemBuilder: (context, index) {
        return _buildAppointmentCard(appointments[index]);
      },
    );
  }

  Widget _buildAppointmentCard(Appointment appointment) {
    return AppointmentCard(
      appointment: appointment,
      formatTreatmentType: formatTreatmentType,
      patientGender: patientGenderById[appointment.patientId],
      getAppointmentPatientDoctor: getAppointmentPatientDoctor,
      onEdit: onEditAppointment,
      onDelete: onDeleteAppointment,
      onDetailUpdated: onDetailUpdated,
    );
  }
}
