import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';

/// 单日期与范围使用同一个月视图；范围的暂选状态由外部持有。
class PickerCalendar extends StatefulWidget {
  const PickerCalendar({
    super.key,
    required this.focusDate,
    required this.firstDate,
    required this.lastDate,
    required this.selectedStart,
    this.selectedEnd,
    required this.accent,
    required this.onSelected,
  });

  final DateTime focusDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime selectedStart;
  final DateTime? selectedEnd;
  final Color accent;
  final ValueChanged<DateTime> onSelected;

  @override
  State<PickerCalendar> createState() => _PickerCalendarState();
}

class _PickerCalendarState extends State<PickerCalendar> {
  late DateTime _month;
  late int _year;
  bool _months = false;
  bool _years = false;
  double _swipe = 0;

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.focusDate.year, widget.focusDate.month);
    _year = _month.year;
  }

  @override
  void didUpdateWidget(PickerCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!DateUtils.isSameDay(oldWidget.focusDate, widget.focusDate)) {
      _month = DateTime(widget.focusDate.year, widget.focusDate.month);
      _year = _month.year;
    }
  }

  bool _allowed(DateTime date) =>
      !date.isBefore(widget.firstDate) && !date.isAfter(widget.lastDate);

  bool _monthAllowed(DateTime date) =>
      !DateTime(date.year, date.month + 1, 0).isBefore(widget.firstDate) &&
      !date.isAfter(widget.lastDate);

  void _move(int offset) {
    final next = DateTime(_month.year, _month.month + offset);
    if (_monthAllowed(next)) setState(() => _month = next);
  }

  Widget _monthPicker() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          IconButton(
            tooltip: '上一年',
            onPressed:
                _year > widget.firstDate.year
                    ? () => setState(() => _year--)
                    : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: TextButton(
              onPressed: () => setState(() => _years = true),
              child: Text('$_year年', style: const TextStyle(fontSize: 17)),
            ),
          ),
          IconButton(
            tooltip: '下一年',
            onPressed:
                _year < widget.lastDate.year
                    ? () => setState(() => _year++)
                    : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.8,
        children: List.generate(
          12,
          (i) => OutlinedButton(
            onPressed:
                _monthAllowed(DateTime(_year, i + 1))
                    ? () => setState(() {
                      _month = DateTime(_year, i + 1);
                      _months = false;
                    })
                    : null,
            child: Text('${i + 1}月'),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_years) {
      return SizedBox(
        height: 280,
        child: YearPicker(
          firstDate: widget.firstDate,
          lastDate: widget.lastDate,
          selectedDate: DateTime(_year),
          onChanged:
              (date) => setState(() {
                _year = date.year;
                _years = false;
              }),
        ),
      );
    }
    if (_months) return _monthPicker();
    final leading = _month.weekday % 7;
    final count =
        ((leading + DateTime(_month.year, _month.month + 1, 0).day) / 7)
            .ceil() *
        7;
    final today = DateUtils.dateOnly(DateTime.now());
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                key: const ValueKey('picker-month'),
                onPressed:
                    () => setState(() {
                      _months = true;
                      _year = _month.year;
                    }),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.primaryText,
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        '${_month.year}年 ${_month.month}月',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 16),
                  ],
                ),
              ),
            ),
            TextButton(
              onPressed:
                  _allowed(today) ? () => widget.onSelected(today) : null,
              style: TextButton.styleFrom(
                foregroundColor: widget.accent,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('今天', style: TextStyle(fontSize: 12)),
            ),
            IconButton(
              tooltip: '上个月',
              onPressed:
                  _monthAllowed(DateTime(_month.year, _month.month - 1))
                      ? () => _move(-1)
                      : null,
              icon: const Icon(Icons.chevron_left),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: '下个月',
              onPressed:
                  _monthAllowed(DateTime(_month.year, _month.month + 1))
                      ? () => _move(1)
                      : null,
              icon: const Icon(Icons.chevron_right),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _swipe = 0,
          onHorizontalDragUpdate: (details) => _swipe += details.delta.dx,
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (_swipe.abs() >= 40 || velocity.abs() >= 100) {
              _move((_swipe.abs() >= 40 ? _swipe : velocity) < 0 ? 1 : -1);
            }
            _swipe = 0;
          },
          onHorizontalDragCancel: () => _swipe = 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children:
                    ['日', '一', '二', '三', '四', '五', '六']
                        .map(
                          (text) => Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                text,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.secondaryText,
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: math.max(
                    46,
                    MediaQuery.textScalerOf(context).scale(15) + 14,
                  ),
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                ),
                itemCount: count,
                itemBuilder: (context, index) {
                  final date = DateTime(
                    _month.year,
                    _month.month,
                    1 - leading + index,
                  );
                  final selected =
                      DateUtils.isSameDay(date, widget.selectedStart) ||
                      DateUtils.isSameDay(date, widget.selectedEnd);
                  final end = widget.selectedEnd;
                  final inRange =
                      end != null &&
                      date.isAfter(widget.selectedStart) &&
                      date.isBefore(end);
                  final enabled = _allowed(date);
                  final isToday = DateUtils.isSameDay(date, today);
                  final textColor =
                      !enabled
                          ? AppTheme.lightText
                          : selected
                          ? Colors.white
                          : inRange
                          ? widget.accent
                          : date.month == _month.month
                          ? AppTheme.primaryText
                          : AppTheme.lightText;
                  return Semantics(
                    label: DateFormat('yyyy-MM-dd').format(date),
                    selected: selected,
                    child: TextButton(
                      key: ValueKey(
                        'picker-day-${DateFormat('yyyy-MM-dd').format(date)}',
                      ),
                      onPressed: enabled ? () => widget.onSelected(date) : null,
                      style: TextButton.styleFrom(
                        backgroundColor:
                            selected
                                ? widget.accent
                                : inRange
                                ? widget.accent.withValues(alpha: .08)
                                : Colors.transparent,
                        foregroundColor: textColor,
                        disabledForegroundColor: textColor,
                        minimumSize: Size.zero,
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        fit: StackFit.expand,
                        children: [
                          Center(
                            child: Text(
                              '${date.day}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight:
                                    selected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                              ),
                            ),
                          ),
                          if (isToday && !selected && enabled)
                            Positioned(
                              bottom: 5,
                              child: Container(
                                width: 3,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: widget.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
