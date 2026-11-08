import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/models/database_models.dart';
import 'patient_search_filter_bar.dart';
import 'patient_empty_state.dart';
import 'patient_list_card.dart';
import 'package:dentist_app/widgets/unified_page_header.dart';

class PatientsScreenBody extends StatelessWidget {
  final bool isLoading;
  final List<Patient> patients;
  final int totalPatientsInDatabase;
  final int currentPage;
  final int totalPages;
  final String searchQuery;
  final PatientTimePreset timePreset;
  final String dateFilterType;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isDateRangeFiltering;
  final String currentSort;
  final bool ascending;
  final TextEditingController searchController;
  final ScrollController scrollController;
  final ValueChanged<String> onSearch;
  final VoidCallback onClearSearch;
  final Future<void> Function({
    required String dateFilterType,
    required PatientTimePreset preset,
    DateTime? start,
    DateTime? end,
  })
  onApplyTimeFilter;
  final VoidCallback onClearTimeFilter;
  final VoidCallback onClearAllFilters;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddPatient;
  final void Function(Patient) onShowPatientDetail;
  final void Function(String field, bool ascending) onApplySort;
  final void Function(Patient) onEditPatient;
  final void Function(Patient) onDeletePatient;
  final VoidCallback? onShowStatistics;

  const PatientsScreenBody({
    super.key,
    required this.isLoading,
    required this.patients,
    required this.totalPatientsInDatabase,
    required this.currentPage,
    required this.totalPages,
    required this.searchQuery,
    required this.timePreset,
    required this.dateFilterType,
    required this.startDate,
    required this.endDate,
    required this.isDateRangeFiltering,
    required this.currentSort,
    required this.ascending,
    required this.searchController,
    required this.scrollController,
    required this.onSearch,
    required this.onClearSearch,
    required this.onApplyTimeFilter,
    required this.onClearTimeFilter,
    required this.onClearAllFilters,
    required this.onRefresh,
    required this.onAddPatient,
    required this.onShowPatientDetail,
    required this.onApplySort,
    required this.onEditPatient,
    required this.onDeletePatient,
    this.onShowStatistics,
  });

  @override
  Widget build(BuildContext context) {
    final meta =
        totalPatientsInDatabase > 0
            ? '共 $totalPatientsInDatabase 人 · 第 $currentPage/$totalPages 页'
            : '共 0 人';

    return Column(
      children: [
        UnifiedPageHeader(
          title: '患者管理',
          accent: AppTheme.pagePatient,
          subtitle: meta,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              UnifiedHeaderActionButton(
                icon: Icons.bar_chart_rounded,
                accent: AppTheme.pagePatient,
                onPressed: onShowStatistics,
                tooltip: '患者统计',
              ),
              const SizedBox(width: 8),
              UnifiedHeaderActionButton(
                icon: Icons.add_rounded,
                accent: AppTheme.pagePatient,
                onPressed: onAddPatient,
                tooltip: '新增患者',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        PatientSearchFilterBar(
          searchController: searchController,
          onSearch: onSearch,
          onClearSearch: onClearSearch,
          timePreset: timePreset,
          dateFilterType: dateFilterType,
          startDate: startDate,
          endDate: endDate,
          isDateRangeFiltering: isDateRangeFiltering,
          totalCount: totalPatientsInDatabase,
          currentPage: currentPage,
          totalPages: totalPages,
          onApplyTimeFilter: onApplyTimeFilter,
          onClearTimeFilter: onClearTimeFilter,
          currentSort: currentSort,
          ascending: ascending,
          onApplySort: onApplySort,
        ),
        if (searchQuery.isNotEmpty || isDateRangeFiltering)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    searchQuery.isNotEmpty
                        ? '搜索结果 · 共 $totalPatientsInDatabase 人'
                        : '已筛选 · 共 $totalPatientsInDatabase 人',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.secondaryText,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onClearAllFilters,
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.pagePatient,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('清除', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        Expanded(child: _buildListArea()),
      ],
    );
  }

  Widget _buildListArea() {
    if (isLoading) {
      return _buildSkeleton();
    }
    if (patients.isEmpty) {
      return PatientEmptyState(
        searchQuery: searchQuery,
        isFiltered: isDateRangeFiltering || searchQuery.isNotEmpty,
        onClearSearch: onClearAllFilters,
        onAddPatient: onAddPatient,
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppTheme.pagePatient,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
        controller: scrollController,
        itemCount: patients.length,
        separatorBuilder:
            (_, __) => Divider(
              height: 1,
              thickness: 1,
              indent: 68,
              color: Colors.grey.shade200,
            ),
        itemBuilder: (context, index) {
          final patient = patients[index];
          return PatientListCard(
            patient: patient,
            onTap: () => onShowPatientDetail(patient),
            onEdit: () => onEditPatient(patient),
            onDelete: () => onDeletePatient(patient),
          );
        },
      ),
    );
  }

  Widget _buildSkeleton() {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: 8,
      separatorBuilder:
          (_, __) =>
              Divider(height: 1, indent: 68, color: Colors.grey.shade100),
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 14,
                      width: 120,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 12,
                      width: 180,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
