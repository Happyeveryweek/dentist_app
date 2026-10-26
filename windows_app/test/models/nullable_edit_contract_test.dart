import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/models/user.dart';

void main() {
  test('材料仅改名称时不把 NULL 编码和描述改为空字符串', () {
    final material = MaterialInfo.fromMap({
      'id': 1,
      'material_name': '旧名称',
      'material_type': '其他',
      'material_code': null,
      'description': null,
      'specification': null,
      'supplier': null,
      'unit': null,
      'default_price': '1.25',
      'stock_quantity': 0,
      'min_stock': 0,
      'created_at': '2026-10-01 09:00:00',
      'updated_at': '2026-10-01 09:00:00',
    });
    final result = material.copyWith(materialName: '新名称').toMap();
    expect(result['material_name'], '新名称');
    for (final field in [
      'material_code',
      'description',
      'specification',
      'supplier',
      'unit'
    ]) {
      expect(result[field], isNull, reason: field);
    }
  });
  test('用户仅改名称时不把可空资料改为空字符串', () {
    final user = User.fromMap({
      'id': 1,
      'username': 'old',
      'password': 'fixture',
      'role': 'doctor',
      'email': null,
      'doctor': null,
      'avatar': null,
      'module_permissions': null,
      'image_data': null,
      'created_at': '2026-10-01 09:00:00',
    });
    final result = user.copyWith(username: 'new').toMap();
    expect(result['username'], 'new');
    for (final field in [
      'email',
      'doctor',
      'avatar',
      'module_permissions',
      'image_data'
    ]) {
      expect(result[field], isNull, reason: field);
    }
  });
}
