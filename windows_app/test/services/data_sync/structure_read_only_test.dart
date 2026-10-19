import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app_windows/features/settings/services/database_structure_detection_service.dart';
import 'package:dentist_app_windows/models/database_structure_log.dart';

void main() {
  setUpAll(() { sqfliteFfiInit(); databaseFactory = databaseFactoryFfi; });
  test('旧结构检测入口及日志保存不建表、不补列、不改业务记录', () async {
    final root = await Directory.systemTemp.createTemp('structure-read-only-');
    final db = await databaseFactoryFfi.openDatabase('${root.path}/legacy.sqlite');
    try {
      await db.execute('CREATE TABLE patients (id INTEGER PRIMARY KEY, name TEXT)');
      await db.insert('patients', {'id':1,'name':'保留原数据'});
      final before = await db.rawQuery('SELECT sql FROM sqlite_master ORDER BY name');
      final service = DatabaseStructureDetectionService(logFilePath:'${root.path}/structure_checks.json');
      service.setDatabaseConnection(database:db);
      final result = await service.detectAndUpdateDatabaseStructure(targetDataSource:'sqlite');
      expect(result['structureChanges'],0);
      expect(result['errors'],isNotEmpty);
      await service.saveDatabaseStructureLog(DatabaseStructureLog(dataSourceType:'sqlite',detectionTime:DateTime.now(),status:'差异报告',
        requiredTables:13,missingTables:12,structureChanges:0,errors:List<String>.from(result['errors']),details:Map<String,dynamic>.from(result['details']),summary:'只读'));
      expect(await service.getDatabaseStructureLogs(),hasLength(1));
      expect(await db.rawQuery('SELECT sql FROM sqlite_master ORDER BY name'),before);
      expect((await db.query('patients')).single['name'],'保留原数据');
    } finally {await db.close();await root.delete(recursive:true);}
  });
}
