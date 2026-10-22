import 'package:dentist_app_windows/services/data_sync/replica_backup_service.dart';
import 'package:dentist_app_windows/services/data_sync/sync_configuration.dart';
import 'package:dentist_app_windows/services/data_sync/sync_structure_inspector.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dentist_app_windows/data_sources/patient_data_source.dart';
import 'package:dentist_app_windows/features/patients/services/patient_core_service.dart';
import 'package:dentist_app_windows/models/material_image.dart';
import 'package:dentist_app_windows/models/patient.dart';
import 'package:dentist_app_windows/models/patient_material.dart';
import 'package:dentist_app_windows/providers/patient_provider.dart';
import 'package:dentist_app_windows/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app_windows/services/data_sync/sqlite_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/sync_protocol.dart';
import 'package:dentist_app_windows/services/data_sync/sync_runtime.dart';
import 'package:dentist_app_windows/services/data_sync/snapshot_budget_settings.dart';
import 'package:dentist_app_windows/services/data_sync/replica_nullable_migration.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:dentist_app_windows/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app_windows/providers/financial_provider.dart';
import 'package:dentist_app_windows/providers/purchase_provider.dart';
import 'package:dentist_app_windows/providers/material_provider.dart';
import 'package:dentist_app_windows/providers/medical_record_provider.dart';
import 'package:dentist_app_windows/providers/user_provider.dart';
import 'package:dentist_app_windows/models/financial_record.dart';
import 'package:dentist_app_windows/models/financial_item.dart';
import 'package:dentist_app_windows/models/purchase_record.dart';
import 'package:dentist_app_windows/models/purchase_item.dart';
import 'package:dentist_app_windows/models/material.dart';
import 'package:dentist_app_windows/models/patient_medical_record.dart';
import 'package:dentist_app_windows/models/medical_record_template.dart';
import 'package:dentist_app_windows/models/user.dart';
import 'package:dentist_app_windows/services/medical_template_service.dart';
import 'package:dentist_app_windows/models/medical_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SQLite 替身主库上的启动会话和患者闭环。
/// 它证明调用链和队列语义，不能代替隔离 MySQL 的行锁、快照隔离和 BLOB 验收。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const databaseUuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const deviceA = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  const deviceB = 'cccccccccccccccccccccccccccccccc';
  const stamp = '2026-10-18 09:00:00';

  late Directory root;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    root = await Directory.systemTemp.createTemp('patient-sync-session-');
    await SyncRuntime.instance.releaseSession();
    SyncRuntime.instance.configurationRequiresRestart = false;
  });

  tearDown(() async {
    await SyncRuntime.instance.releaseSession();
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  test('离线患者加两预约、独立预约增改删，重启回传后 ID 和外键一致', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    Map<String, Object?> appointment(String notes) => {
          'appointment_date': '2026-10-25 09:00:00',
          'appointment_time': '09:00:00',
          'status': 'scheduled',
          'notes': notes,
          'cost': '12.50',
          'created_at': stamp,
          'updated_at': stamp,
        };
    session.markOffline('test');
    final patient = await session.createPatientWithAppointments(
        _patientFields(name: '离线聚合'), [appointment('一'), appointment('二')]);
    final initial = await session.listAppointments();
    expect(initial, hasLength(2));
    expect(initial.map((a) => a['id']).toSet(), hasLength(2));
    expect(initial.every((a) => a['patient_id'] == patient), isTrue);
    final first = initial.first['id'] as int;
    await session.updateAppointment(first, {'notes': '改过'});
    final extra = await session
        .createAppointment({...appointment('三'), 'patient_id': patient});
    expect(extra, isNot(isIn(initial.map((a) => a['id']))));
    await session.deleteAppointmentRecord(extra);
    await session.updatePatientWithAppointments(
        patient, {'name': '离线聚合编辑'}, [appointment('四')]);
    final ids =
        (await session.pendingTasks()).map((r) => r['operation_id']).toList();
    await SyncRuntime.instance.releaseSession();
    final restored = await SyncSessionFactory.attachFromConfigDirectory(
        '${root.path}/config');
    expect(
        (await restored!.pendingTasks()).map((r) => r['operation_id']).toList(),
        ids);
    final result = await restored.recoverAfterAuthentication(1);
    expect(result.ok, isTrue, reason: result.message);
    final formal = await restored.resolvePatientId(patient);
    expect(formal, greaterThan(0));
    final rows = await restored.listAppointments();
    expect(rows, hasLength(3));
    expect(rows.every((r) => (r['id'] as int) > 0 && r['patient_id'] == formal),
        isTrue);
    expect(rows.where((r) => r['notes'] == '改过'), hasLength(1));
    final formalFirst = await restored.resolveAppointmentId(first);
    expect(rows.any((r) => r['id'] == formalFirst), isTrue);
    expect((await restored.readPatient(formal))!['name'], '离线聚合编辑');
    expect((await restored.synchronize()).ok, isTrue);
    expect(await restored.listAppointments(), rows);
  });

  test('离线删除含临时预约的患者，恢复后不留子行', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    session.markOffline('test');
    final id = await session
        .createPatientWithAppointments(_patientFields(name: '离线删除聚合'), [
      {
        'appointment_date': stamp,
        'appointment_time': '09:00:00',
        'status': 'scheduled',
        'created_at': stamp,
        'updated_at': stamp,
      }
    ]);
    await session.deletePatient(id);
    expect(await session.listPatients(), isEmpty);
    expect(await session.listAppointments(), isEmpty);
    final result = await session.recoverAfterAuthentication(1);
    expect(result.ok, isTrue, reason: result.message);
    expect(await session.listPatients(), isEmpty);
    expect(await session.listAppointments(), isEmpty);
  });

  test('独立患者表单基准不会被后续刷新替换', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    final id = await session.createPatient(_patientFields(name: '旧表单'));
    final revision = (await session.readPatient(id))!['_sync_revision'] as int;
    await session.updatePatient(id, {'name': '新表单已保存'},
        expectedRevision: revision);
    await session.captureEditBaseline(id);
    await expectLater(
        session.updatePatient(id, {'name': '旧表单覆盖'},
            expectedRevision: revision),
        throwsA(isA<SyncProtocolException>()
            .having((e) => e.code, 'code', 'version_conflict')));
    expect((await session.readPatient(id))!['name'], '新表单已保存');
  });

  test('离线业务行、预约、编辑上下文和回传任务在同一本地事务中提交', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    session.markOffline('test');
    await session.cache.execute(
        "CREATE TRIGGER codex_abort_local BEFORE INSERT ON appointments BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END");
    await expectLater(
        session.createPatientWithAppointments(_patientFields(name: '应回滚'), [
          {
            'appointment_date': stamp,
            'appointment_time': '09:00:00',
            'status': 'scheduled',
            'created_at': stamp,
            'updated_at': stamp,
          }
        ]),
        throwsA(anything));
    expect(await session.listPatients(), isEmpty);
    expect(await session.listAppointments(), isEmpty);
    expect(await session.pendingTasks(), isEmpty);
    expect(await session.cache.query('app_local_edit_contexts'), isEmpty);
    expect(await session.cache.query('app_local_id_allocators'), isEmpty);
  });

  test('共用聚合保存财务、采购、材料图片并在重启后回传', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    session.markOffline('test');
    final patient = await session.createPatient(_patientFields(name: '多模块患者'));
    final financial =
        await session.saveAggregate(type: CommandType.financialSave, fields: {
      'patient_id': patient,
      'notes': '收费',
      'created_at': stamp,
      'updated_at': stamp,
    }, children: [
      const AggregateChildInput(table: 'financial_items', fields: {
        'item_name': '检查',
        'item_price': 10.0,
        'processing_fee': 0.0,
        'quantity': 2,
        'total_price': 20.0,
        'charge_date': '2026-10-18',
        'created_at': stamp,
        'updated_at': stamp,
      })
    ]);
    expect(
        (await session.readRows('financial_records')).single['total_quantity'],
        2);
    final purchase =
        await session.saveAggregate(type: CommandType.purchaseSave, fields: {
      'purchase_date': '2026-10-18',
      'doctor': '会话医生',
      'created_at': stamp,
      'updated_at': stamp,
    }, children: [
      const AggregateChildInput(table: 'purchase_items', fields: {
        'material_name': '材料',
        'unit_price': 3.3,
        'quantity': 3,
        'total_price': 9.9,
        'created_at': stamp,
        'updated_at': stamp,
      })
    ]);
    expect((await session.readRows('purchase_records')).single['total_amount'],
        9.9);
    final group = await session
        .saveAggregate(type: CommandType.patientMaterialSave, fields: {
      'patient_id': patient,
      'description': '图片组',
      'created_at': stamp,
      'updated_at': stamp,
    }, children: [
      AggregateChildInput(table: 'material_images', fields: {
        'image_data': Uint8List.fromList([1, 2, 3, 0, 255]),
        'image_type': 'jpg',
        'created_at': stamp,
      })
    ]);
    expect((await session.readRows('material_images')).single['image_data'],
        [1, 2, 3, 0, 255]);
    await SyncRuntime.instance.releaseSession();
    final restored = await SyncSessionFactory.attachFromConfigDirectory(
        '${root.path}/config');
    final result = await restored!.recoverAfterAuthentication(1);
    expect(result.ok, isTrue, reason: result.message);
    expect(await restored.resolveRowId('financial_records', financial),
        greaterThan(0));
    expect(await restored.resolveRowId('purchase_records', purchase),
        greaterThan(0));
    expect(await restored.resolveRowId('patient_materials', group),
        greaterThan(0));
    expect((await restored.readRows('material_images')).single['image_data'],
        [1, 2, 3, 0, 255]);
    expect((await restored.readRows('financial_records')).single['patient_id'],
        await restored.resolvePatientId(patient));
    expect(await restored.pendingTasks(), isEmpty);
  });

  test('完整快照超出预算只下缩略图，原图按需取回写回同一列；预算内分批写入原图', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
    final patient = await session.createPatient(_patientFields(name: '原图'));
    final original = Uint8List.fromList(List.generate(4096, (i) => i % 251));
    final thumb = Uint8List.fromList([9, 8, 7]);
    for (var i = 0; i < 3; i++) {
      await session
          .saveAggregate(type: CommandType.patientMaterialSave, fields: {
        'patient_id': patient,
        'description': '组$i',
        'created_at': stamp,
        'updated_at': stamp,
      }, children: [
        AggregateChildInput(table: 'material_images', fields: {
          'image_data': original,
          'thumbnail_data': thumb,
          'image_type': 'jpg',
          'created_at': stamp,
        })
      ]);
    }
    addTearDown(() => SnapshotBudgetSettings.debugBytesOverride = null);
    // 预算只够业务数据和缩略图：原图留空。
    SnapshotBudgetSettings.debugBytesOverride = 6000;
    await session.downloadPrimarySnapshot();
    expect(session.lastSnapshotIncludedOriginals, isFalse);
    var images = await session.readRows('material_images');
    expect(images, hasLength(3));
    expect(images.every((r) => r['image_data'] == null), isTrue);
    expect(
        images.every((r) => (r['thumbnail_data'] as List).length == 3), isTrue);
    final id = images.first['id'] as int;
    // 离线：取不到原图，界面显示缩略图 + 提示。
    session.markOffline('test');
    expect(await session.fetchOriginalImage(id), isNull);
    session.offline = false;
    expect(await session.fetchOriginalImage(id), original);
    images = await session.readRows('material_images');
    expect(images.firstWhere((r) => r['id'] == id)['image_data'], original);
    // 预算足够：分批写入全部原图。
    SnapshotBudgetSettings.debugBytesOverride = 10 * 1024 * 1024;
    await session.downloadPrimarySnapshot();
    expect(session.lastSnapshotIncludedOriginals, isTrue);
    images = await session.readRows('material_images');
    expect(
        images.every((r) => (r['image_data'] as List).length == 4096), isTrue);
  });

  test('旧缓存 material_images.image_data NOT NULL 自动迁移为可空，数据与索引保留', () async {
    final registry = SyncTableRegistry.instance;
    final table = registry.require('material_images');
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(registry.createTableSql(table, replica: false));
    await db.execute(
        'CREATE INDEX idx_test_material ON material_images (material_id)');
    await db.insert('material_images', {
      'id': 7,
      'material_id': 1,
      'image_data': Uint8List.fromList([1, 2]),
      'image_type': 'jpg',
      'created_at': stamp,
    });
    expect(
        await migrateReplicaNullableColumns(db, registry), ['material_images']);
    final info = await db.rawQuery('PRAGMA table_info(material_images)');
    expect(info.firstWhere((r) => r['name'] == 'image_data')['notnull'], 0);
    expect((await db.query('material_images')).single['image_data'], [1, 2]);
    final indexes = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND tbl_name='material_images'");
    expect(indexes.map((r) => r['name']), contains('idx_test_material'));
    expect(await migrateReplicaNullableColumns(db, registry), isEmpty);
    await db.close();
  });

  Future<(PatientSyncSession, int, int)> conflictSetup(Directory root) async {
    final a = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    expect((await a.recoverAfterAuthentication(1)).ok, isTrue);
    final p = await a.createPatient(_patientFields(name: '原名'));
    final q = await a.createPatient(
        _patientFields(name: '另一位')..['medical_record_number'] = 4402);
    // 模拟其他设备：直接在主库改同一行并推进版本。
    final primary =
        await databaseFactoryFfi.openDatabase('${root.path}/primary.sqlite');
    await primary.transaction((txn) async {
      await txn.update('patients', {'name': '主库改'},
          where: 'id = ?', whereArgs: [p]);
      await txn.rawUpdate(
          'UPDATE app_sync_meta SET current_revision = current_revision + 1');
      await txn.rawUpdate(
          'UPDATE app_sync_row_state SET revision = '
          '(SELECT current_revision FROM app_sync_meta) '
          "WHERE table_name = 'patients' AND record_id = ?",
          [p]);
    });
    await primary.close();
    a.markOffline('test');
    await a.updatePatient(p, {'name': '本机改'});
    await a.updatePatient(p, {'phone': '13900000000'});
    await a.updatePatient(q, {'name': '另一位改'});
    a.offline = false;
    final result = await a.synchronize();
    expect(result.ok, isTrue, reason: result.message);
    expect(a.openConflicts, 1);
    return (a, p, q);
  }

  Future<Map<String, Object?>> masterPatient(Directory root, int id) async {
    final db =
        await databaseFactoryFfi.openDatabase('${root.path}/primary.sqlite');
    try {
      return (await db.query('patients', where: 'id = ?', whereArgs: [id]))
          .single;
    } finally {
      await db.close();
    }
  }

  test('冲突任务搁置：同一行后续等待，其他行照常提交；本机内容保留并给出中文对比', () async {
    final (a, p, q) = await conflictSetup(root);
    expect((await masterPatient(root, q))['name'], '另一位改');
    expect((await masterPatient(root, p))['name'], '主库改');
    expect(
        (await a.readRows('patients')).firstWhere((r) => r['id'] == p)['name'],
        '本机改');
    final conflicts = await a.listOpenConflicts();
    expect(conflicts, hasLength(1));
    final item = conflicts.single;
    expect(item.tableLabel, '患者');
    expect(item.reason, contains('本机待上传修改的编辑基准'));
    expect(item.reason, contains('MySQL 主库当前的记录版本或关联明细不一致'));
    expect(item.reason, contains('本次修改的主记录：患者（patients），ID $p'));
    expect(item.reason, contains('MySQL 业务行存在'));
    expect(item.waiting, 1);
    final name = item.differences.firstWhere((d) => d.column == 'name');
    expect(name.label, '姓名');
    expect(name.master, '主库改');
    expect(name.local, '本机改');
    expect((await a.pendingTasks()), hasLength(1));
  });

  test('用主库的：放弃该任务及同一行后续任务，本机改用主库数据', () async {
    final (a, p, _) = await conflictSetup(root);
    final op = (await a.listOpenConflicts()).single.operationId;
    final result = await a.resolveUseMaster(op);
    expect(result.ok, isTrue, reason: result.message);
    expect(a.openConflicts, 0);
    expect(await a.pendingTasks(), isEmpty);
    final local =
        (await a.readRows('patients')).firstWhere((r) => r['id'] == p);
    expect(local['name'], '主库改');
    expect(local['phone'], '13800001111');
    expect((await masterPatient(root, p))['phone'], '13800001111');
  });

  test('用本机的：以主库当前版本为基准覆盖主库，并放行同一行后续任务', () async {
    final (a, p, _) = await conflictSetup(root);
    final op = (await a.listOpenConflicts()).single.operationId;
    final result = await a.resolveUseLocal(op);
    expect(result.ok, isTrue, reason: result.message);
    expect(a.openConflicts, 0);
    expect(await a.pendingTasks(), isEmpty);
    final master = await masterPatient(root, p);
    expect(master['name'], '本机改');
    expect(master['phone'], '13900000000');
    final local =
        (await a.readRows('patients')).firstWhere((r) => r['id'] == p);
    expect(local['name'], '本机改');
  });

  test('真实 Provider 无旧数据库时离线写全部模块，重启自动回传并刷新缓存', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    final users = UserProvider();
    final patients = PatientProvider()..setUserProvider(users);
    final financial = FinancialProvider()
      ..setPatientProvider(patients)
      ..setUserProvider(users);
    final purchases = PurchaseProvider()..setUserProvider(users);
    final materials = MaterialProvider();
    final medical = MedicalRecordProvider(userProvider: users);
    addTearDown(() {
      medical.dispose();
      materials.dispose();
      purchases.dispose();
      financial.dispose();
      patients.dispose();
      users.dispose();
    });
    final admin = User.fromMap((await session.cache.query('users')).single);
    users.setCurrentUser(admin);
    patients.setCurrentUser(admin);
    final now = DateTime(2026, 10, 18, 9);
    final user = await users.createUser(User(
        username: 'online-user',
        email: 'online@example.test',
        password: 'fixture-hash',
        role: 'doctor'));
    expect(user, greaterThan(0), reason: users.lastError);
    final template = await medical.createTemplate(
        MedicalRecordTemplate(category: 'dental_disease', name: '测试分类'));
    expect(template, greaterThan(0));
    session.markOffline('test');
    await expectLater(
        session.saveAggregate(type: CommandType.userSave, fields: const {}),
        throwsA(isA<SyncProtocolException>()
            .having((e) => e.code, 'code', 'online_required')));
    final patient =
        await session.createPatient(_patientFields(name: 'Provider 患者'));
    final record = await financial.saveFinancialAggregate(
        FinancialRecord(
            patientId: patient,
            totalQuantity: 0,
            createdAt: now,
            updatedAt: now),
        [
          FinancialItem(
              financialRecordId: 0,
              itemName: '检查',
              itemPrice: 10,
              processingFee: 0,
              quantity: 2,
              totalPrice: 20,
              chargeDate: now,
              createdAt: now,
              updatedAt: now)
        ]);
    expect(
        (await financial.getFinancialItemsByRecordId(record)).single.quantity,
        2);
    final purchase = await purchases.savePurchaseAggregate(
        PurchaseRecord(
            purchaseDate: now,
            totalQuantity: 0,
            totalAmount: 0,
            doctor: admin.doctor),
        [
          PurchaseItem(
              purchaseRecordId: 0,
              materialName: '手套',
              quantity: 3,
              unitPrice: 3.3,
              totalPrice: 9.9)
        ]);
    expect(
        (await purchases.getPurchaseItemsByRecordId(purchase))
            .single
            .totalPrice,
        9.9);
    final material = await materials
        .addMaterial(MaterialInfo(materialName: '手套', materialType: '耗材'));
    expect(material, lessThan(0));
    final recordId = await medical.createMedicalRecord(PatientMedicalRecord(
        patientId: patient,
        recordNumber: 'PROVIDER-1',
        recordDate: now,
        chiefComplaint: '检查',
        doctorName: admin.doctor ?? ''));
    expect(recordId, lessThan(0));
    final group = await patients.savePatientMaterialAggregate(
        PatientMaterial(patientId: patient, description: 'Provider 图片'), [
      MaterialImage(
          materialId: 0,
          imageData: Uint8List.fromList([1, 2, 0, 255]),
          imageType: 'jpg',
          fileSize: 4)
    ], {});
    expect((await patients.getMaterialImages(group.id as int)).single.imageData,
        [1, 2, 0, 255]);
    await MedicalTemplateService.addTemplate(MedicalTemplate(
        id: 'new-ui-id',
        title: '离线医嘱',
        content: '  原文\n保留  ',
        type: MedicalTemplateType.notes));
    final textTemplate =
        (await MedicalTemplateService.getNotesTemplates()).single;
    expect(int.parse(textTemplate.id), lessThan(0));
    await MedicalTemplateService.updateTemplate(
        textTemplate.copyWith(title: '离线编辑医嘱'));
    final operations =
        (await session.pendingTasks()).map((r) => r['operation_id']).toList();
    await SyncRuntime.instance.releaseSession();
    final restored = await SyncSessionFactory.attachFromConfigDirectory(
        '${root.path}/config');
    final result = await restored!.recoverAfterAuthentication(1);
    expect(result.ok, isTrue, reason: result.message);
    expect(await restored.pendingTasks(), isEmpty);
    expect(
        (await financial.getFinancialItemsByRecordId(record))
            .single
            .financialRecordId,
        await restored.resolveRowId('financial_records', record));
    expect(
        (await purchases.getPurchaseItemsByRecordId(purchase))
            .single
            .purchaseRecordId,
        await restored.resolveRowId('purchase_records', purchase));
    expect((await patients.getMaterialImages(group.id as int)).single.imageData,
        [1, 2, 0, 255]);
    for (final table in [
      'materials',
      'patient_medical_records',
      'medical_record_templates',
      'material_images'
    ]) {
      expect(
          (await restored.readRows(table)).every((r) => (r['id'] as int) > 0),
          isTrue,
          reason: table);
    }
    final savedMaterial = await materials.getMaterialById(material);
    expect(savedMaterial, isNotNull);
    expect(
        await materials.updateMaterial(
            (savedMaterial as MaterialInfo).copyWith(materialName: '手套已编辑')),
        isTrue);
    final savedRecord = await medical.getMedicalRecordById(recordId);
    expect(savedRecord, isNotNull);
    expect(
        await medical.updateMedicalRecord(
            (savedRecord as PatientMedicalRecord).copyWith(notes: '病历编辑')),
        isTrue);
    expect(
        (await medical.getPatientMedicalRecords(patient, forceRefresh: true))
            .single
            .notes,
        '病历编辑');
    final savedItems = await financial.getFinancialItemsByRecordId(record);
    expect(
        await financial
            .updateFinancialItem(savedItems.single.copyWith(totalPrice: 25)),
        isTrue);
    expect(
        (await financial.getFinancialItemsByRecordId(record)).single.totalPrice,
        25);
    expect(await financial.deleteFinancialItem(savedItems.single.id as int),
        isTrue);
    expect(await financial.getFinancialItemsByRecordId(record), isEmpty);
    expect(await patients.deletePatientMaterial(group.id as int), isTrue);
    expect(await restored.readRows('material_images'), isEmpty);
    expect(await medical.deleteMedicalRecord(recordId), isTrue);
    expect(await materials.deleteMaterial(material), isTrue);
    expect(await users.updateUserPassword(user, 'new-test-password'), 1);
    expect(operations, hasLength(8));
    expect((await restored.synchronize()).ok, isTrue);
    expect(
        (await restored.readRows('users'))
            .where((r) => r['username'] == 'online-user'),
        hasLength(1));
  });

  test('聚合表单保留独立基准与历史 NULL，刷新后旧表单保存必须冲突', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    final id =
        await session.saveAggregate(type: CommandType.materialSave, fields: {
      'material_name': '原材料',
      'material_type': '耗材',
      'unit': '个',
      'default_price': 0.0,
      'stock_quantity': 0,
      'min_stock': 0,
      'description': null,
      'created_at': stamp,
      'updated_at': stamp,
    });
    final row = (await session.readRows('materials')).single;
    final display = {...row, 'description': ''};
    final first = await AggregateEditSnapshot.capture(session,
        displayedRows: {'materials:$id': display});
    await first.run(() => session.saveAggregate(
        type: CommandType.materialSave,
        id: id,
        fields: {'material_name': '新材料', 'description': ''}));
    expect((await session.readRows('materials')).single['description'], isNull);
    await expectLater(
        first.run(() => session.saveAggregate(
            type: CommandType.materialSave,
            id: id,
            fields: {'material_name': '旧表单覆盖'})),
        throwsA(isA<SyncProtocolException>()
            .having((e) => e.code, 'code', 'version_conflict')));
    expect(
        (await session.readRows('materials')).single['material_name'], '新材料');
  });

  test('材料图片事务中途失败时，组、图片、BLOB 与回传任务一并回滚', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    final patient = await session.createPatient(_patientFields(name: '图片事务患者'));
    session.markOffline('test');
    await session.cache.execute(
        "CREATE TRIGGER fail_image BEFORE INSERT ON material_images BEGIN SELECT RAISE(ABORT, 'synthetic image failure'); END");
    await expectLater(
        session.saveAggregate(type: CommandType.patientMaterialSave, fields: {
          'patient_id': patient,
          'description': '原子提交',
          'created_at': stamp,
          'updated_at': stamp
        }, children: [
          AggregateChildInput(table: 'material_images', fields: {
            'image_data': Uint8List.fromList([1, 2, 255]),
            'image_type': 'jpg',
            'created_at': stamp
          })
        ]),
        throwsA(anything));
    expect(await session.readRows('patient_materials'), isEmpty);
    expect(await session.readRows('material_images'), isEmpty);
    expect(await session.pendingTasks(), isEmpty);
    expect(await session.cache.query('app_local_blobs'), isEmpty);
  });

  test('聚合更新缺 ID 和离线权限不足均拒绝，不产生业务行或回传任务', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    await expectLater(
        session.saveAggregate(
            type: CommandType.materialSave,
            mutation: MutationKind.update,
            fields: const {}),
        throwsA(isA<SyncProtocolException>()));
    final provider = MaterialProvider();
    expect(
        await provider.updateMaterial(
            MaterialInfo(materialName: '缺 ID', materialType: '耗材')),
        isFalse);
    provider.dispose();
    session.markOffline('test');
    await session.cache.update('users',
        {'role': 'assistant', 'module_permissions': '{"patients":true}'},
        where: 'id = ?', whereArgs: [1]);
    await expectLater(
        session.saveAggregate(type: CommandType.materialSave, fields: {
          'material_name': '无权限',
          'material_type': '耗材',
          'unit': '个',
          'default_price': 0.0,
          'stock_quantity': 0,
          'min_stock': 0,
          'created_at': stamp,
          'updated_at': stamp,
        }),
        throwsA(isA<SyncProtocolException>()
            .having((e) => e.code, 'code', 'permission_denied')));
    expect(await session.readRows('materials'), isEmpty);
    expect(await session.pendingTasks(), isEmpty);
    expect(await session.cache.query('app_local_id_allocators'), isEmpty);
  });

  test('离线旧表单不能借新任务绕过基准，已回传的原任务仍可作为编辑基准', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    session.markOffline('test');
    final id =
        await session.saveAggregate(type: CommandType.materialSave, fields: {
      'material_name': '离线原材料',
      'material_type': '耗材',
      'unit': '个',
      'default_price': 0.0,
      'stock_quantity': 0,
      'min_stock': 0,
      'created_at': stamp,
      'updated_at': stamp,
    });
    final stale = await AggregateEditSnapshot.capture(session);
    await session.saveAggregate(
        type: CommandType.materialSave,
        id: id,
        fields: {'material_name': '另一表单修改'});
    final count = (await session.pendingTasks()).length;
    await expectLater(
        stale.run(() => session.saveAggregate(
            type: CommandType.materialSave,
            id: id,
            fields: {'material_name': '旧表单覆盖'})),
        throwsA(isA<SyncProtocolException>()
            .having((e) => e.code, 'code', 'version_conflict')));
    expect((await session.pendingTasks()).length, count);
    expect((await session.readRows('materials')).single['material_name'],
        '另一表单修改');
    final current = await AggregateEditSnapshot.capture(session);
    final result = await session.recoverAfterAuthentication(1);
    expect(result.ok, isTrue, reason: result.message);
    await current.run(() => session.saveAggregate(
        type: CommandType.materialSave,
        id: id,
        fields: {'material_name': '恢复后继续编辑'}));
    expect((await session.readRows('materials')).single['material_name'],
        '恢复后继续编辑');
  });

  test('整批放弃先保留草稿并取消独立任务，再完整恢复旧版本行', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    final patient = await session.createPatient(_patientFields(name: '服务器旧行'));
    await session.recoverAfterAuthentication(1);
    session.markOffline('test');
    await session.updatePatient(patient, {'name': '待放弃修改'});
    await session.createPatient(_patientFields(name: '独立待上传记录'));
    final tasks = await session.repairScope();
    final id = await session.beginRepair(
        'discard', tasks.map((t) => t['operation_id'] as String).toList());
    expect(
        (await session.cache.query('app_local_repairs')).single['drafts_json'],
        contains('独立待上传记录'));
    await session.resumeRepair(id);
    expect((await session.readPatient(patient))!['name'], '服务器旧行');
    expect(await session.listPatients(), hasLength(1));
    expect(await session.pendingTasks(), isEmpty);
    expect(session.repairPending, isFalse);
    await session.resumeRepair(id);
    expect(await session.listPatients(), hasLength(1));
  });

  test('整批重新编辑重建新的操作编号，保留父子引用和图片，重启仍能回传', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    await session.recoverAfterAuthentication(1);
    session.markOffline('test');
    final patient = await session.createPatient(_patientFields(name: '重新编辑患者'));
    await session.saveAggregate(type: CommandType.patientMaterialSave, fields: {
      'patient_id': patient,
      'description': '组',
      'created_at': stamp,
      'updated_at': stamp
    }, children: [
      AggregateChildInput(table: 'material_images', fields: {
        'image_data': Uint8List.fromList([1, 2, 255]),
        'image_type': 'jpg',
        'created_at': stamp
      })
    ]);
    final tasks = await session.repairScope();
    final id = await session.beginRepair(
        'reedit', tasks.map((t) => t['operation_id'] as String).toList());
    await session.resumeRepair(id);
    expect(session.repairPending, isTrue);
    final decisions = {
      for (final task in tasks)
        task['operation_id'] as String: Map<String, Object?>.from(
            (jsonDecode(task['payload_json'] as String) as Map)['payload']
                as Map)
    };
    await session.rebuildRepair(id, decisions);
    expect(
        (await session.pendingTasks())
            .map((t) => t['operation_id'])
            .toSet()
            .intersection(tasks.map((t) => t['operation_id']).toSet()),
        isEmpty);
    await SyncRuntime.instance.releaseSession();
    final reopened = await SyncSessionFactory.attachFromConfigDirectory(
        '${root.path}/config');
    expect(reopened, isNotNull);
    await reopened!.recoverAfterAuthentication(1);
    expect((await reopened.synchronize()).ok, isTrue);
    expect((await reopened.readRows('material_images')).single['image_data'],
        [1, 2, 255]);
  });

  test('重新下载取得主库完整数据，未登录或有待回传任务时保留原副本', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    await session.recoverAfterAuthentication(1);
    final peer = await SyncSessionFactory.openProfile(SyncProfileV2(
      databaseUuid: databaseUuid,
      deviceId: deviceB,
      actorUserId: 1,
      reconnectSeconds: defaultReconnectIntervalSeconds,
      primaryKind: 'sqlite_surrogate',
      primarySqlitePath: '${root.path}/primary.sqlite',
      dataDirectory: '${root.path}/peer',
    ));
    addTearDown(peer.close);
    await expectLater(
        peer.downloadPrimarySnapshot(), throwsA(isA<SyncProtocolException>()));
    final remoteId = await peer.createPatient(_patientFields(name: '主库新增患者'));
    expect(await session.listPatients(), isEmpty);
    await session.downloadPrimarySnapshot();
    expect((await session.listPatients()).single['id'], remoteId);
    expect((await session.listPatients()).single['name'], '主库新增患者');
    session.markOffline('test');
    await session.createPatient(_patientFields(name: '本机待回传患者'));
    session.offline = false;
    final before = await session.cache.query('patients');
    await expectLater(session.downloadPrimarySnapshot(),
        throwsA(isA<SyncProtocolException>()));
    expect(await session.cache.query('patients'), before);
    expect(await session.pendingTasks(), hasLength(1));
  });

  test('完整副本备份保留离线任务、拒绝错身份与活动任务覆盖，恢复沿用原编号', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    session.markOffline('test');
    await session.createPatient(_patientFields(name: '备份待回传'));
    final operations =
        (await session.pendingTasks()).map((r) => r['operation_id']).toList();
    final service = ReplicaBackupService();
    final backup = await service.backup(session, '${root.path}/backups');
    expect((await service.inspect(session, backup))['database_uuid'],
        databaseUuid);
    await expectLater(service.restore(session, backup, confirmed: true),
        throwsA(isA<SyncProtocolException>()));
    await session.recoverAfterAuthentication(1);
    expect((await session.synchronize()).ok, isTrue);
    final previous = await service.restore(session, backup, confirmed: true);
    expect(await File(previous).exists(), isTrue);
    SyncRuntime.instance.configurationRequiresRestart = false;
    final restored = await SyncSessionFactory.attachFromConfigDirectory(
        '${root.path}/config');
    expect(
        (await restored!.pendingTasks()).map((r) => r['operation_id']).toList(),
        operations);
    await restored.recoverAfterAuthentication(1);
    expect((await restored.synchronize()).ok, isTrue);
    expect(await restored.listPatients(), hasLength(1));
    final manifestFile = File('$backup.manifest.json');
    final original = await manifestFile.readAsString();
    final wrong = jsonDecode(original) as Map<String, dynamic>;
    wrong['device_id'] = deviceB;
    await manifestFile.writeAsString(jsonEncode(wrong));
    await expectLater(service.inspect(restored, backup),
        throwsA(isA<SyncProtocolException>()));
  });

  test('全局三档重连持久保存，非法周期不改文件，只读检测不改业务行', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    final store = SyncConfigurationStore('${root.path}/config');
    final service = SyncConfigurationService(
        store: store,
        readCredential: (_) async => '',
        writeCredential: (reference, password) async {});
    for (final seconds in [15, 30, 60]) {
      await service.setReconnectInterval(seconds);
      expect(session.reconnectSeconds, seconds);
      expect(
          (await store.read())!['mysql_reconnect_interval_seconds'], seconds);
    }
    final bytes = await store.file.readAsBytes();
    await expectLater(service.setReconnectInterval(300),
        throwsA(isA<SyncProtocolException>()));
    expect(await store.file.readAsBytes(), bytes);
    final before = await session.cache
        .rawQuery('SELECT sql FROM sqlite_master ORDER BY name');
    final issues = await SyncStructureInspector(session.registry)
        .inspectSqlite(session.cache, replica: true);
    expect(issues, isEmpty);
    expect(
        await session.cache
            .rawQuery('SELECT sql FROM sqlite_master ORDER BY name'),
        before);
  });

  test('配置账号不能覆盖任务的真实归属，原账号重新登录后仍可续传', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    session.markOffline('test');
    await session.createPatient(_patientFields(name: '原账号离线患者'));
    final operations =
        (await session.pendingTasks()).map((t) => t['operation_id']).toList();
    session.actorUserId = 2;
    expect((await session.recoverAfterAuthentication(2)).ok, isFalse);
    await expectLater(session.createPatient(_patientFields(name: '禁止错误账号写入')),
        throwsA(isA<SyncProtocolException>()));
    await expectLater(session.beginRepair('discard', operations.cast<String>()),
        throwsA(isA<SyncProtocolException>()));
    expect(
        (await session.pendingTasks()).map((t) => t['operation_id']).toList(),
        operations);
    expect((await session.recoverAfterAuthentication(1)).ok, isTrue);
    expect((await session.synchronize()).ok, isTrue);
    expect(await session.listPatients(), hasLength(1));
  });

  test('普通失败可显式选入整批恢复，已应用本地的 rejected 必须阻断并恢复', () async {
    final session = await _attach(
        root: root, databaseUuid: databaseUuid, deviceId: deviceA);
    await session.recoverAfterAuthentication(1);
    final invalid = _patientFields(name: '失败草稿')..['name'] = null;
    await expectLater(
        session.createPatient(invalid), throwsA(isA<SyncProtocolException>()));
    final failed = (await session.cache
            .query('app_local_outbox', where: "status='rejected'"))
        .single;
    final operation = failed['operation_id'] as String;
    expect(failed['local_applied'], 0);
    expect(await session.repairScope(), isEmpty);
    final selected = await session.repairScope(selectedRejected: [operation]);
    expect(selected, hasLength(1));
    final firstRepair = await session
        .beginRepair('discard', [operation], selectedRejected: [operation]);
    await session.resumeRepair(firstRepair);
    session.markOffline('test');
    await session.createPatient(_patientFields(name: '本地已应用失败'));
    final local = (await session.pendingTasks()).single;
    await session.cache.update('app_local_outbox', {'status': 'rejected'},
        where: 'operation_id = ?', whereArgs: [local['operation_id']]);
    // 冲突任务搁置，不再阻断整轮同步；仍可选入整批恢复。
    final parked = await session.synchronize();
    expect(parked.ok, isTrue);
    expect(parked.message, contains('冲突待处理'));
    expect(session.openConflicts, 1);
    expect(await session.repairScope(), hasLength(1));
    final secondRepair =
        await session.beginRepair('discard', [local['operation_id'] as String]);
    await session.resumeRepair(secondRepair);
    expect(await session.listPatients(), isEmpty);
    expect(await session.repairScope(), isEmpty);
  });

  test('没有 v2 配置时不绑定会话，也不改现有配置', () async {
    final config = Directory('${root.path}/config')..createSync();
    final existing = File('${config.path}/app_config.json');
    await existing.writeAsString('{"source":"sqlite","keep":true}');
    final before = await existing.readAsBytes();
    final session = await SyncSessionFactory.attachFromConfigDirectory(
      config.path,
    );
    expect(session, isNull);
    expect(SyncRuntime.instance.session, isNull);
    expect(SyncRuntime.instance.coordinator.protocolActivated, isFalse);
    expect(await existing.readAsBytes(), before);
    expect(File('${config.path}/sync_profile_v2.json').existsSync(), isFalse);
  });

  test('正式工厂创建、绑定并释放会话，未完成快照不能发布', () async {
    final session = await _attach(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
    );
    expect(SyncRuntime.instance.session, same(session));
    expect(session.readyForRead, isTrue);
    expect(SyncRuntime.instance.coordinator.protocolActivated, isFalse);
    expect(
      SyncRuntime.instance.coordinator.state,
      SyncRuntimeState.needsConfiguration,
    );
    final cachePath = _cachePath(root, databaseUuid);
    expect(File(cachePath).existsSync(), isTrue);
    await SyncRuntime.instance.releaseSession();
    expect(SyncRuntime.instance.session, isNull);
    expect(
        File('${root.path}/config/sync_profile_v2.json').existsSync(), isTrue);
    expect(File(cachePath).existsSync(), isTrue);

    final again = await SyncSessionFactory.attachFromConfigDirectory(
      '${root.path}/config',
    );
    expect(again, isNotNull);
    expect(again!.readyForRead, isTrue);
  });

  test('主库协议不符时不发布可用缓存', () async {
    final primaryPath = '${root.path}/primary.sqlite';
    final store = await SqlitePrimaryStore.open(
      path: primaryPath,
      databaseUuid: databaseUuid,
    );
    await store.database.update('app_sync_meta', {'protocol_version': 9});
    await store.database.close();
    _writeProfile(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
      primaryPath: primaryPath,
    );
    await expectLater(
      SyncSessionFactory.attachFromConfigDirectory('${root.path}/config'),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'schema_mismatch',
        ),
      ),
    );
    expect(SyncRuntime.instance.session, isNull);
    final cache = File(_cachePath(root, databaseUuid));
    if (cache.existsSync()) {
      final database = await openDatabase(cache.path, readOnly: true);
      final rows = await database.query('app_local_sync_state');
      expect(
        rows.where((row) => row['snapshot_complete'] == 1),
        isEmpty,
      );
      await database.close();
    }
  });

  test('在线新增后缓存取得同一正式 ID 和完整字段，回执不推进游标', () async {
    final session = await _attach(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
    );
    final before = await session.cursor();
    final id = await session.commitOnlineCreateWithoutPull(_patientFields(
      name: '在线患者',
    ));
    expect(await session.cursor(), before);
    final head = await session.converge();
    expect(head, greaterThan(before));
    expect(await session.cursor(), head);
    final row = await session.readPatient(id);
    expect(row, isNotNull);
    expect(row!['id'], id);
    expect(row['name'], '在线患者');
    expect(row['gender'], '男');
    expect(row['age'], 31);
    expect(row['phone'], '13800001111');
    expect(row['doctor'], '会话医生');
    expect(row['address'], '  原样  ');
    expect(row['medical_record_number'], 4401);
    expect(row['first_visit_date'], '2026-10-01 09:00:00');
  });

  test('离线新增、连续编辑、删除后重启仍保留任务和输入，恢复后按原编号回传', () async {
    final session = await _attach(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
    );
    session.markOffline('与主库的连接已断开，患者操作已改为离线队列');
    final created = await session.createPatient(_patientFields(name: '离线甲'));
    expect(created, lessThan(0));
    await session.updatePatient(created, _patientFields(name: '离线乙'));
    await session.deletePatient(created);
    final tasks = await session.pendingTasks();
    expect(tasks, hasLength(3));
    final operationIds = [
      for (final task in tasks) task['operation_id'] as String,
    ];
    expect(tasks[0]['payload_json'], contains('离线甲'));
    expect(tasks[1]['payload_json'], contains('离线乙'));
    expect(tasks[2]['command_type'], 'patient.delete');
    await SyncRuntime.instance.releaseSession();

    final restored = await SyncSessionFactory.attachFromConfigDirectory(
      '${root.path}/config',
    );
    expect(restored, isNotNull);
    final pending = await restored!.pendingTasks();
    expect(pending, hasLength(3));
    expect(pending[0]['payload_json'], contains('离线甲'));
    expect(pending[1]['payload_json'], contains('离线乙'));
    final result = await restored.synchronize();
    expect(result.ok, isTrue);
    final primary = await openDatabase('${root.path}/primary.sqlite');
    final receipts = await primary.query(
      'app_sync_receipts',
      where: 'operation_id IN (?, ?, ?)',
      whereArgs: operationIds,
    );
    expect(receipts, hasLength(3));
    final patients = await primary.query(
      'patients',
      where: 'name = ? OR name = ?',
      whereArgs: ['离线甲', '离线乙'],
    );
    expect(patients, isEmpty);
    final again = await restored.synchronize();
    expect(again.ok, isTrue);
    final after = await primary.query('app_sync_receipts');
    expect(after, hasLength(receipts.length));
    await primary.close();
  });

  test('提交成功但响应丢失时按原回执恢复，不重复创建', () async {
    final session = await _attach(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
    );
    final before = await session.cursor();
    final id = await session.commitOnlineCreateWithoutPull(_patientFields(
      name: '回执患者',
    ));
    final tasks = await session.cache.query('app_local_outbox');
    expect(tasks, hasLength(1));
    final operationId = tasks.single['operation_id'];
    await session.cache.update(
      'app_local_outbox',
      {'status': 'sending', 'receipt_json': null},
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    expect(await session.cursor(), before);
    await SyncRuntime.instance.releaseSession();
    final restored = await SyncSessionFactory.attachFromConfigDirectory(
      '${root.path}/config',
    );
    final result = await restored!.synchronize();
    expect(result.ok, isTrue);
    final row = await restored.readPatient(id);
    expect(row?['name'], '回执患者');
    final primary = await openDatabase('${root.path}/primary.sqlite');
    final patients = await primary.query(
      'patients',
      where: 'name = ?',
      whereArgs: ['回执患者'],
    );
    expect(patients, hasLength(1));
    expect(patients.single['id'], id);
    final receipts = await primary.query(
      'app_sync_receipts',
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    expect(receipts, hasLength(1));
    await primary.close();
  });

  test('另一设备修改同一行时保留双方内容，增量同步推进游标但不覆盖冲突行', () async {
    final primaryPath = '${root.path}/primary.sqlite';
    await _seedPatient(primaryPath, databaseUuid);
    _writeProfile(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
      primaryPath: primaryPath,
      dataDirectory: Directory('${root.path}/data-a')..createSync(),
    );
    final local = await SyncSessionFactory.attachFromConfigDirectory(
      '${root.path}/config',
    );
    final remoteRoot = await Directory.systemTemp.createTemp(
      'patient-sync-remote-',
    );
    addTearDown(() async {
      if (await remoteRoot.exists()) {
        await remoteRoot.delete(recursive: true);
      }
    });
    final remoteProfile = SyncProfileV2.parse(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': databaseUuid,
        'device_id': deviceB,
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': defaultReconnectIntervalSeconds,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': primaryPath,
        'data_directory': remoteRoot.path,
      }),
    );
    final remote = await SyncSessionFactory.openProfile(remoteProfile);
    addTearDown(remote.close);
    await remote.updatePatient(7, _patientFields(name: '远端名'));
    final cursor = await local!.cursor();
    await local.captureEditBaseline(7);
    await expectLater(
      local.updatePatient(7, _patientFields(name: '本地名')),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(await local.cursor(), cursor);
    final cached = await local.readPatient(7);
    expect(cached?['name'], '原名');
    final conflicts = await local.cache.query('app_local_conflicts');
    expect(conflicts, hasLength(1));
    expect(conflicts.single['local_json'], contains('本地名'));
    expect(conflicts.single['remote_json'], contains('远端名'));
    final result = await local.synchronize();
    expect(result.ok, isTrue);
    expect(result.message, contains('冲突待处理'));
    expect(local.openConflicts, 1);
    expect(await local.cursor(), greaterThan(cursor));
    expect(await local.cursor(), result.pulled);
    expect((await local.readPatient(7))?['name'], '原名');
    expect(await local.cache.query('app_local_conflicts'), conflicts);
    expect((await remote.readPatient(7))?['name'], '远端名');
  });

  test('关联删除检查权限、成员和墓碑', () async {
    final primaryPath = '${root.path}/primary.sqlite';
    await _seedAggregate(primaryPath, databaseUuid);
    _writeProfile(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
      actorUserId: 2,
      primaryPath: primaryPath,
    );
    final doctor = await SyncSessionFactory.attachFromConfigDirectory(
      '${root.path}/config',
    );
    await expectLater(
      doctor!.deletePatient(7),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'permission_denied',
        ),
      ),
    );
    var primary = await openDatabase(primaryPath);
    expect(await primary.query('patients', where: 'id = 7'), hasLength(1));
    await primary.close();
    await SyncRuntime.instance.releaseSession();

    final adminRoot = await Directory.systemTemp.createTemp('patient-admin-');
    _writeProfile(
      root: adminRoot,
      databaseUuid: databaseUuid,
      deviceId: deviceB,
      primaryPath: primaryPath,
    );
    final admin = await SyncSessionFactory.attachFromConfigDirectory(
      '${adminRoot.path}/config',
    );
    try {
      await admin!.deletePatient(7);
      expect(await admin.readPatient(7), isNull);
      primary = await openDatabase(primaryPath);
      expect(await primary.query('patients', where: 'id = 7'), isEmpty);
      expect(await primary.query('patient_materials'), isEmpty);
      expect(await primary.query('material_images'), isEmpty);
      expect(await primary.query('financial_records'), isEmpty);
      expect(await primary.query('financial_items'), isEmpty);
      expect(await primary.query('appointments'), isEmpty);
      expect(await primary.query('patient_medical_records'), isEmpty);
      final tombstones = await primary.query(
        'app_sync_row_state',
        where: 'is_deleted = 1 AND record_id = 7',
      );
      expect(tombstones, isNotEmpty);
      await primary.close();
    } finally {
      await SyncRuntime.instance.releaseSession();
      if (await adminRoot.exists()) {
        await adminRoot.delete(recursive: true);
      }
    }
  });

  test('离线新增同步后，打开中的详情和表单改用正式 ID', () async {
    final session = await _attach(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
    );
    session.markOffline('与主库的连接已断开，患者操作已改为离线队列');
    final provider = PatientProvider();
    final localId = await provider.addPatient(_patient(name: '临时患者'));
    expect(localId, lessThan(0));
    provider.noteOpenDetail(localId);
    provider.noteOpenForm(localId);
    final result = await session.synchronize();
    expect(result.ok, isTrue);
    expect(provider.openDetailPatientId, greaterThan(0));
    expect(provider.openFormPatientId, provider.openDetailPatientId);
    final loaded = await provider.getPatient(localId);
    expect(loaded?.id, provider.openDetailPatientId);
    expect(loaded?.name, '临时患者');
    expect(loaded?.address, '  原样  ');
  });

  test('未完成恢复会暂停发送，绑定后的患者入口不调用旧写入', () async {
    final session = await _attach(
      root: root,
      databaseUuid: databaseUuid,
      deviceId: deviceA,
    );
    await session.cache.insert('app_local_repairs', {
      'repair_id': 'dddddddddddddddddddddddddddddddd',
      'database_uuid': databaseUuid,
      'actor_user_id': 1,
      'phase': 'fencing',
      'action': 'discard',
      'frozen_operations_json': '[]',
      'drafts_json': '{}',
      'replacement_map_json': '{}',
      'snapshot_revision': null,
      'created_at': stamp,
      'updated_at': stamp,
    });
    await session.restoreLocalState();
    await expectLater(
      session.createPatient(_patientFields(name: '不能写')),
      throwsA(isA<SyncProtocolException>()),
    );
    final paused = await session.synchronize();
    expect(paused.ok, isFalse);
    expect(paused.message, contains('整批恢复'));

    final spy = _SpyPatientDataSource();
    final core = PatientCoreService(
      getCurrentDataSource: () => spy,
    );
    session.repairPending = false;
    session.blockedMessage = null;
    final id = await core.addPatient(_patient(name: '界面患者'));
    expect(id, greaterThan(0));
    expect(spy.writes, 0);
    final provider = PatientProvider();
    final loaded = await provider.getPatient(id);
    expect(loaded?.name, '界面患者');
    expect(loaded?.address, '  原样  ');
    final page = await provider.getPatientsPage(page: 1, pageSize: 20);
    expect(page['totalCount'], 1);
    final found = await provider.searchPatients('界面');
    expect(found, hasLength(1));
    final summary = await provider.patientGenderSummary();
    expect(summary['total'], 1);
    expect(summary['male'], 1);
    provider.noteOpenDetail(id);
    provider.noteOpenForm(id);
    await provider.updatePatient(_patient(name: '界面已改', id: id));
    expect((await provider.getPatient(id))?.name, '界面已改');
    await provider.deletePatient(id);
    expect(await provider.getPatient(id), isNull);
    expect(spy.writes, 0);
    session.snapshotComplete = false;
    await expectLater(
      core.addPatient(_patient(name: '未就绪')),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'not_ready',
        ),
      ),
    );
    expect(spy.writes, 0);
  });
}

