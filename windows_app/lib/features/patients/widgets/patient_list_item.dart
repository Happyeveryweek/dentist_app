import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/patient.dart';
import '../../../theme/medical_semantic_colors.dart';
import '../../../utils/log_manager.dart';
import '../../../widgets/data_list/data_list.dart';

/// 患者列表列定义（表头与行共用）。
const List<DataListColumn> patientListColumns = [
  DataListColumn('患者', flex: 3),
  DataListColumn('性别/年龄', flex: 2, minTableWidth: 760),
  DataListColumn('病历号', flex: 2),
  DataListColumn('电话', flex: 3),
  DataListColumn('初诊日期', flex: 2, minTableWidth: 900),
  DataListColumn('最近更新', flex: 3, minTableWidth: 1000),
  DataListColumn('地址', flex: 3, minTableWidth: 1100),
];

class PatientListItem extends StatelessWidget {
  final Patient patient;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onEditPermissionDenied;
  final VoidCallback onDeletePermissionDenied;

  const PatientListItem({
    Key? key,
    required this.patient,
    required this.canEdit,
    required this.canDelete,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onEditPermissionDenied,
    required this.onDeletePermissionDenied,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isFemale = patient.gender == '女';
    final address = patient.address;
    return DataListRow(
      onTap: onView,
      cells: [
        AvatarNameCell(
          name: patient.name,
          color: isFemale
              ? MedicalSemanticColors.femaleGender
              : MedicalSemanticColors.maleGender,
        ),
        CellText('${patient.gender} · ${patient.age}岁', muted: true),
        CellText(patient.medicalRecordNumber?.toString() ?? '—', tabular: true),
        CellText(displayPhone(patient.phone), tabular: true),
        CellText(
          DateFormat('yyyy-MM-dd').format(patient.firstVisitDate),
          muted: true,
          tabular: true,
        ),
        Tooltip(
          message: DateFormat('yyyy-MM-dd HH:mm:ss').format(patient.updatedAt),
          child: CellText(
            DateFormat('yyyy-MM-dd HH:mm').format(patient.updatedAt),
            muted: true,
            tabular: true,
          ),
        ),
        CellText(
          address == null || address.isEmpty ? '—' : address,
          muted: true,
        ),
      ],
      actions: DataListActions(
        onView: onView,
        onEdit: onEdit,
        onDelete: onDelete,
        canEdit: canEdit,
        canDelete: canDelete,
        onEditDenied: onEditPermissionDenied,
        onDeleteDenied: onDeletePermissionDenied,
      ),
    );
  }

  /// 电话展示：多个号码时显示第一个并附加数量。
  static String displayPhone(dynamic phone) {
    if (phone == null || phone.toString().isEmpty) {
      return '未设置';
    }

    final phoneStr = phone.toString();

    if (phoneStr.startsWith('[') && phoneStr.endsWith(']')) {
      try {
        final phones = jsonDecode(phoneStr) as List<dynamic>;
        if (phones.isEmpty) {
          return '未设置';
        }
        if (phones.length > 1) {
          return '${phones[0]} (+${phones.length - 1})';
        }
        return phones[0].toString();
      } catch (e) {
        LogManager.e('PatientListItem', '解析电话号码JSON失败', error: e);
        final content = phoneStr.substring(1, phoneStr.length - 1);
        final regex = RegExp(r'"([^"]*)"');
        final matches = regex.allMatches(content);
        var parts = <String>[];

        for (final match in matches) {
          final group = match.group(1);
          if (group != null && group.isNotEmpty) {
            parts.add(group);
          }
        }

        if (parts.isEmpty) {
          parts = content.split(',').map((p) => p.trim()).toList();
          parts = parts.map((p) {
            if ((p.startsWith('"') && p.endsWith('"')) ||
                (p.startsWith("'") && p.endsWith("'"))) {
              return p.substring(1, p.length - 1);
            }
            return p;
          }).toList();
        }

        if (parts.isNotEmpty) {
          if (parts.length > 1) {
            return '${parts[0]} (+${parts.length - 1})';
          }
          return parts[0];
        }

        return phoneStr;
      }
    } else if (phoneStr.contains(',')) {
      final cleanParts = phoneStr
          .split(',')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (cleanParts.isEmpty) {
        return '未设置';
      }
      if (cleanParts.length > 1) {
        return '${cleanParts[0]} (+${cleanParts.length - 1})';
      }
      return cleanParts[0];
    }

    return phoneStr;
  }
}
