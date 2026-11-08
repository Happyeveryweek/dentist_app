import 'dart:io';
import 'dart:async';

import 'package:dentist_app/data_sources/patient_data_source.dart';
import 'package:dentist_app/features/financial/services/financial_connection_service.dart';
import 'package:dentist_app/features/financial/services/financial_data_source_service.dart';
import 'package:dentist_app/features/financial/services/financial_permission_service.dart';
import 'package:dentist_app/features/financial/services/financial_query_service.dart';
import 'package:dentist_app/features/financial/widgets/patient_search_dialog.dart';
import 'package:dentist_app/features/patients/widgets/patient_selection_dialog.dart';
import 'package:dentist_app/features/financial/services/financial_calculator.dart';
import 'package:dentist_app/models/database_models.dart'
    show Patient, Appointment;
import 'package:dentist_app/providers/appointments_provider.dart';
import 'package:dentist_app/screens/appointments_screen.dart';
import 'package:dentist_app/features/appointments/widgets/appointments_screen_body.dart';
import 'package:dentist_app/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/models/financial_item.dart';
import 'package:dentist_app/models/financial_record.dart';
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/screens/patients_screen.dart';
import 'package:dentist_app/utils/patient_search.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app/utils/database_operation_wrapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _DatabaseProvider extends DatabaseProvider {
  @override
  String get dbType => 'sqlite';
}

class _Patients extends PatientProvider {
  _Patients(this.source) {
    initialized = true;
  }
  final SqlitePatientDataSource source;
  List<Patient>? loaded;
  final requests = <String, Completer<List<Patient>>>{};
  bool holdSearch = false;
  @override
  Future<Patient?> getPatientById(int id) async =>
      loaded?.where((p) => p.id == id).firstOrNull;
  @override
  void setUserProvider(UserProvider userProvider) {}
  @override
  Future<List<Patient>> getAllPatients() async =>
      loaded ?? await source.getAllPatients();
  @override
  Future<int> getPatientCount() async =>
      loaded?.length ?? await source.getPatientsCount();
  @override
  Future<List<Patient>> getPatientsPage(
    int page,
    int pageSize, {
    String? sortField,
    bool? ascending,
  }) async =>
      loaded ??
      await source.getPaginatedPatients(
        page,
        pageSize,
        sortField: sortField,
        ascending: ascending,
      );
  @override
  Future<List<Patient>> searchPatients(String query) {
    if (!holdSearch) return source.searchPatients(query);
    return (requests[query] = Completer<List<Patient>>()).future;
  }
}

class _Appointments extends AppointmentsProvider {
  _Appointments(this.items);
  final List<Appointment> items;
  @override
  bool get initialized => true;
  @override
  Future<List<Appointment>> getAllAppointments() async => items;
}

