import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql1/mysql1.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app_windows/providers/database_provider.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/models/schemas/table_schema.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';

class _TrapConnection implements MySqlConnection {
  final queries = <String>[];
  @override
  Future<Results> query(String sql, [List<Object?>? args]) async {
    queries.add(sql);
    throw StateError('独立 SQLite 操作不应调用 MySQL');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StandaloneDatabase extends DatabaseProvider {
  _StandaloneDatabase(this.db, this.connection);
  final Database db;
  final MySqlConnection connection;
  @override
  Database get database => db;
  @override
  String get dataSourceType => 'sqlite';
  @override
  MySqlConnection get mysqlConnection => connection;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('独立 SQLite 材料增改删即使存在 MySQL 连接也不执行旧补写', () async {
    final root = await Directory.systemTemp.createTemp('no-legacy-sync-');
    final cache =
        await openDatabase('${root.path}/local.sqlite', singleInstance: false);
    await cache.execute(
        TableSchemaFactory.getSchema('materials', DatabaseType.sqlite)
            .createTableSql);
    final connection = _TrapConnection();
    final runtime = SyncRuntime.instance;
    runtime.session = null;
    runtime.configurationRequiresRestart = false;
    runtime.requiresConfiguredSession = false;
    runtime.coordinator.enterStandalone();
    final provider = MaterialProvider();
    try {
      await provider
          .initializeFromDatabase(_StandaloneDatabase(cache, connection));
      final id = await provider.addMaterial(MaterialInfo(
          materialName: '测试材料', materialType: '其他', defaultPrice: 12.50));
      await Future<void>.delayed(Duration.zero);
      expect(connection.queries, isEmpty);
      expect((await cache.query('materials')).single['id'], id);
      expect(
          await provider.updateMaterial(MaterialInfo(
              id: id,
              materialName: '更新材料',
              materialType: '其他',
              defaultPrice: 15)),
          isTrue);
      expect((await cache.query('materials')).single['material_name'], '更新材料');
      expect(await provider.deleteMaterial(id), isTrue);
      expect(await cache.query('materials'), isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(connection.queries, isEmpty);
    } finally {
      provider.dispose();
      await cache.close();
      await root.delete(recursive: true);
    }
  });
}