Future<PatientSyncSession> _attach({
  required Directory root,
  required String databaseUuid,
  required String deviceId,
  int actorUserId = 1,
}) async {
  final primaryPath = '${root.path}/primary.sqlite';
  if (!File(primaryPath).existsSync()) {
    final store = await SqlitePrimaryStore.open(
      path: primaryPath,
      databaseUuid: databaseUuid,
    );
    await store.database.close();
  }
  _writeProfile(
    root: root,
    databaseUuid: databaseUuid,
    deviceId: deviceId,
    actorUserId: actorUserId,
    primaryPath: primaryPath,
  );
  final session = await SyncSessionFactory.attachFromConfigDirectory(
    '${root.path}/config',
  );
  if (session is! PatientSyncSession) {
    throw StateError('正式工厂没有绑定患者会话');
  }
  return session;
}

void _writeProfile({
  required Directory root,
  required String databaseUuid,
  required String deviceId,
  required String primaryPath,
  int actorUserId = 1,
  Directory? dataDirectory,
}) {
  final config = Directory('${root.path}/config')..createSync(recursive: true);
  final data = dataDirectory ?? (Directory('${root.path}/data')..createSync());
  File('${config.path}/sync_profile_v2.json').writeAsStringSync(
    jsonEncode({
      'profile_version': 2,
      'selected_source': 'mysql_primary',
      'mysql_database_uuid': databaseUuid,
      'device_id': deviceId,
      'actor_user_id': actorUserId,
      'mysql_reconnect_interval_seconds': defaultReconnectIntervalSeconds,
      'primary_kind': 'sqlite_surrogate',
      'primary_sqlite_path': primaryPath,
      'data_directory': data.path,
    }),
  );
}

