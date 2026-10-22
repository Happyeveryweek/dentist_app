import 'package:dentist_app/features/users/services/password_service.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:image/image.dart' as image;
import 'package:dentist_app/models/database_models.dart'
    show Patient, Appointment;
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/models/material.dart';
import 'package:dentist_app/models/financial_record.dart';
import 'package:dentist_app/models/financial_item.dart';
import 'package:dentist_app/models/purchase_record.dart';
import 'package:dentist_app/models/purchase_item.dart';
import 'package:dentist_app/models/patient_medical_record.dart';
import 'package:dentist_app/providers/database_provider.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/providers/patient_provider.dart';
import 'package:dentist_app/providers/appointments_provider.dart';
import 'package:dentist_app/providers/financial_provider.dart';
import 'package:dentist_app/providers/purchase_provider.dart';
import 'package:dentist_app/providers/material_provider.dart';
import 'package:dentist_app/providers/medical_record_provider.dart';
import 'package:dentist_app/providers/patient_image_provider.dart';
import 'package:dentist_app/features/patients/services/patient_image_import_service.dart';
import 'package:dentist_app/services/data_sync/patient_sync_session.dart';
import 'package:dentist_app/services/data_sync/sync_runtime.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:dentist_app/services/data_sync/sqlite_primary_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('Android 真实 Provider 离线聚合及图片，关闭重开按原操作号回传且 ID 一致', () async {
    final root = await Directory.systemTemp.createTemp('android-replica-test-');
    const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const device = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final now = DateTime(2026, 10, 19, 9);
    SyncRuntime.instance.configurationRequiresRestart = false;
    final primary = await SqlitePrimaryStore.open(
      path: '${root.path}/primary.sqlite',
      databaseUuid: uuid,
    );
    await primary.ensureActor(1);
    await primary.database.update(
      'users',
      {'password': PasswordService().hashPassword('replica-test-password')},
      where: 'id = ?',
      whereArgs: [1],
    );
    await primary.database.close();
    final config = Directory('${root.path}/config');
    await config.create();
    await File('${config.path}/sync_profile_v2.json').writeAsString(
      jsonEncode({
        'profile_version': 2,
        'selected_source': 'mysql_primary',
        'mysql_database_uuid': uuid,
        'device_id': device,
        'actor_user_id': 1,
        'mysql_reconnect_interval_seconds': 300,
        'primary_kind': 'sqlite_surrogate',
        'primary_sqlite_path': '${root.path}/primary.sqlite',
        'data_directory': '${root.path}/data',
      }),
    );
    final session = await SyncSessionFactory.attachFromConfigDirectory(
      config.path,
    );
    expect(session, isNotNull);
    final replica = session as PatientSyncSession;
    await replica.recoverAfterAuthentication(1);
    final db = DatabaseProvider();
    await db.initDatabase();
    final users = UserProvider(
      currentUser: User.fromMap((await replica.readRows('users')).single),
    );
    await users.initializeFromDatabase(db);
    final patients = PatientProvider();
    await patients.initializeFromDatabase(db, userProvider: users);
    final appointments = AppointmentsProvider();
    appointments.setUserProvider(users);
    await appointments.initializeFromDatabase(db);
    final financial = FinancialProvider();
    financial.setUserProvider(users);
    await financial.initializeFromDatabase(db);
    final purchases = PurchaseProvider();
    purchases.setUserProvider(users);
    await purchases.initializeFromDatabase(db);
    final materials = MaterialProvider();
    await materials.initializeFromDatabase(db);
    final records = MedicalRecordProvider();
    await records.initializeFromDatabase(db);
    final images = PatientImageProvider(db);
    await images.initializeFromDatabase(db);
    try {
      replica.markOffline('test');
      final patient = await patients.addPatient(
        Patient(
          name: '手机离线患者',
          age: 30,
          gender: '男',
          phone: '',
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(patient, lessThan(0));
      expect(
        await appointments.addAppointment(
          Appointment(
            patientId: patient,
            appointmentDate: now,
            createdAt: now,
            updatedAt: now,
          ),
        ),
        lessThan(0),
      );
      expect(
        await financial.saveFinancialAggregate(
          FinancialRecord(
            patientId: patient,
            totalQuantity: 1,
            createdAt: now,
            updatedAt: now,
          ),
          [
            FinancialItem(
              financialRecordId: 0,
              itemName: '手机收费',
              itemPrice: 12.5,
              processingFee: 0,
              quantity: 1,
              totalPrice: 12.5,
              chargeDate: now,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        ),
        lessThan(0),
      );
      expect(
        await purchases.savePurchaseAggregate(
          PurchaseRecord(
            purchaseDate: now,
            totalQuantity: 2,
            totalAmount: 10,
            doctor: '',
            createdAt: now,
            updatedAt: now,
          ),
          [
            PurchaseItem(
              purchaseRecordId: 0,
              materialName: '树脂',
              quantity: 2,
              unitPrice: 5,
              totalPrice: 10,
            ),
          ],
        ),
        lessThan(0),
      );
      expect(
        await materials.addMaterial(
          DentalMaterial(materialName: '手机材料', createdAt: now, updatedAt: now),
        ),
        lessThan(0),
      );
      expect(
        await records.saveMedicalRecord(
          PatientMedicalRecord(
            patientId: patient,
            recordNumber: 'android-test',
            recordDate: now,
            treatmentPlan: '保留文本',
            notes: '注意事项',
            createdAt: now,
            updatedAt: now,
          ),
        ),
        lessThan(0),
      );
      await PatientImageImportService(replica).importImage(
        patientId: patient,
        name: '实际图片.png',
        bytes: image.encodePng(image.Image(width: 20, height: 10)),
        description: '手机图片',
      );
      expect(await images.getPatientImages(patient), hasLength(1));
      final tasks =
          (await replica.pendingTasks()).map((t) => t['operation_id']).toList();
      expect(tasks, hasLength(7));
      // Keep Providers alive across remapping to verify cache invalidation too.
      expect((await materials.getAllMaterials()).single.materialName, '手机材料');
      await SyncRuntime.instance.releaseSession();
      final reopened = await SyncSessionFactory.attachFromConfigDirectory(
        config.path,
      );
      expect(
        (await reopened!.pendingTasks()).map((t) => t['operation_id']).toList(),
        tasks,
      );
      await reopened.recoverAfterAuthentication(1);
      expect(await reopened.pendingTasks(), isEmpty);
      await db.initDatabase();
      await users.initializeFromDatabase(db);
      final loginName =
          (await reopened.readRows('users')).single['username'] as String;
      expect(
        await users.authenticateUser(loginName, 'replica-test-password'),
        isNotNull,
      );
      await patients.initializeFromDatabase(db, userProvider: users);
      await appointments.initializeFromDatabase(db, userProvider: users);
      await financial.initializeFromDatabase(db);
      await purchases.initializeFromDatabase(db);
      await materials.initializeFromDatabase(db);
      await records.initializeFromDatabase(db);
      await images.initializeFromDatabase(db);
      for (final table in [
        'patients',
        'appointments',
        'financial_records',
        'financial_items',
        'purchase_records',
        'purchase_items',
        'materials',
        'patient_medical_records',
        'patient_materials',
        'material_images',
      ]) {
        final local = await reopened.readRows(table);
        final remote = await reopened.store.repeatableRead(
          (tx) => tx.listRows(table),
        );
        expect(
          local.map((r) => r['id']).toList(),
          remote.map((r) => r['id']).toList(),
          reason: table,
        );
        expect(local.every((r) => (r['id'] as int) > 0), isTrue, reason: table);
      }
      expect((await images.getPatientImages(patient)).single.imageType, 'jpg');
      expect(
        (await records.getPatientMedicalRecordsSimple(
          patient,
        )).single.treatmentPlan,
        '保留文本',
      );
      final standalone = await databaseFactoryFfi.openDatabase(
        '${root.path}/standalone.sqlite',
      );
      try {
        for (final table in reopened.registry.replicationOrder) {
          await standalone.execute(reopened.registry.createTableSql(table));
        }
        final sourceRow = (await reopened.readRows('patients')).single;
        await standalone.insert('patients', {
          for (final column in reopened.registry.require('patients').columns)
            column.name: sourceRow[column.name],
        });
        await PatientImageImportService.standalone(standalone).importImage(
          patientId: sourceRow['id'] as int,
          name: '独立图片.png',
          bytes: image.encodePng(image.Image(width: 10, height: 10)),
          description: '独立模式',
        );
        expect(await standalone.query('material_images'), hasLength(1));
        expect(await reopened.readRows('material_images'), hasLength(1));
        expect(await reopened.pendingTasks(), isEmpty);
      } finally {
        await standalone.close();
      }
      expect((await reopened.synchronize()).ok, isTrue);
      expect(await reopened.readRows('patients'), hasLength(1));
    } finally {
      images.dispose();
      records.dispose();
      materials.dispose();
      purchases.dispose();
      financial.dispose();
      appointments.dispose();
      patients.dispose();
      users.dispose();
      await SyncRuntime.instance.releaseSession();
      db.dispose();
      await root.delete(recursive: true);
    }
  });
}
