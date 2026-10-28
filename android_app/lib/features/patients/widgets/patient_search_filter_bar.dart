import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';
import 'patient_sort_options.dart';

/// 时间快捷筛选预设。
enum PatientTimePreset { all, today, week, month, custom }

/// 搜索 +「筛选」入口 +「按修改时间」排序入口（对齐 mockup A/B）。
class PatientSearchFilterBar extends StatefulWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onSearch;
  final VoidCallback onClearSearch;
  final PatientTimePreset timePreset;
  final String dateFilterType;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isDateRangeFiltering;
  final int totalCount;
  final int currentPage;
  final int totalPages;
  final Future<void> Function({
    required String dateFilterType,
    required PatientTimePreset preset,
    DateTime? start,
    DateTime? end,
  })
  onApplyTimeFilter;
  final VoidCallback onClearTimeFilter;
  final String currentSort;
  final bool ascending;
  final void Function(String field, bool ascending) onApplySort;

  const PatientSearchFilterBar({
    super.key,
    required this.searchController,
    required this.onSearch,
    required this.onClearSearch,
    required this.timePreset,
    required this.dateFilterType,
    this.startDate,
    this.endDate,
    required this.isDateRangeFiltering,
    required this.totalCount,
    this.currentPage = 1,
    this.totalPages = 1,
    required this.onApplyTimeFilter,
    required this.onClearTimeFilter,
    required this.currentSort,
    required this.ascending,
    required this.onApplySort,
  });

  @override
  State<PatientSearchFilterBar> createState() => _PatientSearchFilterBarState();
}