String _cachePath(Directory root, String databaseUuid) {
  return '${root.path}/data/mysql_cache/$databaseUuid/cache_v1.sqlite';
}

Map<String, Object?> _patientFields({required String name}) {
  return {
    'name': name,
    'gender': '男',
    'age': 31,
    'phone': '13800001111',
    'doctor': '会话医生',
    'address': '  原样  ',
    'medical_record_number': 4401,
    'first_visit_date': '2026-10-01 09:00:00',
    'created_at': '2026-10-01 09:00:00',
    'updated_at': '2026-10-18 09:00:00',
    'total_cost': '12.5',
    'name_pinyin': 'zaixian',
    'name_initials': 'zx',
  };
}

Patient _patient({required String name, int? id}) {
  return Patient(
    id: id,
    name: name,
    age: 31,
    gender: '男',
    phone: '13800001111',
    doctor: '会话医生',
    address: '  原样  ',
    medicalRecordNumber: 4401,
    firstVisitDate: DateTime(2026, 10, 1, 9),
    totalCost: 12.5,
    createdAt: DateTime(2026, 10, 1, 9),
    updatedAt: DateTime(2026, 10, 18, 9),
  );
}

Future<void> _seedPatient(String path, String databaseUuid) async {
  final store = await SqlitePrimaryStore.open(
    path: path,
    databaseUuid: databaseUuid,
  );
  await store.ensureActor(1);
  await store.database.insert('patients', {
    'id': 7,
    ..._patientFields(name: '原名'),
  });
  await _state(store.database, 'patients', 7);
  await store.database.close();
}

