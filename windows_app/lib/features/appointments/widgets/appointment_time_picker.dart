import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/desktop_picker.dart';

// 十字画笔
class CrossPainter extends CustomPainter {
  final Color lineColor;

  const CrossPainter({required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.5;

    // 绘制水平线 - 占据整个宽度
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      paint,
    );

    // 绘制垂直线 - 高度约为三个字符高度
    double verticalHeight = 40; // 调整为合适的高度
    double startY = size.height / 2 - verticalHeight / 2;
    double endY = size.height / 2 + verticalHeight / 2;

    canvas.drawLine(
      Offset(size.width / 2, startY),
      Offset(size.width / 2, endY),
      paint,
    );
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}

class ModernTimePickerDialog extends StatefulWidget {
  const ModernTimePickerDialog({super.key, required this.initialTime});
  final TimeOfDay initialTime;
  static Future<TimeOfDay?> show(BuildContext context,
          {required TimeOfDay initialTime}) =>
      DesktopPicker.show<TimeOfDay>(context,
          width: 290,
          height: 400,
          child: ModernTimePickerDialog(initialTime: initialTime));
  @override
  State<ModernTimePickerDialog> createState() => ModernTimePickerDialogState();
}

class ModernTimePickerDialogState extends State<ModernTimePickerDialog> {
  late int _hour = widget.initialTime.hour;
  late int _minute = widget.initialTime.minute;
  late final _input = TextEditingController(
      text:
          '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}');
  late final _hours = ScrollController(
      initialScrollOffset:
          (_hour * 36 - 65).clamp(0.0, 24.0 * 36 - 166).toDouble());
  String? _error;
  void _sync() {
    _input.text =
        '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}';
    _error = null;
  }

  void _submit() {
    final match =
        RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(_input.text.trim());
    if (match == null) {
      setState(() => _error = '请输入有效时间，例如 09:00');
      return;
    }
    final hour = int.tryParse(match.group(1) ?? '');
    final minute = int.tryParse(match.group(2) ?? '');
    if (hour == null || minute == null) return;
    // 仍提供原来的四个分钟选项，已有非整刻时间也可原样保留。
    if (![0, 15, 30, 45, widget.initialTime.minute].contains(minute)) {
      setState(() => _error = '分钟请选择 00、15、30、45');
      return;
    }
    DesktopPicker.close(context, TimeOfDay(hour: hour, minute: minute));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DesktopPickerPanel(
        title: '选择时间',
        footer: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                      onPressed: () => DesktopPicker.close(context),
                      style: DesktopPicker.actionStyle,
                      child: const Text('取消', style: TextStyle(fontSize: 12))),
                  FilledButton(
                      onPressed: _submit,
                      style: DesktopPicker.actionStyle,
                      child: const Text('确定时间', style: TextStyle(fontSize: 12)))
                ])),
        children: [
          Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                  controller: _input,
                  style: TextStyle(fontSize: 20, color: tokens.textPrimary),
                  decoration: InputDecoration(
                      isDense: true,
                      labelText: '24 小时制',
                      errorText: _error,
                      prefixIcon: const Icon(Icons.schedule, size: 20)),
                  onSubmitted: (_) => _submit())),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Column(children: [
                  Text('小时',
                      style: TextStyle(fontSize: 11, color: tokens.textMuted)),
                  const SizedBox(height: 8),
                  SizedBox(
                      height: 166,
                      child: Scrollbar(
                          controller: _hours,
                          child: ListView.builder(
                              controller: _hours,
                              itemExtent: 36,
                              itemCount: 24,
                              itemBuilder: (context, hour) => TextButton(
                                    key: ValueKey('picker-hour-$hour'),
                                    onPressed: () => setState(() {
                                      _hour = hour;
                                      _sync();
                                    }),
                                    style: TextButton.styleFrom(
                                        backgroundColor: hour == _hour
                                            ? tokens.mutedBackground
                                            : null),
                                    child: Text(
                                        '${hour.toString().padLeft(2, '0')} 时',
                                        style: const TextStyle(fontSize: 13)),
                                  ))))
                ])),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(children: [
                  Text('分钟',
                      style: TextStyle(fontSize: 11, color: tokens.textMuted)),
                  const SizedBox(height: 8),
                  for (final minute in {
                    ...[0, 15, 30, 45],
                    widget.initialTime.minute
                  }.toList()
                    ..sort())
                    Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                                key: ValueKey('picker-minute-$minute'),
                                onPressed: () => setState(() {
                                      _minute = minute;
                                      _sync();
                                    }),
                                style: DesktopPicker.optionStyle(context,
                                    selected: _minute == minute),
                                child: Text(
                                    '${minute.toString().padLeft(2, '0')} 分',
                                    style: const TextStyle(fontSize: 12))))),
                ])),
              ])),
          const SizedBox(height: 12),
        ]);
  }

  @override
  void dispose() {
    _input.dispose();
    _hours.dispose();
    super.dispose();
  }
}
