import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../theme/theme_context_extensions.dart';

/// 把真实触发控件传过现有异步回调，不改变各业务模块的回调接口。
/// 作用域随当前交互结束，不保存全局的“上次点击位置”。
class DesktopPicker {
  static const actionStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 36)),
    padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16, vertical: 8)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)))),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
  static ButtonStyle optionStyle(BuildContext context,
          {required bool selected}) =>
      OutlinedButton.styleFrom(
        backgroundColor: selected ? context.tokens.mutedBackground : null,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      );

  static final _anchorKey = Object();
  static T at<T>(BuildContext anchor, T Function() action) =>
      runZoned(action, zoneValues: {_anchorKey: anchor});

  static Future<T?> show<T>(
    BuildContext context, {
    required Widget child,
    required double width,
    required double height,
    bool alignEnd = false,
    bool fitToAvailableSide = false,
  }) {
    final anchor = Zone.current[_anchorKey];
    final anchorContext =
        anchor is BuildContext && anchor.mounted ? anchor : null;
    final previousFocus = FocusManager.instance.primaryFocus;
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭选择器',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (context, animation, secondaryAnimation) => _PickerPosition(
        anchor: anchorContext,
        width: width,
        height: height,
        alignEnd: alignEnd,
        fitToAvailableSide: fitToAvailableSide,
        child: child,
      ),
    ).whenComplete(() {
      if (previousFocus?.context?.mounted == true) {
        previousFocus?.requestFocus();
      }
    });
  }

  static void close<T>(BuildContext context, [T? value]) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(value);
  }

  static DateTime? parseDate(String value) {
    for (final pattern in [
      'yyyy-MM-dd',
      'yyyy/MM/dd',
      'yyyy.MM.dd',
      'yyyy年MM月dd日'
    ]) {
      try {
        return DateFormat(pattern).parseStrict(value.trim());
      } on FormatException {
        continue;
      }
    }
    return null;
  }
}

class _PickerPosition extends StatefulWidget {
  const _PickerPosition(
      {required this.anchor,
      required this.width,
      required this.height,
      required this.alignEnd,
      required this.fitToAvailableSide,
      required this.child});
  final BuildContext? anchor;
  final double width, height;
  final bool alignEnd;
  final bool fitToAvailableSide;
  final Widget child;
  @override
  State<_PickerPosition> createState() => _PickerPositionState();
}

class _PickerPositionState extends State<_PickerPosition>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final tokens = context.tokens;
    return LayoutBuilder(builder: (context, constraints) {
      const margin = 16.0, gap = 8.0;
      final bounds = Rect.fromLTRB(
          margin + media.padding.left,
          margin + media.padding.top,
          constraints.maxWidth - margin - media.padding.right,
          constraints.maxHeight -
              margin -
              media.padding.bottom -
              media.viewInsets.bottom);
      final width = math.min(widget.width, math.max(1.0, bounds.width));
      final scale = math.max(1.0, media.textScaler.scale(14) / 14);
      var height =
          math.min(widget.height * scale, math.max(1.0, bounds.height));
      Rect? rect;
      final anchor = widget.anchor;
      if (anchor != null && anchor.mounted) {
        final box = anchor.findRenderObject();
        if (box is RenderBox && box.hasSize && box.attached) {
          final overlay =
              Navigator.of(context).overlay?.context.findRenderObject();
          rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
        }
      }
      double left, top;
      if (rect != null) {
        left = widget.alignEnd ? rect.right - width : rect.left;
        final below = bounds.bottom - rect.bottom - gap;
        final above = rect.top - bounds.top - gap;
        if (widget.fitToAvailableSide) {
          height = math.min(height, math.max(1.0, math.max(above, below)));
        }
        top = below < height && above > below
            ? rect.top - gap - height
            : rect.bottom + gap;
      } else {
        left = bounds.center.dx - width / 2;
        top = bounds.center.dy - height / 2;
      }
      left =
          left.clamp(bounds.left, math.max(bounds.left, bounds.right - width));
      top = top.clamp(bounds.top, math.max(bounds.top, bounds.bottom - height));
      return Stack(children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: ConstrainedBox(
            key: const ValueKey('desktop-picker-surface'),
            constraints: BoxConstraints(maxHeight: height),
            child: Material(
              color: tokens.elevatedCardBackground,
              elevation: 10,
              shadowColor: tokens.shadow,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                  side: BorderSide(color: tokens.border)),
              clipBehavior: Clip.antiAlias,
              child: CallbackShortcuts(bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    DesktopPicker.close(context)
              }, child: FocusScope(autofocus: true, child: widget.child)),
            ),
          ),
        )
      ]);
    });
  }
}

class DesktopPickerHeader extends StatelessWidget {
  const DesktopPickerHeader({super.key, required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 7, 8, 7),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.tokens.divider))),
        child: Row(children: [
          Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: context.tokens.textPrimary))),
          IconButton(
              style: IconButton.styleFrom(
                  minimumSize: const Size(32, 32),
                  maximumSize: const Size(32, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              tooltip: '关闭选择器',
              onPressed: () => DesktopPicker.close(context),
              icon:
                  Icon(Icons.close, size: 16, color: context.tokens.iconMuted)),
        ]),
      );
}