Future<void> _seedAggregate(String path, String databaseUuid) async {
  final store = await SqlitePrimaryStore.open(
    path: path,
    databaseUuid: databaseUuid,
  );
  final db = store.database;
  await store.ensureActor(1);
  await db.insert('users', {
    'id': 2,
    'username': 'doctor2',
    'email': 'doctor2@example.com',
    'doctor': '其他医生',
    'password': 'pbkdf2_sha256\$1\$aa\$bb',
    'role': 'doctor',
    'created_at': '2026-10-18 09:00:00',
    'updated_at': '2026-10-18 09:00:00',
  });
  await _state(db, 'users', 2);
  await db.insert('patients', {'id': 7, ..._patientFields(name: '关联患者')});
  await _state(db, 'patients', 7);
  await db.insert('patient_materials', {
    'id': 8,
    'patient_id': 7,
    'description': '说明',
    'created_at': '2026-10-18 09:00:00',
    'updated_at': '2026-10-18 09:00:00',
  });
  await _state(db, 'patient_materials', 8);
  await db.insert('material_images', {
    'id': 9,
    'material_id': 8,
    'image_data': Uint8List.fromList([9, 8, 7, 6]),
    'image_type': 'jpg',
    'created_at': '2026-10-18 09:00:00',
  });
  await _state(db, 'material_images', 9);
  await db.insert('financial_records', {
    'id': 10,
    'patient_id': 7,
    'total_quantity': 1,
    'created_at': '2026-10-18 09:00:00',
    'updated_at': '2026-10-18 09:00:00',
  });
  await _state(db, 'financial_records', 10);
  await db.insert('appointments', {
    'id': 12,
    'patient_id': 7,
    'appointment_date': '2026-10-20 09:00:00',
    'appointment_time': '09:00:00',
    'status': 'scheduled',
    'created_at': '2026-10-18 09:00:00',
    'updated_at': '2026-10-18 09:00:00',
  });
  await _state(db, 'appointments', 12);
  await db.insert('patient_medical_records', {
    'id': 13,
    'patient_id': 7,
    'record_number': 'R13',
    'record_date': '2026-10-18 09:00:00',
    'created_at': '2026-10-18 09:00:00',
    'updated_at': '2026-10-18 09:00:00',
  });
  await _state(db, 'patient_medical_records', 13);
  await db.close();
}

