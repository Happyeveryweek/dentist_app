import 'package:dentist_app_windows/data_sources/sqlite_material_data_source.dart';
import 'package:dentist_app_windows/models/schemas/sqlite_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  late SqliteMaterialDataSource dataSource;

  setUp(() async {
    sqfliteFfiInit();
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute(SQLiteMaterialsTableSchema().createTableSql);
    dataSource = SqliteMaterialDataSource(database);
  });

  tearDown(() => database.close());

  Future<void> insertMaterial(int id, String? code) =>
      database.insert('materials', {
        'id': id,
        'material_name': '测试材料$id',
        'material_code': code,
        'created_at': '2026-11-06 10:00:00',
        'updated_at': '2026-11-06 10:00:00',
      });

  test('已有 M 编码时返回最大数字编码的下一号，查询不修改材料', () async {
    await insertMaterial(1, 'M301');
    await insertMaterial(2, 'M318');
    await insertMaterial(3, 'X9999');
    await insertMaterial(4, null);
    final before = await database.query('materials', orderBy: 'id');

    expect(await dataSource.getNextMaterialCode(), 'M319');
    expect(await database.query('materials', orderBy: 'id'), before);
  });

  test('跨位数按编码数字排序，不按文本或材料 ID 排序', () async {
    await insertMaterial(1, 'M1000');
    await insertMaterial(8, 'M999');

    expect(await dataSource.getNextMaterialCode(), 'M1001');
  });

  test('空材料表保持首个编码 M301', () async {
    expect(await dataSource.getNextMaterialCode(), 'M301');
  });

  test('没有 M 编码时保持按最大材料 ID 生成的既有规则', () async {
    await insertMaterial(2, 'X9999');
    await insertMaterial(7, null);

    expect(await dataSource.getNextMaterialCode(), 'M308');
  });
}