class DesktopCalendar extends StatefulWidget {
  const DesktopCalendar(
      {super.key,
      required this.month,
      required this.onMonthChanged,
      required this.onSelect,
      this.selected,
      this.start,
      this.end,
      this.firstDate,
      this.lastDate,
      this.allowMonthSelection = true});
  final DateTime month;
  final ValueChanged<DateTime> onMonthChanged, onSelect;
  final DateTime? selected, start, end, firstDate, lastDate;
  final bool allowMonthSelection;
  @override
  State<DesktopCalendar> createState() => _DesktopCalendarState();
}

class _DesktopCalendarState extends State<DesktopCalendar> {
  bool _months = false;
  DateTime get _first => DateUtils.dateOnly(widget.firstDate ?? DateTime(1900));
  DateTime get _last =>
      DateUtils.dateOnly(widget.lastDate ?? DateTime(2100, 12, 31));
  bool _allowed(DateTime date) =>
      !date.isBefore(_first) && !date.isAfter(_last);
  void _shift(int delta) => widget
      .onMonthChanged(DateTime(widget.month.year, widget.month.month + delta));
  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final scaler = MediaQuery.textScalerOf(context);
    final dayHeight = math.max(31.0, scaler.scale(12) * 1.5 + 8);
    final offset = (DateTime(widget.month.year, widget.month.month, 1).weekday -
            DateTime.monday) %
        7;
    final today = DateUtils.dateOnly(DateTime.now());
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 6, 15, 10),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
              child: TextButton(
            onPressed: widget.allowMonthSelection
                ? () => setState(() => _months = !_months)
                : null,
            style: TextButton.styleFrom(
                foregroundColor: tokens.textPrimary,
                disabledForegroundColor: tokens.textPrimary,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.zero),
            child: Text('${widget.month.year} 年 ${widget.month.month} 月',
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          )),
          IconButton(
              style: IconButton.styleFrom(
                  minimumSize: const Size(32, 32),
                  maximumSize: const Size(32, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              tooltip: '上个月',
              onPressed: () => _shift(-1),
              icon: const Icon(Icons.chevron_left, size: 18)),
          IconButton(
              style: IconButton.styleFrom(
                  minimumSize: const Size(32, 32),
                  maximumSize: const Size(32, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              tooltip: '下个月',
              onPressed: () => _shift(1),
              icon: const Icon(Icons.chevron_right, size: 18)),
        ]),
        if (_months) ...[
          DropdownButton<int>(
            value: widget.month.year,
            isExpanded: true,
            items: [
              for (int year = math.min(_first.year, widget.month.year);
                  year <= math.max(_last.year, widget.month.year);
                  year++)
                DropdownMenuItem(
                    value: year,
                    child:
                        Text('$year 年', style: const TextStyle(fontSize: 13)))
            ],
            onChanged: (year) {
              if (year != null) {
                widget.onMonthChanged(DateTime(year, widget.month.month));
              }
            },
          ),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (int month = 1; month <= 12; month++)
                SizedBox(
                    width: 84,
                    child: TextButton(
                        onPressed: () {
                          widget.onMonthChanged(
                              DateTime(widget.month.year, month));
                          setState(() => _months = false);
                        },
                        child: Text('$month 月')))
            ],
          ),
        ] else ...[
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                for (final name in ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(
                      child: Center(
                          child: Text(name,
                              style: TextStyle(
                                  fontSize: 10, color: tokens.textMuted))))
              ])),
          for (int week = 0; week < 6; week++)
            Row(children: [
              for (int day = 0; day < 7; day++)
                Expanded(child: Builder(builder: (context) {
                  final date = DateTime(widget.month.year, widget.month.month,
                      1 - offset + week * 7 + day);
                  final selected = DateUtils.isSameDay(date, widget.selected) ||
                      DateUtils.isSameDay(date, widget.start) ||
                      DateUtils.isSameDay(date, widget.end);
                  final start = widget.start, end = widget.end;
                  final inRange = start != null &&
                      end != null &&
                      date.isAfter(start) &&
                      date.isBefore(end);
                  final enabled = _allowed(date);
                  return Padding(
                      padding: const EdgeInsets.all(1.5),
                      child: SizedBox(
                        height: dayHeight,
                        child: TextButton(
                          key: ValueKey(
                              'calendar-day-${DateFormat('yyyy-MM-dd').format(date)}'),
                          onPressed:
                              enabled ? () => widget.onSelect(date) : null,
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            backgroundColor: selected
                                ? tokens.primaryAccent
                                : inRange
                                    ? tokens.mutedBackground
                                    : Colors.transparent,
                            foregroundColor: selected
                                ? context.colors.onPrimary
                                : date.month == widget.month.month
                                    ? tokens.textPrimary
                                    : tokens.textMuted,
                            disabledForegroundColor: tokens.disabledText,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(7),
                                side: BorderSide(
                                    color: date == today && !selected
                                        ? tokens.border
                                        : Colors.transparent)),
                          ),
                          child: Text('${date.day}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal)),
                        ),
                      ));
                })),
            ]),
        ],
      ]),
    );
  }
}

/// 标题和操作区固定，日历或输入错误内容在中间滚动。
class DesktopPickerPanel extends StatelessWidget {
  const DesktopPickerPanel(
      {super.key,
      required this.title,
      required this.children,
      required this.footer});
  final String title;
  final List<Widget> children;
  final Widget footer;
  @override
  Widget build(BuildContext context) => Column(children: [
        DesktopPickerHeader(title: title),
        Expanded(
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children))),
        Divider(height: 1, color: context.tokens.divider),
        footer,
      ]);
}
