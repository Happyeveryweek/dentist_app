import 'package:flutter/material.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/mysql_connection_warning.dart';
import '../../../widgets/data_list/data_list.dart';
import '../../../widgets/pagination_control.dart';
import 'patient_list_item.dart';
import 'patient_empty_state.dart';
import 'patient_filter_bar.dart';
import 'patient_search_bar.dart';

class PatientScreenBody extends StatelessWidget {
  final TextEditingController searchController;
  final String searchQuery;
  final bool showAdvancedSearch;
  final Widget? advancedSearchFields;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchCleared;
  final VoidCallback onAdvancedSearchToggled;
  final VoidCallback onAddPatient;
  final bool searchReadOnly;
  final String sortField;
  final bool sortAscending;
  final int totalPatients;
  final ValueChanged<String> onSortChanged;
  final DateTime? startDate;
  final DateTime? endDate;
  final VoidCallback onSelectDateRange;
  final VoidCallback onClearFilters;
  final bool isLoading;
  final bool hasPatients;
  final Widget patientsList;
  final int currentPage;
  final int patientsPerPage;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int>? onPageSizeChanged;

  const PatientScreenBody({
    Key? key,
    required this.searchController,
    required this.searchQuery,
    required this.showAdvancedSearch,
    required this.advancedSearchFields,
    required this.onSearchChanged,
    required this.onSearchCleared,
    required this.onAdvancedSearchToggled,
    required this.onAddPatient,
    required this.searchReadOnly,
    required this.sortField,
    required this.sortAscending,
    required this.totalPatients,
    required this.onSortChanged,
    required this.startDate,
    required this.endDate,
    required this.onSelectDateRange,
    required this.onClearFilters,
    required this.isLoading,
    required this.hasPatients,
    required this.patientsList,
    required this.currentPage,
    required this.patientsPerPage,
    required this.onPageChanged,
    this.onPageSizeChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const MySQLConnectionWarning(moduleName: '患者管理'),
        PatientSearchBar(
          searchController: searchController,
          searchQuery: searchQuery,
          showAdvancedSearch: showAdvancedSearch,
          advancedSearchFields: advancedSearchFields,
          onSearchChanged: onSearchChanged,
          onSearchCleared: onSearchCleared,
          onAdvancedSearchToggled: onAdvancedSearchToggled,
          onAddPatient: onAddPatient,
          searchReadOnly: searchReadOnly,
          startDate: startDate,
          endDate: endDate,
          onSelectDateRange: onSelectDateRange,
          onClearFilters: onClearFilters,
        ),
        PatientFilterBar(
          sortField: sortField,
          sortAscending: sortAscending,
          totalPatients: totalPatients,
          onSortChanged: onSortChanged,
        ),
        Expanded(
          child: Stack(
            children: [
              if (!hasPatients)
                Center(
                  child: isLoading
                      ? const CircularProgressIndicator()
                      : PatientEmptyState(
                          hasSearchQuery: searchQuery.isNotEmpty,
                          onAddPatient: onAddPatient,
                        ),
                )
              else
                DataListCard(
                  columns: patientListColumns,
                  body: patientsList,
                  footer: PaginationControl(
                    currentPage: currentPage,
                    pageSize: patientsPerPage,
                    totalRecords: totalPatients,
                    onPageChanged: onPageChanged,
                    onPageSizeChanged: onPageSizeChanged,
                  ),
                ),
              if (isLoading && hasPatients)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: context.colors.surface.withValues(alpha: 0.45),
                      alignment: Alignment.center,
                      child: const SizedBox(
                        width: 34,
                        height: 34,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
