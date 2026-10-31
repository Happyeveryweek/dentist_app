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

void main() {
  final registry = SyncTableRegistry.instance;
  final readers = <String, Map<String, dynamic> Function(Map<String, dynamic>)>{
    'patients': (row) => Patient.fromMap(row).toMap(),
    'appointments': (row) => Appointment.fromMap(row).toMap(),
    'users': (row) => User.fromMap(row).toMap(),
    'materials': (row) => MaterialInfo.fromMap(row).toMap(),
    'financial_records': (row) => FinancialRecord.fromMap(row).toMap(),
    'financial_items': (row) => FinancialItem.fromMap(row).toMap(),
    'purchase_records': (row) => PurchaseRecord.fromMap(row).toMap(),
    'purchase_items': (row) => PurchaseItem.fromMap(row).toMap(),
    'patient_materials': (row) => PatientMaterial.fromMap(row).toMap(),
    'material_images': (row) => MaterialImage.fromMap(row).toMap(),
    'patient_medical_records': (row) =>
        PatientMedicalRecord.fromMap(row).toMap(),
    'medical_record_templates': (row) =>
        MedicalRecordTemplate.fromMap(row).toMap(),
  };
  for (final entry in readers.entries) {
    for (final nullable in [false, true]) {
      test('${entry.key} 的模型字段适配当前副本结构，nullable=$nullable', () {
        final table = registry.require(entry.key);
        final row = <String, dynamic>{
          for (final column in table.columns)
            column.name: nullable && column.replicaNullable
                ? null
                : switch (column.logicalType) {
                    'integer' => 1,
                    'float' => 1.0,
                    'decimal' => '1.25',
                    'datetime' => '2026-10-23 09:30:00',
                    'date' => '2026-10-23',
                    'time' => '09:30:00',
                    'blob' => Uint8List.fromList([1, 2, 3]),
                    'json' => '{}',
                    _ => 'fixture',
                  },
        };
        for (final key in ['created_at', 'updated_at']) {
          if (row.containsKey(key)) row[key] = '2026-10-23 09:30:00';
        }
        if (row.containsKey('gender')) row['gender'] = '男';
        if (row.containsKey('role')) row['role'] = 'admin';
        if (row.containsKey('status')) row['status'] = 'scheduled';
        final mapped = entry.value(row);
        expect(mapped.keys.where((key) => table[key] == null), isEmpty);
        expect(mapped['id'], 1);
        // This validates field names and readable shapes, not lossless model round-tripping.
        // Raw synchronization remains the codec's responsibility.
      });
    }
  }
}
