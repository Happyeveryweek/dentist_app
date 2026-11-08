import 'package:dentist_app/features/ai_assistant/services/patient_phone_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('单个电话按原号码显示', () {
    expect(patientPhoneDisplay(' 13800000000 '), '13800000000');
  });
  test('JSON 电话列表显示号码，原始字段保持原样', () {
    const stored = '["13800000000","13900000000"]';
    expect(patientPhoneDisplay(stored), '13800000000、13900000000');
    expect(stored, '["13800000000","13900000000"]');
    expect(patientPhoneDisplay('["13800000000"]'), '13800000000');
  });
  test('空值及无法读取的电话列表不显示原始存储内容', () {
    for (final value in [null, '', '[]', '["', '  ']) {
      expect(patientPhoneDisplay(value), '未填写');
    }
  });
}
