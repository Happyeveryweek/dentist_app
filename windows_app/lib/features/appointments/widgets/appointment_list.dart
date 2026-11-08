import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../models/appointment.dart';
import '../../../models/appointment_status.dart';
import '../../../theme/medical_semantic_colors.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../../../widgets/data_list/data_list.dart';
import '../../../widgets/desktop_tooltip.dart';
import 'package:dentist_app_windows/utils/refresh_with_sync.dart';

/// 预约列表列定义。
const List<DataListColumn> appointmentListColumns = [
  DataListColumn('时间', width: 56),
  DataListColumn('患者', flex: 3),
  DataListColumn('牙位', flex: 3, minTableWidth: 820),
  DataListColumn('治疗项目', flex: 3),
  DataListColumn('费用', width: 88, alignEnd: true, minTableWidth: 980),
  DataListColumn('状态', flex: 2),
];

/// 预约列表：按日期分组，逾期未处理的日期组以警示色标注。
/// 需放在 [DataListCard] 内（由调用方提供表头与分页）。
class AppointmentList extends StatelessWidget {
  final List<Appointment> appointments;
  final bool isLoading;
  final VoidCallback onRefresh;
  final Function(Appointment) onView;
  final Function(Appointment) onEdit;
  final Function(Appointment) onDelete;
  final Function(Appointment, String) onStatusChanged;

  const AppointmentList({
    Key? key,
    required this.appointments,
    required this.isLoading,
    required this.onRefresh,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onStatusChanged,
  }) : super(key: key);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool isOverdue(Appointment ap, DateTime today) =>
      _day(ap.appointmentDate).isBefore(today) &&
      AppointmentStatus.tryParse(ap.status) == AppointmentStatus.scheduled;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (appointments.isEmpty) {
      return Center(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event_note, size: 64, color: context.tokens.iconMuted),
          const SizedBox(height: 12),
          const Text('暂无预约记录',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ));
    }

    final now = DateTime.now();
    final today = _day(now);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);

    // 构建分组条目：日期组（逾期的单独成组）+ 预约行。
    final entries = <Object>[];
    String? lastKey;
    for (final ap in appointments) {
      final date = _day(ap.appointmentDate);
      final overdue = isOverdue(ap, today);
      final key = '${date.toIso8601String()}|$overdue';
      if (key != lastKey) {
        final label = date == today
            ? '今天'
            : date == tomorrow
                ? '明天'
                : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
        entries.add(_Group(label, overdue));
        lastKey = key;
      }
      entries.add(ap);
    }

    return RefreshIndicator(
      onRefresh: () => refreshWithSync(context, onRefresh),
      child: ListView.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          if (entry is _Group) {
            return DataListGroupHeader(
              title: entry.overdue ? '${entry.label} · 逾期未处理' : entry.label,
              color: entry.overdue ? context.tokens.warning : null,
            );
          }
          final ap = entry as Appointment;
          return AppointmentListRow(
            appointment: ap,
            onView: () => onView(ap),
            onEdit: () => onEdit(ap),
            onDelete: () => onDelete(ap),
            onStatusChanged: (status) => onStatusChanged(ap, status),
          );
        },
      ),
    );
  }
}

class _Group {
  const _Group(this.label, this.overdue);
  final String label;
  final bool overdue;
}

/// 解析后的预约治疗信息（牙位、治疗项目）。
class AppointmentTreatmentInfo {
  const AppointmentTreatmentInfo(this.teeth, this.treatments);

  final String teeth;
  final String treatments;

  static const _fieldMapping = {
    'topLeft': '右上',
    'topRight': '左上',
    'bottomLeft': '右下',
    'bottomRight': '左下',
    'upperLeft': '右上',
    'upperRight': '左上',
    'lowerLeft': '右下',
    'lowerRight': '左下',
  };

