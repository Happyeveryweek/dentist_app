import 'package:flutter/material.dart';
import 'package:dentist_app/widgets/confirm_dialogs.dart';
import 'package:dentist_app/widgets/modern_date_picker.dart';

import '../../../theme/app_theme.dart';
import '../models/dental_chart_data.dart';
import 'dental_cross_view.dart';
import 'tooth_picker_sheet.dart';

/// 牙齿状况编辑：按就诊日期分页，每个日期最多 3 个十字图 + 横线治疗文字。
class PatientDentalEditor extends StatefulWidget {
  final List<DentalVisit> initialVisits;
  final String currentDoctor;
  final ValueChanged<List<DentalVisit>> onChanged;

  const PatientDentalEditor({
    super.key,
    required this.initialVisits,
    required this.currentDoctor,
    required this.onChanged,
  });

  @override
  State<PatientDentalEditor> createState() => _PatientDentalEditorState();
}

class _PatientDentalEditorState extends State<PatientDentalEditor> {
  // 没有任何记录时默认放一个今天的就诊和一个空十字图；全空不会被保存。
  late final List<DentalVisit> _visits = [
    for (final v in widget.initialVisits) v.copyWith(),
    if (widget.initialVisits.isEmpty) _todayVisit(widget.currentDoctor),
  ];

  static DentalVisit _todayVisit(String doctor) {
    final now = DateTime.now();
    return DentalVisit(
      date: DateTime(now.year, now.month, now.day),
      createdByDoctor: doctor,
      charts: [DentalChartData()],
    );
  }

  int _selected = 0;

  void _emit() => widget.onChanged(List.unmodifiable(_visits));

  void _addVisit() {
    final today = DateTime.now();
    setState(() {
      _visits.insert(
        0,
        DentalVisit(
          date: DateTime(today.year, today.month, today.day),
          createdByDoctor: widget.currentDoctor,
          charts: [DentalChartData()],
        ),
      );
      _selected = 0;
    });
    _emit();
  }

  Future<void> _changeDate(int index) async {
    final picked = await showPickerSheet<DateTime>(
      context: context,
      builder:
          (_) => ModernDatePickerDialog(
            accentColor: AppTheme.pagePatient,
            initialDate: _visits[index].date,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final updated = _visits[index].copyWith(date: picked);
      _visits[index] = updated;
      _visits.sort((a, b) => b.date.compareTo(a.date));
      _selected = _visits.indexOf(updated);
    });
    _emit();
  }

  Future<void> _deleteVisit(int index) async {
    final ok = await DeleteConfirmDialogManager.show(
      context,
      message: '确定删除 ${_visits[index].dateLabel} 的牙齿记录吗？',
    );
    if (!ok || !mounted) return;
    setState(() {
      _visits.removeAt(index);
      if (_selected >= _visits.length) _selected = _visits.length - 1;
      if (_selected < 0) _selected = 0;
    });
    _emit();
  }

  void _setChart(int visit, int chart, DentalChartData? data) {
    setState(() {
      final charts = List.of(_visits[visit].charts);
      if (data == null) {
        charts.removeAt(chart);
      } else if (chart >= charts.length) {
        charts.add(data);
      } else {
        charts[chart] = data;
      }
      _visits[visit] = _visits[visit].copyWith(charts: charts);
    });
    _emit();
  }

  Future<void> _openPicker(int visit, int chart, DentalQuadrant q) async {
    final result = await ToothPickerSheet.show(
      context,
      chart: _visits[visit].charts[chart],
      chartNumber: chart + 1,
      initialQuadrant: q,
    );
    if (result != null && mounted) _setChart(visit, chart, result);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < _visits.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: ValueKey('visit-chip-$i'),
                    label: Text(_visits[i].dateLabel),
                    selected: i == _selected,
                    showCheckmark: false,
                    selectedColor: AppTheme.pagePatient,
                    labelStyle: TextStyle(
                      color: i == _selected ? Colors.white : kDentalSubText,
                    ),
                    onSelected: (_) => setState(() => _selected = i),
                  ),
                ),
              ActionChip(
                key: const ValueKey('add-visit'),
                avatar: const Icon(
                  Icons.add,
                  size: 16,
                  color: AppTheme.pagePatient,
                ),
                label: const Text(
                  '新增就诊',
                  style: TextStyle(color: AppTheme.pagePatient),
                ),
                onPressed: _addVisit,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_visits.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                '暂无牙齿记录，点击“新增就诊”开始填写',
                style: TextStyle(color: kDentalHint),
              ),
            ),
          )
        else
          _buildVisitCard(_selected),
        const SizedBox(height: 12),
        const Text(
          '象限按医生视角：左上=患者右上，右上=患者左上。横线上写本次治疗项目；'
          '只填横线也会保存，完全空白的图不保存。',
          style: TextStyle(fontSize: 12, color: kDentalHint, height: 1.5),
        ),
      ],
    );
  }

  Widget _buildVisitCard(int index) {
    final visit = _visits[index];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${visit.dateLabel} 就诊',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: kDentalText,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _changeDate(index),
                icon: const Icon(Icons.calendar_today, size: 15),
                label: const Text('改日期'),
              ),
              IconButton(
                key: const ValueKey('delete-visit'),
                tooltip: '删除此日期记录',
                icon: const Icon(Icons.delete_outline, color: kDentalSubText),
                onPressed: () => _deleteVisit(index),
              ),
            ],
          ),
          if (visit.createdByDoctor.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: DoctorChip(name: visit.createdByDoctor),
            ),
          for (var c = 0; c < visit.charts.length; c++) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F3F4),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '图 ${c + 1}',
                    style: const TextStyle(fontSize: 12, color: kDentalSubText),
                  ),
                ),
                const Spacer(),
                const Text(
                  '点象限编辑',
                  style: TextStyle(fontSize: 12, color: kDentalHint),
                ),
                IconButton(
                  key: ValueKey('remove-chart-$c'),
                  visualDensity: VisualDensity.compact,
                  tooltip: '移除此图',
                  icon: const Icon(Icons.close, size: 18, color: kDentalHint),
                  onPressed: () => _setChart(index, c, null),
                ),
              ],
            ),
            DentalCrossView(
              key: ValueKey('cross-$index-$c'),
              chart: visit.charts[c],
              onQuadrantTap: (q) => _openPicker(index, c, q),
              onTreatmentTap:
                  () => _openPicker(index, c, DentalQuadrant.topLeft),
            ),
          ],
          if (visit.charts.length < DentalVisit.maxCharts)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('add-chart'),
                onPressed:
                    () => _setChart(
                      index,
                      visit.charts.length,
                      DentalChartData(),
                    ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('添加十字图（最多 3 个）'),
              ),
            ),
        ],
      ),
    );
  }
}

/// “创建医生”小标签。
class DoctorChip extends StatelessWidget {
  final String name;
  const DoctorChip({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.patientSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.person_outline,
            size: 13,
            color: AppTheme.pagePatient,
          ),
          const SizedBox(width: 3),
          Text(
            '创建医生: $name',
            style: const TextStyle(fontSize: 12, color: AppTheme.pagePatient),
          ),
        ],
      ),
    );
  }
}
