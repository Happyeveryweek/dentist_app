import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:dentist_app_windows/services/data_sync/structure_report.dart';
import 'package:dentist_app_windows/services/data_sync/sync_structure_inspector.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';

void main() {
  final raw = Platform.environment['MYSQL_STRUCTURE_READONLY_TARGET'];
  test('真实 MySQL 驱动仅用只读查询读取结构并给出分级结果', () async {
    final target = SyncMysqlTarget.parse(jsonDecode(raw ?? '{}'));
    final db = await SyncSessionFactory.connectExplicitMysql(target);
    try {
      await db.query('START TRANSACTION READ ONLY');
      final report = await SyncStructureInspector(SyncTableRegistry.instance)
          .diagnoseMysql(db);
      expect(report.completed, isTrue, reason: report.summary);
      expect(report.count(StructureSeverity.unknown), 0);
      expect(report.hasUnavailable, isFalse,
          reason: report.issues
              .where((item) => item.severity == StructureSeverity.unavailable)
              .map((item) => item.description)
              .join('\n'));
      expect(report.tables, hasLength(18));
      // 这里只输出分类数量，不输出账户、连接目标、默认值或业务内容。
      debugPrint(report.summary);
    } finally {
      await db.query('ROLLBACK');
      await db.close();
    }
  }, skip: raw == null ? '未显式指定只读结构检查目标' : false);
}
