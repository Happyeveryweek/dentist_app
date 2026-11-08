import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:dentist_app/theme/app_theme.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';
import 'appointment_sort_options.dart';

/// 预约时间快捷筛选预设。
enum AppointmentTimePreset { all, today, week, month, custom }

/// 搜索 +「筛选」入口（对齐患者 A/B：白底搜索、Dialog 筛选）。
class AppointmentSearchFilterBar extends StatefulWidget {
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onClearSearch;
  final AppointmentTimePreset timePreset;
  final DateTime? startDate;
  final DateTime? endDate;
  final String filterStatus;
  final int totalCount;
  final int currentPage;
  final int totalPages;
  final bool filterActive;
  final Future<void> Function({
    required AppointmentTimePreset preset,
    DateTime? start,
    DateTime? end,
    required String status,
  })
  onApplyFilter;
  final VoidCallback onClearFilter;
  final String currentSort;
  final bool ascending;
  final void Function(String field, bool ascending) onApplySort;

  const AppointmentSearchFilterBar({
    super.key,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onClearSearch,
    required this.timePreset,
    required this.startDate,
    required this.endDate,
    required this.filterStatus,
    required this.totalCount,
    this.currentPage = 1,
    this.totalPages = 1,
    required this.filterActive,
    required this.onApplyFilter,
    required this.onClearFilter,
    required this.currentSort,
    required this.ascending,
    required this.onApplySort,
  });

  @override
  State<AppointmentSearchFilterBar> createState() =>
      _AppointmentSearchFilterBarState();
}

class _AppointmentSearchFilterBarState
    extends State<AppointmentSearchFilterBar> {
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || widget.searchController.text.trim() != value.trim()) {
        return;
      }
      widget.onSearchChanged(value.trim());
    });
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  (DateTime, DateTime) _rangeForPreset(AppointmentTimePreset preset) {
    final today = _dateOnly(DateTime.now());
    switch (preset) {
      case AppointmentTimePreset.today:
        return (today, today);
      case AppointmentTimePreset.week:
        final weekStart = today.subtract(Duration(days: today.weekday - 1));
        return (weekStart, today);
      case AppointmentTimePreset.month:
        return (DateTime(today.year, today.month, 1), today);
      case AppointmentTimePreset.all:
      case AppointmentTimePreset.custom:
        return (today, today);
    }
  }

  Future<void> _openFilterDialog() async {
    var draftPreset = widget.timePreset;
    DateTime? draftStart = widget.startDate;
    DateTime? draftEnd = widget.endDate;
    var draftStatus = widget.filterStatus;
    const accent = AppTheme.primaryColor;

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
                        accentColor: AppTheme.pageAppointment,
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
                  draftPreset = AppointmentTimePreset.custom;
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

              void selectPreset(AppointmentTimePreset preset) {
                setLocal(() {
                  draftPreset = preset;
                  if (preset == AppointmentTimePreset.all) {
                    draftStart = null;
                    draftEnd = null;
                  } else if (preset != AppointmentTimePreset.custom) {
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

              Widget presetChip(String label, AppointmentTimePreset preset) {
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

              Widget statusChip(String label) {
                final selected = draftStatus == label;
                return GestureDetector(
                  onTap: () => setLocal(() => draftStatus = label),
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
                if (draftPreset == AppointmentTimePreset.all) {
                  await widget.onApplyFilter(
                    preset: AppointmentTimePreset.all,
                    status: draftStatus,
                  );
                } else if (draftStart != null && draftEnd != null) {
                  await widget.onApplyFilter(
                    preset: draftPreset,
                    start: draftStart,
                    end: draftEnd,
                    status: draftStatus,
                  );
                } else {
                  await widget.onApplyFilter(
                    preset: draftPreset,
                    status: draftStatus,
                  );
                }
              }

              return Container(
                width: MediaQuery.of(context).size.width * 0.9,
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.8,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '选择预约筛选条件',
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
                      sectionLabel('快捷选择'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          presetChip('全部', AppointmentTimePreset.all),
                          presetChip('今天', AppointmentTimePreset.today),
                          presetChip('本周', AppointmentTimePreset.week),
                          presetChip('本月', AppointmentTimePreset.month),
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
                      const SizedBox(height: 12),
                      sectionLabel('预约状态'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in ['全部', '已预约', '已完成', '已取消', '未到诊'])
                            statusChip(s),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            style: TextButton.styleFrom(
                              foregroundColor: accent,
                            ),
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
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _openSortDialog() async {
    await AppointmentSortOptions.showDialogMenu(
      context,
      currentSort: widget.currentSort,
      ascending: widget.ascending,
      onApply: widget.onApplySort,
    );
  }

  @override
  Widget build(BuildContext context) {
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
                      foregroundColor: AppTheme.primaryColor,
                      backgroundColor:
                          widget.filterActive
                              ? AppTheme.primaryColor.withValues(alpha: 0.1)
                              : Colors.white,
                      side: BorderSide(
                        color:
                            widget.filterActive
                                ? AppTheme.primaryColor
                                : AppTheme.primaryColor.withValues(alpha: 0.65),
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
                        ? '共 ${widget.totalCount} 条 · 第 ${widget.currentPage}/${widget.totalPages} 页'
                        : '共 ${widget.totalCount} 条',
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
                          '按${AppointmentSortOptions.labelFor(widget.currentSort)}',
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
          hintText: '搜患者姓名或治疗项目',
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
                    onPressed: () {
                      _debounce?.cancel();
                      widget.onClearSearch();
                      setState(() {});
                    },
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
              color: AppTheme.primaryColor,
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
        onSubmitted: (value) {
          _debounce?.cancel();
          widget.onSearchSubmitted(value.trim());
        },
      ),
    );
  }
}