  static AppointmentTreatmentInfo parse(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const AppointmentTreatmentInfo('', '常规复诊');
    }
    try {
      final Map<String, dynamic> data = json.decode(raw);
      final teethParts = <String>[];
      final teethData = data['teethData'];
      if (teethData is List) {
        for (final t in teethData) {
          final tooth = Map<String, dynamic>.from(t as Map);
          final positions = <String>[];
          _fieldMapping.forEach((field, label) {
            final v = tooth[field];
            if (v != null && v.toString().isNotEmpty) {
              positions.add('$label $v');
            }
          });
          if (positions.isNotEmpty) teethParts.add(positions.join('、'));
        }
      }
      final treatments = data['treatments'] is List
          ? List<String>.from(data['treatments'])
          : const <String>[];
      return AppointmentTreatmentInfo(
        teethParts.join('；'),
        treatments.isEmpty ? '常规复诊' : treatments.join('、'),
      );
    } catch (_) {
      return AppointmentTreatmentInfo('', raw);
    }
  }
}

class AppointmentListRow extends StatelessWidget {
  const AppointmentListRow({
    super.key,
    required this.appointment,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onStatusChanged,
  });

  final Appointment appointment;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<String> onStatusChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final d = appointment.appointmentDate;
    final time =
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final info = AppointmentTreatmentInfo.parse(appointment.treatmentType);
    final cost = appointment.cost;
    final name = appointment.patient?.name ?? '未知患者';
    final isFemale = appointment.patient?.gender == '女';
    return DataListRow(
      onTap: onView,
      cells: [
        CellText(time, bold: true, color: tokens.primaryAccent, tabular: true),
        AvatarNameCell(
          name: name,
          color: isFemale
              ? MedicalSemanticColors.femaleGender
              : MedicalSemanticColors.maleGender,
        ),
        DesktopTooltip(
          message: info.teeth,
          child: CellText(info.teeth.isEmpty ? '—' : info.teeth, muted: true),
        ),
        DesktopTooltip(
            message: info.treatments, child: CellText(info.treatments)),
        CellText(
          cost == null ? '—' : '¥${cost.toStringAsFixed(0)}',
          tabular: true,
          muted: cost == null,
        ),
        _StatusChipSelector(
          appointment: appointment,
          onChanged: onStatusChanged,
        ),
      ],
      actions: DataListActions(
        onView: onView,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
    );
  }
}

/// 柔和状态标签，点击可切换状态。
class _StatusChipSelector extends StatelessWidget {
  const _StatusChipSelector({
    required this.appointment,
    required this.onChanged,
  });

  final Appointment appointment;
  final ValueChanged<String> onChanged;

  Color _color(BuildContext context, AppointmentStatus? status) {
    final tokens = context.tokens;
    switch (status) {
      case AppointmentStatus.scheduled:
        return tokens.info;
      case AppointmentStatus.completed:
        return tokens.success;
      case AppointmentStatus.cancelled:
        return tokens.textMuted;
      case AppointmentStatus.missed:
      case null:
        return tokens.warning;
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = AppointmentStatus.tryParse(appointment.status);
    if (current == null) {
      return SoftChip(
        label: appointment.status,
        color: context.tokens.textMuted,
      );
    }
    final color = _color(context, current);
    return CompactPopupMenuButton<AppointmentStatus>(
      value: current,
      itemHeight: 36,
      menuMaxHeight: 200,
      menuWidth: 120,
      borderRadius: 8,
      items: AppointmentStatus.values
          .map(
            (status) => CompactDropdownItem<AppointmentStatus>(
              value: status,
              child: Text(
                status.displayName,
                style: TextStyle(
                  color: _color(context, status),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          )
          .toList(),
      onSelected: (status) {
        if (status != null && status != current) {
          onChanged(status.storageValue);
        }
      },
      childBuilder: (context, isOpen) => Container(
        padding: const EdgeInsets.only(left: 9, right: 4, top: 2, bottom: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current.displayName,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            Icon(
              isOpen
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}