Future<void> _state(Database database, String table, int id) {
  return database.insert('app_sync_row_state', {
    'table_name': table,
    'record_id': id,
    'revision': 1,
    'is_deleted': 0,
  });
}

class _SpyPatientDataSource implements PatientDataSource {
  int writes = 0;

  Never _write() {
    writes += 1;
    throw StateError('old_patient_write');
  }

  @override
  Future<int> createPatient(Patient patient) async => _write();

  @override
  Future<bool> updatePatient(Patient patient) async => _write();

  @override
  Future<bool> deletePatient(int id) async => _write();

  @override
  Future<PatientMaterial> addPatientMaterial(PatientMaterial material) async =>
      _write();

  @override
  Future<bool> updatePatientMaterial(PatientMaterial material) async =>
      _write();

  @override
  Future<bool> deletePatientMaterial(int id) async => _write();

  @override
  Future<MaterialImage> addMaterialImage(MaterialImage image) async => _write();

  @override
  Future<bool> updateMaterialImage(MaterialImage image) async => _write();

  @override
  Future<bool> deleteMaterialImage(int imageId) async => _write();

  @override
  Future<void> updateAllPatientsPinyin() async {}

  @override
  Future<List<Patient>> getAllPatients() async => [];

  @override
  Future<Patient?> getPatientById(int id) async => null;