class _Permissions extends FinancialPermissionService {
  @override
  String? getDoctorFilter() => '甲医生';
  @override
  bool shouldFilterByDoctor() => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Database db;
  late SqlitePatientDataSource patients;
  late FinancialQueryService finance;
  late _DatabaseProvider provider;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('patient-search-');
    db = await ReplicaDatabaseFactory(
      SyncTableRegistry.instance,
    ).createEmpty('${root.path}/cache.sqlite');
    provider = _DatabaseProvider();
    patients = SqlitePatientDataSource(db);
    finance = FinancialQueryService(
      dataSourceService: FinancialDataSourceService(),
      permissionService: FinancialPermissionService(),
      connectionService: FinancialConnectionService(),
    )..setDatabaseConnection(
      dataSourceType: 'sqlite',
      database: db,
      dbWrapper: DatabaseOperationWrapper(provider),
    );
    for (final entry in [
      (1, '范明方', null, null),
      (2, '金平安', 'old spelling', 'OLD'),
      (3, '王小宁', 'wang xiao ning', 'WXN'),
    ]) {
      await db.insert('patients', {
        'id': entry.$1,
        'name': entry.$2,
        'name_pinyin': entry.$3,
        'name_initials': entry.$4,
        'age': 30,
        'gender': '男',
        'phone': '1380000000${entry.$1}',
        'medical_record_number': 2100 + entry.$1,
        'address': '测试路',
        'identification_number': 'ID${entry.$1}',
        'doctor': entry.$1 == 1 ? '甲医生' : '乙医生',
        'first_visit_date': '2025-11-01',
        'created_at': '2025-11-01 09:00:00',
        'updated_at': '2026-11-04 09:00:00',
      });
      await db.insert('financial_records', {
        'id': entry.$1,
        'patient_id': entry.$1,
        'total_quantity': 1,
        'created_at': '2026-11-04 09:00:00',
        'updated_at': '2026-11-04 09:00:00',
      });
    }
  });
  tearDown(() async {
    provider.dispose();
    await db.close();
    await root.delete(recursive: true);
  });

  test('患者管理及预约选择查询：空或旧拼音索引仍可按姓名首字母搜索', () async {
    final before = await db.query('patients');
    for (final entry in [('fmf', 1), (' JPA ', 2), ('WXN', 3)]) {
      expect((await patients.searchPatients(entry.$1)).map((p) => p.id), [
        entry.$2,
      ]);
    }
    expect(await db.query('patients'), before);
  });

  test('财务管理查询：空或旧拼音索引不漏搜，日期过滤保留', () async {
    expect((await finance.searchFinancialRecords('fmf')).map((r) => r.id), [1]);
    expect((await finance.searchFinancialRecords('JPA')).map((r) => r.id), [2]);
    expect(
      await finance.searchFinancialRecords(
        'fmf',
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 31),
      ),
      isEmpty,
    );
  });

  test('中文、电话、病历号、证件号和无结果查询保持正常', () async {
    for (final entry in [
      ('范明方', 1),
      ('13800000002', 2),
      ('2103', 3),
      ('ID2', 2),
    ]) {
      expect((await patients.searchPatients(entry.$1)).map((p) => p.id), [
        entry.$2,
      ]);
    }
    expect(await patients.searchPatients('zzzzzz'), isEmpty);
  });

  test('姓名匹配兼容全拼、分隔空格、首字母大小写及旧索引', () {
    for (final query in ['FMF', ' f m f ', 'fanmingfang', 'fan ming fang']) {
      expect(PatientSearch.matchesName('范明方', query), isTrue);
    }
    expect(PatientSearch.matchesName('金平安', 'JPA', initials: 'OLD'), isTrue);
    expect(PatientSearch.matchesName('王小宁', 'fmf'), isFalse);
    expect(PatientSearch.matchesName('范明方', ''), isTrue);
  });

  test('财务补算姓名时仍限制医生权限', () async {
    final restricted = FinancialQueryService(
      dataSourceService: FinancialDataSourceService(),
      permissionService: _Permissions(),
      connectionService: FinancialConnectionService(),
    )..setDatabaseConnection(
      dataSourceType: 'sqlite',
      database: db,
      dbWrapper: DatabaseOperationWrapper(provider),
    );
    expect((await restricted.searchFinancialRecords('fmf')).map((r) => r.id), [
      1,
    ]);
    expect(await restricted.searchFinancialRecords('jpa'), isEmpty);
  });

  test('财务明细筛选使用相同姓名规则', () {
    final now = DateTime(2026, 11, 4);
    final records = [
      FinancialRecord(
        id: 1,
        patientId: 1,
        totalQuantity: 1,
        createdAt: now,
        updatedAt: now,
        patientName: '范明方',
      ),
    ];
    final item = FinancialItem(
      id: 1,
      financialRecordId: 1,
      itemName: '补牙',
      itemPrice: 10,
      processingFee: 0,
      quantity: 1,
      totalPrice: 10,
      chargeDate: now,
      createdAt: now,
      updatedAt: now,
    );
    expect(
      FinancialCalculator.getFilteredItems(
        records,
        {
          1: [item],
        },
        null,
        null,
        'FMF',
      ),
      [item],
    );
  });

  test('同步会话的患者查找同样补算空拼音索引', () async {
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final session = PatientSyncSession(
      store: MemoryPrimaryStore(databaseUuid: uuid),
      cache: db,
      databaseUuid: uuid,
      deviceId: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      actorUserId: 1,
      reconnectSeconds: 30,
      registry: SyncTableRegistry.instance,
    )..snapshotComplete = true;
    expect((await session.searchPatients('FMF')).map((row) => row['id']), [1]);
  });

  testWidgets('预约管理全部及今日预约支持首字母，全拼和项目搜索', (tester) async {
    final list = await tester.runAsync(patients.getAllPatients) ?? [];
    final source = _Patients(patients)..loaded = list;
    final appointments = _Appointments([
      for (final patient in list)
        Appointment(
          id: patient.id,
          patientId: patient.id ?? 0,
          appointmentDate: DateTime.now(),
          treatmentType: patient.id == 1 ? '复诊' : '洁牙',
        ),
    ]);
    final users = UserProvider(
      currentUser: User(
        id: 1,
        username: 'test',
        password: 'test',
        role: 'admin',
      ),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PatientProvider>.value(value: source),
          ChangeNotifierProvider<AppointmentsProvider>.value(
            value: appointments,
          ),
          ChangeNotifierProvider<DatabaseProvider>.value(value: provider),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: const MaterialApp(home: AppointmentsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    for (final query in ['FMF', 'fan ming fang', '复诊']) {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      final body = tester.widget<AppointmentsScreenBody>(
        find.byType(AppointmentsScreenBody),
      );
      expect(body.filteredAppointments.map((a) => a.patientId), [1]);
      expect(body.todayAppointments.map((a) => a.patientId), [1]);
    }
    await tester.enterText(find.byType(TextField).first, 'jpa');
    await tester.pump(const Duration(milliseconds: 200));
    tester
        .widget<AppointmentsScreenBody>(find.byType(AppointmentsScreenBody))
        .onClearAllFilters();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    final cleared = tester.widget<AppointmentsScreenBody>(
      find.byType(AppointmentsScreenBody),
    );
    expect(cleared.searchQuery, isEmpty);
    expect(cleared.filteredAppointments, hasLength(3));
    await tester.pumpWidget(const SizedBox.shrink());
    source.dispose();
    appointments.dispose();
    users.dispose();
  });

  for (final remote in [false, true]) {
    testWidgets('预约患者选择 ${remote ? '数据源' : '本地列表'} 支持首字母及病历号', (tester) async {
      final list = await tester.runAsync(patients.getAllPatients) ?? [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PatientSelectionDialog(
              patients: list,
              onLoadPatients: remote ? () async => list : null,
              onSearchPatients:
                  remote
                      ? (query) async =>
                          list
                              .where(
                                (patient) => PatientSearch.matchesPatient(
                                  patient,
                                  query,
                                ),
                              )
                              .toList()
                      : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final query in ['fmf', '2101']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text('范明方'), findsOneWidget);
        expect(find.text('金平安'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('财务患者选择支持首字母、电话、病历号并可清空', (tester) async {
    final source = _Patients(patients)
      ..loaded = await tester.runAsync(patients.getAllPatients);
    await tester.pumpWidget(
      ChangeNotifierProvider<PatientProvider>.value(
        value: source,
        child: const MaterialApp(home: Scaffold(body: PatientSearchDialog())),
      ),
    );
    await tester.pumpAndSettle();
    for (final query in [' F M F ', '13800000001', '2101']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text('范明方'), findsOneWidget);
      expect(find.text('金平安'), findsNothing);
    }
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('金平安'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    source.dispose();
  });

  testWidgets('患者管理连续搜索：先发请求晚返回不能覆盖新结果', (tester) async {
    final list = await tester.runAsync(patients.getAllPatients) ?? [];
    final source =
        _Patients(patients)
          ..holdSearch = true
          ..loaded = list;
    final users = UserProvider(
      currentUser: User(
        id: 1,
        username: 'test',
        password: 'test',
        role: 'admin',
      ),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PatientProvider>.value(value: source),
          ChangeNotifierProvider<DatabaseProvider>.value(value: provider),
          ChangeNotifierProvider<UserProvider>.value(value: users),
        ],
        child: const MaterialApp(home: PatientsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'fmf');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.enterText(find.byType(TextField).first, 'jpa');
    await tester.pump(const Duration(milliseconds: 450));
    source.requests['jpa']?.complete(list.where((p) => p.id == 2).toList());
    await tester.pumpAndSettle();
    expect(find.text('金平安'), findsOneWidget);
    source.requests['fmf']?.complete(list.where((p) => p.id == 1).toList());
    await tester.pumpAndSettle();
    expect(find.text('金平安'), findsOneWidget);
    expect(find.text('范明方'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    source.dispose();
    users.dispose();
  });
}
