import 'dart:convert';
import 'package:dentist_app/features/patients/services/patient_statistics.dart';
import 'package:dentist_app/models/database_models.dart';
import 'package:flutter_test/flutter_test.dart';

Patient patient(
  int id,
  String first, {
  int age = 30,
  String gender = '男',
  String? address,
  Map<String, Object?> visits = const {},
}) => Patient(
  id: id,
  name: '患者$id',
  age: age,
  gender: gender,
  phone: '',
  address: address,
  firstVisitDate: DateTime.parse(first),
  dentalCondition: jsonEncode(visits),
);

void main() {
  test('初诊范围包含首尾日，复诊趋势包含早年患者，同月多个十字不重复计人数', () {
    final old = patient(
      1,
      '2024-01-01',
      visits: {
        'date-0': '2026/11/1',
        'date-1': '2026年11月5日',
        'date-3': '2026.12.1',
      },
    );
    final rows = [
      old,
      patient(2, '2026-11-30T23:59:59'),
      patient(3, '2026-12-01'),
    ];
    final before = rows.map((p) => p.toMap()).toList();
    final stats = PatientStatistics(
      rows,
      DateTime(2026, 11),
      DateTime(2026, 11, 30),
    );
    expect(stats.firstVisits.map((p) => p.id), [2]);
    expect(stats.monthlyFirstVisits['2026-11']?.length, 1);
    expect(stats.monthlyVisits['2026-11']?.map((p) => p.id), [1, 2]);
    expect(stats.invalidVisitDates, 0);
    expect(rows.map((p) => p.toMap()).toList(), before);
  });
  test('合法旧日期兼容；坏日期不补今天，也不丢弃同患者其他有效就诊', () {
    final stats = PatientStatistics(
      [
        patient(
          1,
          '2023-01-01',
          visits: {
            'date-0': 'bad',
            'date-1': '2026-11-05T23:00:00Z',
            'date-2': '2026-02-30',
          },
        ),
      ],
      DateTime(2026, 11, 5),
      DateTime(2026, 11, 5),
    );
    expect(stats.monthlyVisits['2026-11']?.length, 1);
    expect(stats.invalidVisitDates, 2);
  });
  test('缺失月份补零，未知性别单列，年龄分界与完整地址分组正确', () {
    final rows = [
      for (final age in [18, 19, 30, 31, 45, 46, 60, 61])
        patient(age, '2026-11-01', age: age, gender: '女', address: '濮阳市华龙区测试村'),
      patient(100, '2026-11-02', age: -1, gender: '', address: ' '),
    ];
    final stats = PatientStatistics(
      rows,
      DateTime(2026, 10),
      DateTime(2026, 12, 31),
    );
    expect(stats.monthlyVisits.keys, ['2026-10', '2026-11', '2026-12']);
    expect(stats.monthlyVisits['2026-10'], isEmpty);
    expect(stats.genders['女']?.length, 8);
    expect(stats.genders['未填写／其他']?.length, 1);
    expect(stats.ages.values.map((p) => p.length), [1, 2, 2, 2, 1, 1]);
    expect(stats.addresses['濮阳市']?.length, 8);
    expect(stats.addresses['未填写']?.length, 1);
    expect(stats.averageAge, 38.75);
  });
  test('空数据没有平均年龄，全部范围包含早于初诊的历史日期', () {
    final stats = PatientStatistics(
      [],
      DateTime(2026, 1),
      DateTime(2026, 1, 31),
    );
    expect(stats.averageAge, isNull);
    expect(stats.monthlyVisits['2026-01'], isEmpty);
    expect(
      PatientStatistics.earliestDate([
        patient(1, '2026-01-01', visits: {'date-0': '2020/2/3'}),
      ], DateTime(2026, 11)),
      DateTime(2020, 2, 3),
    );
  });
}