class _PatientSearchFilterBarState extends State<PatientSearchFilterBar> {
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      widget.onSearch(value.trim());
    });
  }

  void _submitSearch(String value) {
    _searchDebounce?.cancel();
    widget.onSearch(value.trim());
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    widget.onClearSearch();
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  (DateTime, DateTime) _rangeForPreset(PatientTimePreset preset) {
    final today = _dateOnly(DateTime.now());
    switch (preset) {
      case PatientTimePreset.today:
        return (today, today);
      case PatientTimePreset.week:
        final weekStart = today.subtract(Duration(days: today.weekday - 1));
        return (weekStart, today);
      case PatientTimePreset.month:
        return (DateTime(today.year, today.month, 1), today);
      case PatientTimePreset.all:
      case PatientTimePreset.custom:
        return (today, today);
    }
  }

  Future<void> _openFilterDialog() async {
    var draftType = widget.dateFilterType;
    var draftPreset = widget.timePreset;
    DateTime? draftStart = widget.startDate;
    DateTime? draftEnd = widget.endDate;
    const accent = AppTheme.pagePatient;

    await showPickerSheet<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: StatefulBuilder(
            builder: (context, setLocal) {
              Future<void> pickDate({required bool isStart}) async {
                final initial =
                    isStart
                        ? (draftStart ?? DateTime.now())
                        : (draftEnd ?? draftStart ?? DateTime.now());
                final picked = await showPickerSheet<DateTime>(
                  context: context,
                  builder:
                      (_) => ModernDatePickerDialog(
                        accentColor: AppTheme.pagePatient,
                        initialDate: initial,
                        firstDate:
                            isStart
                                ? DateTime(2000)
                                : (draftStart ?? DateTime(2000)),
                        lastDate:
                            isStart
                                ? (draftEnd ?? DateTime(2100))
                                : DateTime(2100),
                        title: isStart ? '选择开始日期' : '选择结束日期',
                      ),
                );
                if (picked == null || !context.mounted) return;
                setLocal(() {
                  draftPreset = PatientTimePreset.custom;
                  if (isStart) {
                    draftStart = DateTime(
                      picked.year,
                      picked.month,
                      picked.day,
                    );
                    if (draftEnd != null && draftEnd!.isBefore(draftStart!)) {
                      draftEnd = draftStart;
                    }
                  } else {
                    draftEnd = DateTime(picked.year, picked.month, picked.day);
                    if (draftStart != null && draftEnd!.isBefore(draftStart!)) {
                      draftStart = draftEnd;
                    }
                  }
                });
              }

              void selectPreset(PatientTimePreset preset) {
                setLocal(() {
                  draftPreset = preset;
                  if (preset == PatientTimePreset.all) {
                    draftStart = null;
                    draftEnd = null;
                  } else if (preset != PatientTimePreset.custom) {
                    final range = _rangeForPreset(preset);
                    draftStart = range.$1;
                    draftEnd = range.$2;
                  }
                });
              }

              Widget sectionLabel(String text) {
                return Text(
                  text,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.black54,
                  ),
                );
              }

              Widget typeChip(String label, String value) {
                final selected = draftType == value;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setLocal(() => draftType = value),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color:
                            selected
                                ? accent.withValues(alpha: 0.12)
                                : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: selected ? accent : Colors.grey.shade300,
                        ),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: selected ? accent : Colors.black87,
                        ),
                      ),
                    ),
                  ),
                );
              }

              Widget presetChip(String label, PatientTimePreset preset) {
                final selected = draftPreset == preset;
                return GestureDetector(
                  onTap: () => selectPreset(preset),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color:
                          selected
                              ? accent.withValues(alpha: 0.12)
                              : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? accent : Colors.grey.shade300,
                      ),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: selected ? accent : Colors.black87,
                      ),
                    ),
                  ),
                );
              }

              Widget dateTile(
                String label,
                DateTime? date, {
                required VoidCallback onTap,
              }) {
                final value =
                    date == null
                        ? '$label: 请选择'
                        : '$label: ${DateFormat('yyyy年MM月dd日').format(date)}';
                return GestureDetector(
                  onTap: onTap,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_today,
                          size: 18,
                          color: accent,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            value,
                            style: TextStyle(
                              fontSize: 14,
                              color:
                                  date == null
                                      ? Colors.black45
                                      : Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              Future<void> applyAndClose() async {
                Navigator.of(ctx).pop();
                if (draftPreset == PatientTimePreset.all) {
                  await widget.onApplyTimeFilter(
                    dateFilterType: draftType,
                    preset: PatientTimePreset.all,
                  );
                } else if (draftStart != null && draftEnd != null) {
                  await widget.onApplyTimeFilter(
                    dateFilterType: draftType,
                    preset: draftPreset,
                    start: draftStart,
                    end: draftEnd,
                  );
                }
              }

              return Container(
                width: MediaQuery.of(context).size.width * 0.9,
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.75,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '选择患者时间范围',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close, size: 20),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    sectionLabel('时间字段'),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        typeChip('首诊时间', 'first_visit_date'),
                        const SizedBox(width: 8),
                        typeChip('更新时间', 'updated_at'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    sectionLabel('快捷选择'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        presetChip('全部', PatientTimePreset.all),
                        presetChip('今天', PatientTimePreset.today),
                        presetChip('本周', PatientTimePreset.week),
                        presetChip('本月', PatientTimePreset.month),
                      ],
                    ),
                    const SizedBox(height: 12),
                    sectionLabel('开始日期:'),
                    const SizedBox(height: 6),
                    dateTile(
                      '开始',
                      draftStart,
                      onTap: () => pickDate(isStart: true),
                    ),
                    const SizedBox(height: 10),
                    sectionLabel('结束日期:'),
                    const SizedBox(height: 6),
                    dateTile(
                      '结束',
                      draftEnd,
                      onTap: () => pickDate(isStart: false),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: TextButton.styleFrom(foregroundColor: accent),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: applyAndClose,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('确定'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _openSortDialog() async {
    await PatientSortOptions.showDialogMenu(
      context,
      currentSort: widget.currentSort,
      ascending: widget.ascending,
      onApply: widget.onApplySort,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filterActive = widget.isDateRangeFiltering;
    final sortLabel = '按${PatientSortOptions.labelFor(widget.currentSort)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSearchField(),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton(
                    onPressed: _openFilterDialog,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.pagePatient,
                      backgroundColor:
                          filterActive
                              ? AppTheme.pagePatient.withValues(alpha: 0.1)
                              : Colors.white,
                      side: BorderSide(
                        color:
                            filterActive
                                ? AppTheme.pagePatient
                                : AppTheme.pagePatient.withValues(alpha: 0.65),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: const Text(
                      '筛选',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.totalPages > 1
                        ? '共 ${widget.totalCount} 人 · 第 ${widget.currentPage}/${widget.totalPages} 页'
                        : '共 ${widget.totalCount} 人',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.secondaryText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: InkWell(
                  onTap: _openSortDialog,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sortLabel,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.secondaryText,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          widget.ascending
                              ? Icons.arrow_upward
                              : Icons.swap_vert,
                          size: 16,
                          color: AppTheme.secondaryText,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return Material(
      color: Colors.white,
      elevation: 0,
      borderRadius: BorderRadius.circular(16),
      child: TextField(
        controller: widget.searchController,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 15, color: AppTheme.primaryText),
        decoration: InputDecoration(
          hintText: '搜姓名、手机或病历号',
          hintStyle: const TextStyle(fontSize: 14, color: AppTheme.lightText),
          prefixIcon: const Icon(
            Icons.search,
            color: AppTheme.secondaryText,
            size: 22,
          ),
          suffixIcon:
              widget.searchController.text.isNotEmpty
                  ? IconButton(
                    icon: const Icon(
                      Icons.close,
                      color: AppTheme.secondaryText,
                      size: 18,
                    ),
                    onPressed: _clearSearch,
                  )
                  : null,
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 12,
            horizontal: 12,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: Colors.grey.shade200),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(
              color: AppTheme.pagePatient,
              width: 1.2,
            ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: Colors.grey.shade200),
          ),
          isDense: true,
        ),
        onChanged: (value) {
          setState(() {});
          _scheduleSearch(value);
        },
        onSubmitted: _submitSearch,
      ),
    );
  }
}
