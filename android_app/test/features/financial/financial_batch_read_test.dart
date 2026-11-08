import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/data_sources/financial_data_source.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/financial_provider.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/replica_data_sources.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app/models/financial_record.dart';
import 'package:dentist_app/models/financial_item.dart';
import 'package:dentist_app/screens/financial_management_screen.dart';
import 'package:dentist_app/features/financial/widgets/financial_management_screen_body.dart';
import 'package:dentist_app/theme/app_theme.dart';

class _Reads extends Fake implements Database {
  _Reads(this.database);
  @override
  final Database database;
  int queries = 0;
  bool fail = false;
  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    queries++;
    if (fail) throw StateError('隔离读取失败');
    return database.rawQuery(sql, arguments);
  }

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) =>
      database.execute(sql, arguments);
  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) => database.query(
    table,
    distinct: distinct,
    columns: columns,
    where: where,
    whereArgs: whereArgs,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
  );
}

class _ListFinance extends FinancialProvider {
  final pending = Completer<Map<int, List<FinancialItem>>>();
  int batches = 0;
  int singles = 0;
  List<int> requested = [];
  @override
  bool get initialized => true;
  @override
  Future<int> getFinancialRecordCountWithDateFilter({
    DateTime? startDate,
    DateTime? endDate,
  }) async => 2;
  @override
  Future<List<FinancialRecord>> getPaginatedFinancialRecordsWithDateFilter(
    int page,
    int pageSize, {
    DateTime? startDate,
    DateTime? endDate,
  }) async =>
      page > 1
          ? []
          : [
            for (final id in [1, 2])
              FinancialRecord(
                id: id,
                patientId: id,
                totalQuantity: 1,
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
          ];
  @override
  Future<Map<int, List<FinancialItem>>> getFinancialItemsByRecordIds(
    List<int> ids,
  ) {
    batches++;
    requested = ids;
    return pending.future;
  }

  @override
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int id) async {
    singles++;
    return [];
  }
}

class _Database extends DatabaseProvider {
  _Database(this.cache);
  final Database cache;
  @override
  String get dbType => 'sqlite';
  @override
  Future<Database?> get sqliteDatabase async => cache;
}

void main() {
  late Database database;
  late _Reads reads;
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
  });
  setUp(() async {
    SyncRuntime.instance.configurationRequiresRestart = false;
    SyncRuntime.instance.requiresConfiguredSession = false;
    SyncRuntime.instance.session = null;
    database = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await database.execute(
      'CREATE TABLE financial_items (id INTEGER PRIMARY KEY, financial_record_id INTEGER, item_name TEXT, item_price REAL, processing_fee REAL, quantity INTEGER, total_price REAL, payment_method TEXT, charge_date TEXT, created_at TEXT, updated_at TEXT)',
    );
    for (var id = 1; id <= 31; id++) {
      await database.insert('financial_items', {
        'id': id,
        'financial_record_id': id <= 30 ? id : 1,
        'item_name': '项目$id',
        'item_price': 20,
        'processing_fee': 0,
        'quantity': 1,
        'total_price': 20,
        'payment_method': null,
        'charge_date': '2026-11-07',
        'created_at': '2026-11-07 10:00:00',
        'updated_at': '2026-11-07 10:00:00',
      });
    }
    reads = _Reads(database);
  });
  tearDown(() async {
    await database.close();
  });

  testWidgets('真实收费首屏等待一次批量明细，完成后展示列表', (tester) async {
    final finance = _ListFinance();
    final backing = _Database(reads);
    addTearDown(backing.dispose);
    await tester.binding.setSurfaceSize(const Size(400, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DatabaseProvider>.value(value: backing),
          ChangeNotifierProvider<FinancialProvider>.value(value: finance),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const FinancialManagementScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(finance.batches, 1);
    expect(finance.requested, [1, 2]);
    expect(finance.singles, 0);
    expect(
      tester
          .widget<FinancialManagementScreenBody>(
            find.byType(FinancialManagementScreenBody),
          )
          .isLoading,
      isTrue,
    );
    finance.pending.complete({1: [], 2: []});
    await tester.pumpAndSettle();
    final body = tester.widget<FinancialManagementScreenBody>(
      find.byType(FinancialManagementScreenBody),
    );
    expect(body.isLoading, isFalse);
    expect(body.financialRecords, hasLength(2));
    expect(body.recordItemsMap.keys, [1, 2]);
    expect(tester.takeException(), isNull);
  });

  test('首屏30条记录的明细一次读取，保留每组顺序、空明细和历史NULL', () async {
    final result = await SqliteFinancialDataSource(
      reads,
    ).getFinancialItemsByRecordIds([
      ...List.generate(30, (i) => i + 1),
      1,
      999,
    ]);
    expect(reads.queries, 1);
    expect(result, hasLength(31));
    expect(result[1]?.map((item) => item.id), [1, 31]);
    expect(result[1]?.first.paymentMethod, isNull);
    expect(result[999], isEmpty);
  });
  test('空列表不查询，超过绑定余量时分批且不扩大查询范围', () async {
    final source = SqliteFinancialDataSource(reads);
    expect(await source.getFinancialItemsByRecordIds([]), isEmpty);
    expect(reads.queries, 0);
    final result = await source.getFinancialItemsByRecordIds(
      List.generate(501, (i) => i + 1),
    );
    expect(reads.queries, 2);
    expect(result, hasLength(501));
    expect((await source.getFinancialItemsByRecordIds([2])).keys, [2]);
  });
  test('副本批量读取保留临时ID映射，结果仍按请求ID返回', () async {
    await database.execute(
      'CREATE TABLE app_local_id_map (table_name TEXT, temporary_id INTEGER, server_id INTEGER)',
    );
    await database.insert('app_local_id_map', {
      'table_name': 'financial_records',
      'temporary_id': -10,
      'server_id': 2,
    });
    final session = PatientSyncSession(
      store: MemoryPrimaryStore(
        databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      ),
      cache: reads,
      databaseUuid: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      registry: SyncTableRegistry.instance,
      reconnectSeconds: 30,
    );
    final result = await ReplicaFinancialDataSource(
      session,
    ).getFinancialItemsByRecordIds([-10, 2, 999]);
    expect(result[-10]?.single.financialRecordId, 2);
    expect(result[2]?.single.id, 2);
    expect(result[999], isEmpty);
    expect(reads.queries, 1);
  });
  test('批量结果复用明细缓存，空明细也缓存；清除后重新读取', () async {
    final provider = FinancialProvider();
    await provider.initializeFromDatabase(_Database(reads));
    final first = await provider.getFinancialItemsByRecordIds([1, 2, 999]);
    expect(reads.queries, 1);
    first[1]?.clear();
    final second = await provider.getFinancialItemsByRecordIds([1, 2, 999]);
    expect(second[1], hasLength(2));
    expect(reads.queries, 1);
    expect(await provider.getFinancialItemsByRecordId(999), isEmpty);
    expect(reads.queries, 1);
    provider.clearCache();
    await provider.getFinancialItemsByRecordIds([1, 2, 999]);
    expect(reads.queries, 2);
    provider.dispose();
  });
  test('查询失败继续报错且不缓存空数据，修复后可重试', () async {
    final provider = FinancialProvider();
    await provider.initializeFromDatabase(_Database(reads));
    reads.fail = true;
    await expectLater(
      provider.getFinancialItemsByRecordIds([1]),
      throwsStateError,
    );
    reads.fail = false;
    expect((await provider.getFinancialItemsByRecordIds([1]))[1], hasLength(2));
    expect(reads.queries, 2);
    provider.dispose();
  });
}
