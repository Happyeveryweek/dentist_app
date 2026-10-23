import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:dentist_app/services/data_sync/replica_database_factory.dart';
import 'package:dentist_app/services/data_sync/sync_structure_inspector.dart';
import 'package:dentist_app/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app/services/data_sync/structure_report.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  final registry = SyncTableRegistry.instance;
  final inspector = SyncStructureInspector(registry);
  late Database db;
  setUp(() async {
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
  });
  tearDown(() async {
    if (db.isOpen) await db.close();
  });

  test('真实副本全部业务及十张协议表匹配且检测不写库', () async {
    await ReplicaDatabaseFactory(registry).createSchema(db);
    final before = await db.rawQuery(
      'SELECT sql FROM sqlite_master ORDER BY name',
    );
    final report = await inspector.diagnoseSqlite(db, replica: true);
    expect(report.completed, isTrue);
    expect(report.issues, isEmpty);
    expect(report.tables, hasLength(24));
    expect(report.matchingTables, 24);
    expect(
      await db.rawQuery('SELECT sql FROM sqlite_master ORDER BY name'),
      before,
    );
  });

  test('独立库文本亲和性和历史日期声明差异不算不可用', () async {
    for (final entry in inspector.standaloneDefinitions().entries) {
      var sql = entry.value;
      if (entry.key == 'patients') {
        sql = sql.replaceFirst('VARCHAR(100) NOT NULL', 'TEXT NOT NULL');
        sql = sql.replaceFirst(
          'first_visit_date TEXT',
          'first_visit_date DATETIME',
        );
      }
      await db.execute(sql);
    }
    final report = await inspector.diagnoseSqlite(db);
    final patient =
        report.issues.where((item) => item.table == 'patients').toList();
    expect(patient, isNotEmpty);
    expect(
      patient.every((item) => item.severity != StructureSeverity.unavailable),
      isTrue,
    );
    expect(report.target, StructureTarget.sqliteStandalone);
  });

  test('缺列与缺表明确区分，缺列不计入缺表数', () async {
    await db.execute(
      'CREATE TABLE patients (id INTEGER PRIMARY KEY, name TEXT NOT NULL)',
    );
    final report = await inspector.diagnoseSqlite(db);
    final missing = report.issues.firstWhere(
      (item) => item.table == 'patients' && item.field == 'phone',
    );
    expect(missing.kind, StructureIssueKind.missingColumn);
    expect(missing.actual, contains('表存在'));
    expect(missing.severity, StructureSeverity.unavailable);
    expect(report.missingTables, report.tables.length - 1);
    expect(
      StructureReport.fromMap(
        Map<String, dynamic>.from(report.toMap()),
      ).missingTables,
      report.missingTables,
    );
  });

  test('改名索引语义相同可用，局部唯一索引不冒充完整唯一索引', () async {
    await ReplicaDatabaseFactory(registry).createSchema(db);
    await db.execute('DROP INDEX idx_username');
    await db.execute('CREATE UNIQUE INDEX renamed_username ON users(username)');
    expect((await inspector.diagnoseSqlite(db, replica: true)).issues, isEmpty);
    await db.execute('DROP INDEX renamed_username');
    await db.execute(
      "CREATE UNIQUE INDEX partial_username ON users(username) WHERE username != ''",
    );
    final report = await inspector.diagnoseSqlite(db, replica: true);
    expect(
      report.issues.where(
        (item) =>
            item.table == 'users' &&
            item.kind == StructureIssueKind.indexDefinition,
      ),
      hasLength(1),
    );
  });

  test('本地 ID 分配协议表缺失和协议附加列都必须被发现', () async {
    await ReplicaDatabaseFactory(registry).createSchema(db);
    await db.execute('DROP TABLE app_local_id_allocators');
    await db.execute(
      'ALTER TABLE app_local_sync_state ADD COLUMN unknown_column TEXT',
    );
    final report = await inspector.diagnoseSqlite(db, replica: true);
    expect(
      report.issues.any(
        (item) =>
            item.table == 'app_local_id_allocators' &&
            item.kind == StructureIssueKind.missingTable,
      ),
      isTrue,
    );
    expect(
      report.issues.any(
        (item) =>
            item.field == 'unknown_column' &&
            item.severity == StructureSeverity.unavailable,
      ),
      isTrue,
    );
  });

  test('额外必填且无默认值的业务列不能当作一般附加列', () async {
    await db.execute(
      'CREATE TABLE patients (id INTEGER PRIMARY KEY, required_extra TEXT NOT NULL)',
    );
    final report = await inspector.diagnoseSqlite(db);
    final extra = report.issues.singleWhere(
      (item) => item.field == 'required_extra',
    );
    expect(extra.severity, StructureSeverity.unavailable);
    expect(extra.impact, contains('新增'));
  });

  test('历史默认值不泄露私人文本，字符串比较保留大小写', () async {
    await db.execute(
      "CREATE TABLE patients (id INTEGER PRIMARY KEY, doctor VARCHAR(100) DEFAULT 'private-doctor')",
    );
    final report = await inspector.diagnoseSqlite(db);
    expect(
      report.issues.map((item) => item.description).join(),
      isNot(contains('private-doctor')),
    );
    expect(
      normalizedStructureDefault("'Value'"),
      isNot(normalizedStructureDefault("'value'")),
    );
  });

  test('额外必填列有空字符串默认值时不误判为无默认值', () async {
    await db.execute(
      "CREATE TABLE patients (id INTEGER PRIMARY KEY, extra TEXT NOT NULL DEFAULT '')",
    );
    final report = await inspector.diagnoseSqlite(db);
    expect(
      report.issues.singleWhere((item) => item.field == 'extra').severity,
      StructureSeverity.difference,
    );
  });

  test('读取失败显示检查未完成而不是结构正常', () async {
    await db.close();
    final report = await inspector.diagnoseSqlite(db, replica: true);
    expect(report.completed, isFalse);
    expect(report.count(StructureSeverity.unknown), 1);
    expect(report.summary, contains('检查未完成'));
    expect(report.matchingTables, 0);
  });
}
