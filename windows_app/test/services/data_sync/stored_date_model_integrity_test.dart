import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/appointment.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/purchase_record.dart';
import 'package:dentist_app_windows/models/purchase_item.dart';
import 'package:dentist_app_windows/models/patient_material.dart';
import 'package:dentist_app_windows/models/material_image.dart';
import 'package:dentist_app_windows/models/patient_medical_record.dart';
import 'package:dentist_app_windows/models/medical_record_template.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';

import 'package:dentist_app_windows/utils/datetime_formatter.dart';

void main() {
  final registry = SyncTableRegistry.instance;
  final readers = <String, Map<String, dynamic> Function(Map<String, dynamic>)>{
    'patients': (r) => Patient.fromMap(r).toMap(),
    'appointments': (r) => Appointment.fromMap(r).toMap(),
    'users': (r) => User.fromMap(r).toMap(),
    'materials': (r) => MaterialInfo.fromMap(r).toMap(),
    'financial_records': (r) => FinancialRecord.fromMap(r).toMap(),
    'financial_items': (r) => FinancialItem.fromMap(r).toMap(),
    'purchase_records': (r) => PurchaseRecord.fromMap(r).toMap(),
    'purchase_items': (r) => PurchaseItem.fromMap(r).toMap(),
    'patient_materials': (r) => PatientMaterial.fromMap(r).toMap(),
    'material_images': (r) => MaterialImage.fromMap(r).toMap(),
    'patient_medical_records': (r) => PatientMedicalRecord.fromMap(r).toMap(),
    'medical_record_templates': (r) => MedicalRecordTemplate.fromMap(r).toMap(),
  };
  for (final entry in readers.entries) {
    final table = registry.require(entry.key);
    final row = <String, dynamic>{
      for (final c in table.columns)
        c.name: switch (c.logicalType) {
          'integer' => 1,
          'float' => 1.0,
          'decimal' => '1.25',
          'datetime' => '2024-03-05 19:29:06',
          'date' => '2024-03-05',
          'time' => '09:00:00',
          'blob' => Uint8List.fromList([1, 2]),
          'json' => '{}',
          _ => 'fixture',
        }
    };
    for (final key in ['created_at', 'updated_at']) {
      if (row.containsKey(key)) row[key] = '2024-03-05 19:29:06';
    }
    if (row.containsKey('gender')) row['gender'] = '男';
    if (row.containsKey('role')) row['role'] = 'admin';
    if (row.containsKey('status')) row['status'] = 'scheduled';
    final output = entry.value(row);
    final keys = table.columns.where((c) =>
        (c.logicalType == 'date' ||
            c.logicalType == 'datetime' ||
            c.name == 'created_at' ||
            c.name == 'updated_at') &&
        output.containsKey(c.name));
    for (final c in keys) {
      for (final raw in [
        '2024/3/5 19:29:06.434',
        '2024.3.5',
        '2024-03-05T19:29:06.434'
      ]) {
        test('${entry.key}.${c.name} 兼容旧日期：$raw', () {
          final map = entry.value({...row, c.name: raw});
          final parsed = DateTimeFormatter.fromStored(map[c.name]);
          expect([parsed.year, parsed.month, parsed.day], [2024, 3, 5]);
        });
      }
      for (final raw in <Object?>[null, 'bad', '2025-02-30']) {
        test('${entry.key}.${c.name} 拒绝损坏日期：$raw', () {
          expect(
              () => entry.value({...row, c.name: raw}), throwsFormatException);
        });
      }
    }
  }
}
