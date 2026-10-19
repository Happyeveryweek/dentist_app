import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'isolated_test_mysql.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';

void main() {
  test('只读确认 dental_clinic_test 的连接与表清单', () async {
    final db = await IsolatedTestMysql.open();
    try {
      final rows = await db.query(
          'SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE()');
      // Only schema names and counts; no host, accounts or business data.
      expect(rows.every((r) => r['TABLE_NAME'] is String), isTrue);
      for (final table in SyncTableRegistry.instance.replicationOrder) {
        final missing = await db.query(
            'SELECT id FROM `${table.name}` WHERE id NOT IN (SELECT record_id FROM app_sync_row_state WHERE table_name = ?)',
            [table.name]);
        expect(missing, isEmpty, reason: '${table.name} 存在未登记同步版本的记录');
      }
    } finally {
      await db.close();
    }
  }, skip: Platform.environment['DENTIST_ENABLE_ISOLATED_MYSQL'] != '1');
}