  @override
  Future<List<Patient>> searchPatients(String query) async => [];

  @override
  Future<int> getPatientsCount({String? searchQuery}) async => 0;

  @override
  Future<Map<String, dynamic>> getPatientsPage({
    required int page,
    required int pageSize,
    String? searchQuery,
    String? sortField,
    bool sortAscending = false,
    DateTime? startDate,
    DateTime? endDate,
    String dateFilterType = 'first_visit_date',
  }) async =>
      {'patients': <Patient>[], 'totalCount': 0};

  @override
  Future<List<Patient>> getPatientsByDoctor(String doctorName) async => [];

  @override
  Future<List<int>> searchPatientIds(String query) async => [];

  @override
  Future<List<Patient>> getPatientsByIds(List<int> ids) async => [];

  @override
  Future<bool> checkMedicalRecordExists(
    int medicalRecordNumber, [
    int? excludePatientId,
  ]) async =>
      false;

  @override
  Future<bool> checkPatientNameExists(
    String name, [
    int? excludePatientId,
  ]) async =>
      false;

  @override
  Future<List<PatientMaterial>> getPatientMaterials(int patientId) async => [];

  @override
  Future<List<MaterialImage>> getMaterialImages(int materialId) async => [];

  @override
  Future<List<MaterialImage>> getMaterialImageMetadata(int materialId) async =>
      [];

  @override
  Future<MaterialImage?> getMaterialImage(int imageId) async => null;
}
