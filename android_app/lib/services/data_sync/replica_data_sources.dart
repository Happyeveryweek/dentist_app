import 'dart:convert';
import '../../data_sources/patient_data_source.dart';
import '../../data_sources/appointment_data_source.dart';
import '../../data_sources/financial_data_source.dart';
import '../../data_sources/material_data_source.dart';
import '../../data_sources/sqlite_purchase_data_source.dart';
import '../../data_sources/sqlite_medical_record_data_source.dart';
import '../../data_sources/sqlite_user_data_source.dart';
import '../../models/database_models.dart' show Patient, Appointment;
import '../../models/financial_record.dart';
import '../../models/financial_item.dart';
import '../../models/purchase_record.dart';
import '../../models/purchase_item.dart';
import '../../models/material.dart';
import '../../models/patient_medical_record.dart';
import '../../models/medical_record_template.dart';
import '../../models/user.dart';
import '../../utils/datetime_formatter.dart';
import '../../utils/pinyin_util.dart';
import 'patient_sync_session.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'local_outbox_store.dart';
import 'replica_row_codec.dart';

PatientSyncSession? get boundReplicaSession {
  if (SyncRuntime.instance.configurationRequiresRestart) {
    throw SyncProtocolException('not_ready', '数据源配置已保存，请重新启动应用后使用');
  }
  final session = SyncRuntime.instance.session;
  if (session == null && SyncRuntime.instance.requiresConfiguredSession) {
    throw SyncProtocolException('not_ready', '主库会话未就绪，已阻止旧数据源写入');
  }
  return session is PatientSyncSession ? session : null;
}

Map<String, Object?> replicaFields(
  PatientSyncSession session,
  String table,
  Map<String, dynamic> row,
) => {
  for (final entry in row.entries)
    if (entry.key != 'id' && session.registry.require(table)[entry.key] != null)
      entry.key: entry.value,
};

/// 只发送模型中实际改动的字段；显示转换不能附带改写 NULL、旧日期或其他明细。
Map<String, Object?> replicaChangedFields(
  PatientSyncSession session,
  String table,
  Map<String, dynamic> proposed,
  Map<String, dynamic> previous,
) {
  final changes = <String, dynamic>{
    for (final entry in proposed.entries)
      if (entry.key != 'id' &&
          entry.key != 'created_at' &&
          entry.key != 'updated_at' &&
          jsonEncode(entry.value) != jsonEncode(previous[entry.key]))
        entry.key: entry.value,
  };
  if (changes.isEmpty) return {};
  if (proposed.containsKey('updated_at')) {
    changes['updated_at'] = proposed['updated_at'];
  }
  return replicaFields(session, table, changes);
}

int _id(int? value) {
  if (value == null || value == 0) {
    throw SyncProtocolException('validation', '更新缺少记录 ID');
  }
  return value;
}

Future<bool> _delete(
  PatientSyncSession session,
  CommandType type,
  int id,
) async {
  await session.saveAggregate(
    type: type,
    id: id,
    fields: const {},
    mutation: MutationKind.delete,
  );
  return true;
}

Future<int> _child(
  PatientSyncSession session,
  CommandType type,
  String table,
  int parent,
  int? id,
  Map<String, Object?> fields,
) async {
  final actual =
      id ??
      await LocalOutboxStore(
        session.cache,
        session.registry,
      ).allocateTemporaryId(table);
  await session.saveAggregate(
    type: type,
    id: parent,
    fields: {'updated_at': DateTimeFormatter.nowDbString()},
    children: [
      AggregateChildInput(
        table: table,
        id: actual,
        mutation: id == null ? MutationKind.create : MutationKind.update,
        fields: fields,
      ),
    ],
  );
  return session.resolveRowId(table, actual);
}

class ReplicaPatientDataSource extends SqlitePatientDataSource {
  ReplicaPatientDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  Map<String, Object?> _fields(Patient patient) {
    patient.namePinyin = PinyinUtil.toPinyin(patient.name);
    patient.nameInitials = PinyinUtil.getInitials(patient.name);
    return replicaFields(session, 'patients', patient.toMap());
  }

  @override
  Future<Patient?> getPatientById(int id) async =>
      super.getPatientById(await session.resolvePatientId(id));
  @override
  Future<int> createPatient(Patient patient) => session.saveAggregate(
    type: CommandType.patientSave,
    fields: _fields(patient),
  );
  @override
  Future<bool> updatePatient(
    Patient patient, {
    Map<String, Object?>? changedFields,
  }) async {
    final old = await session.readPatient(_id(patient.id));
    if (old == null) {
      throw SyncProtocolException('version_conflict', '患者已变化，请重新打开');
    }
    final fields =
        (changedFields == null
              ? replicaChangedFields(
                session,
                'patients',
                patient.toMap(),
                Patient.fromMap(Map<String, dynamic>.from(old)).toMap(),
              )
              : <String, Object?>{
                ...changedFields,
                'updated_at': DateTimeFormatter.toDbString(patient.updatedAt),
              })
          ..remove('created_at');
    if (fields.containsKey('name') && old['name'] != patient.name) {
      fields['name_pinyin'] = PinyinUtil.toPinyin(patient.name);
      fields['name_initials'] = PinyinUtil.getInitials(patient.name);
    } else {
      fields.remove('name_pinyin');
      fields.remove('name_initials');
    }
    if (fields.containsKey('address') && old['address'] != patient.address) {
      fields['address_pinyin'] =
          patient.address == null
              ? null
              : PinyinUtil.toPinyin(patient.address as String);
    } else {
      fields.remove('address_pinyin');
    }
    await session.saveAggregate(
      type: CommandType.patientSave,
      id: _id(patient.id),
      fields: fields,
    );
    return true;
  }

  @override
  Future<bool> deletePatient(int id) async {
    await session.deletePatient(id);
    return true;
  }
}

class ReplicaAppointmentDataSource extends SqliteAppointmentDataSource {
  ReplicaAppointmentDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  Map<String, Object?> _fields(Appointment appointment) => {
    ...replicaFields(session, 'appointments', appointment.toMap()),
    'appointment_time':
        '${appointment.appointmentDate.hour.toString().padLeft(2, '0')}:${appointment.appointmentDate.minute.toString().padLeft(2, '0')}:${appointment.appointmentDate.second.toString().padLeft(2, '0')}',
  };
  @override
  Future<int> createAppointment(Appointment appointment) =>
      session.saveAggregate(
        type: CommandType.appointmentSave,
        fields: _fields(appointment),
      );
  @override
  Future<bool> updateAppointment(Appointment appointment) async {
    final id = await session.resolveRowId('appointments', _id(appointment.id));
    final rows = await session.cache.query(
      'appointments',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) {
      throw SyncProtocolException('version_conflict', '预约已变化，请重新打开');
    }
    final fields = replicaChangedFields(
      session,
      'appointments',
      _fields(appointment),
      _fields(Appointment.fromMap(rows.single)),
    );
    if (fields.isEmpty) return true;
    await session.saveAggregate(
      type: CommandType.appointmentSave,
      id: id,
      fields: fields,
    );
    return true;
  }

  @override
  Future<bool> deleteAppointment(int id) async {
    await session.deleteAppointmentRecord(id);
    return true;
  }

  @override
  Future<Appointment?> getAppointmentById(int id) async =>
      super.getAppointmentById(await session.resolveAppointmentId(id));
  @override
  Future<List<Appointment>> getAppointmentsByPatientId(
    int patientId, {
    String? doctorFilter,
  }) async => super.getAppointmentsByPatientId(
    await session.resolvePatientId(patientId),
    doctorFilter: doctorFilter,
  );
}

class ReplicaFinancialDataSource extends SqliteFinancialDataSource {
  ReplicaFinancialDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<Map<int, List<FinancialItem>>> getFinancialItemsByRecordIds(
    List<int> recordIds,
  ) async {
    final resolved = <int, int>{};
    for (final id in recordIds.toSet()) {
      resolved[id] = await session.resolveRowId('financial_records', id);
    }
    final items = await super.getFinancialItemsByRecordIds(
      resolved.values.toList(),
    );
    return {
      for (final entry in resolved.entries)
        entry.key: List<FinancialItem>.from(items[entry.value] ?? const []),
    };
  }

  @override
  Future<FinancialRecord?> getFinancialRecordById(int id) async =>
      super.getFinancialRecordById(
        await session.resolveRowId('financial_records', id),
      );
  @override
  Future<int> createFinancialRecord(FinancialRecord record) =>
      session.saveAggregate(
        type: CommandType.financialSave,
        fields: replicaFields(session, 'financial_records', record.toMap()),
      );
  @override
  Future<bool> updateFinancialRecord(FinancialRecord record) async {
    await session.saveAggregate(
      type: CommandType.financialSave,
      id: _id(record.id),
      fields: replicaFields(session, 'financial_records', record.toMap()),
    );
    return true;
  }

  @override
  Future<bool> deleteFinancialRecord(int id) =>
      _delete(session, CommandType.financialDelete, id);
  @override
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int recordId) async =>
      super.getFinancialItemsByRecordId(
        await session.resolveRowId('financial_records', recordId),
      );
  @override
  Future<int> createFinancialItem(FinancialItem item) => _child(
    session,
    CommandType.financialSave,
    'financial_items',
    item.financialRecordId,
    null,
    replicaFields(session, 'financial_items', item.toMap()),
  );
  @override
  Future<bool> updateFinancialItem(FinancialItem item) async {
    await _child(
      session,
      CommandType.financialSave,
      'financial_items',
      item.financialRecordId,
      _id(item.id),
      replicaFields(session, 'financial_items', item.toMap()),
    );
    return true;
  }

  @override
  Future<bool> deleteFinancialItem(int id) async {
    final actual = await session.resolveRowId('financial_items', id);
    final rows = await session.cache.query(
      'financial_items',
      where: 'id = ?',
      whereArgs: [actual],
    );
    if (rows.isEmpty) return false;
    await session.saveAggregate(
      type: CommandType.financialDeleteItemAndCleanup,
      id: rows.single['financial_record_id'] as int,
      fields: const {},
      children: [
        AggregateChildInput(
          table: 'financial_items',
          id: actual,
          mutation: MutationKind.delete,
        ),
      ],
    );
    return true;
  }
}

class ReplicaMaterialDataSource extends SqliteMaterialDataSource {
  ReplicaMaterialDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<DentalMaterial?> getMaterialById(int id) async =>
      super.getMaterialById(await session.resolveRowId('materials', id));
  @override
  Future<int> createMaterial(DentalMaterial material) => session.saveAggregate(
    type: CommandType.materialSave,
    fields: replicaFields(session, 'materials', material.toMap()),
  );
  @override
  Future<bool> updateMaterial(DentalMaterial material) async {
    await session.saveAggregate(
      type: CommandType.materialSave,
      id: _id(material.id),
      fields: replicaFields(session, 'materials', material.toMap()),
    );
    return true;
  }

  @override
  Future<bool> deleteMaterial(int id) =>
      _delete(session, CommandType.materialDelete, id);
}

class ReplicaPurchaseDataSource extends SqlitePurchaseDataSource {
  ReplicaPurchaseDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<PurchaseRecord?> getPurchaseById(int id) async =>
      super.getPurchaseById(await session.resolveRowId('purchase_records', id));
  @override
  Future<int> createPurchase(PurchaseRecord purchase) => session.saveAggregate(
    type: CommandType.purchaseSave,
    fields: replicaFields(session, 'purchase_records', purchase.toMap()),
  );
  @override
  Future<bool> updatePurchase(PurchaseRecord purchase) async {
    await session.saveAggregate(
      type: CommandType.purchaseSave,
      id: _id(purchase.id),
      fields: replicaFields(session, 'purchase_records', purchase.toMap()),
    );
    return true;
  }

  @override
  Future<bool> deletePurchase(int id) =>
      _delete(session, CommandType.purchaseDelete, id);
  @override
  Future<List<dynamic>> getPurchaseItemsByRecordId(int recordId) async =>
      super.getPurchaseItemsByRecordId(
        await session.resolveRowId('purchase_records', recordId),
      );
  @override
  Future<int> createPurchaseItemWithTotals(PurchaseItem item) => _child(
    session,
    CommandType.purchaseSave,
    'purchase_items',
    item.purchaseRecordId,
    null,
    replicaFields(session, 'purchase_items', item.toMap()),
  );
  @override
  Future<bool> updatePurchaseItemWithTotals(PurchaseItem item) async {
    await _child(
      session,
      CommandType.purchaseSave,
      'purchase_items',
      item.purchaseRecordId,
      _id(item.id),
      replicaFields(session, 'purchase_items', item.toMap()),
    );
    return true;
  }

  @override
  Future<bool> deletePurchaseItemWithTotals(
    int itemId, {
    required int purchaseRecordId,
  }) async {
    await session.saveAggregate(
      type: CommandType.purchaseDeleteItemAndCleanup,
      id: purchaseRecordId,
      fields: const {},
      children: [
        AggregateChildInput(
          table: 'purchase_items',
          id: itemId,
          mutation: MutationKind.delete,
        ),
      ],
    );
    return true;
  }
}

class ReplicaMedicalRecordDataSource extends SqliteMedicalRecordDataSource {
  ReplicaMedicalRecordDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<List<PatientMedicalRecord>> getPatientMedicalRecords(
    int patientId,
  ) async =>
      super.getPatientMedicalRecords(await session.resolvePatientId(patientId));
  @override
  Future<PatientMedicalRecord?> getMedicalRecord(int recordId) async =>
      super.getMedicalRecord(
        await session.resolveRowId('patient_medical_records', recordId),
      );
  @override
  Future<int> createMedicalRecord(PatientMedicalRecord record) =>
      session.saveAggregate(
        type: CommandType.medicalRecordSave,
        fields: replicaFields(
          session,
          'patient_medical_records',
          record.toMap(),
        ),
      );
  @override
  Future<bool> updateMedicalRecord(PatientMedicalRecord record) async {
    await session.saveAggregate(
      type: CommandType.medicalRecordSave,
      id: _id(record.id),
      fields: replicaFields(session, 'patient_medical_records', record.toMap()),
    );
    return true;
  }

  @override
  Future<bool> deleteMedicalRecord(int recordId) =>
      _delete(session, CommandType.medicalRecordDelete, recordId);
  @override
  Future<bool> hasMedicalRecords(int patientId) async =>
      (await getPatientMedicalRecords(patientId)).isNotEmpty;
  Future<List<String>> _templateMembers(int id) async {
    final actual = await session.resolveRowId('medical_record_templates', id);
    final rows = await session.readRows('medical_record_templates');
    final parent = rows.singleWhere((r) => r['id'] == actual);
    if (!templateParentNameMeansRoot(parent['parent_name'] as String?)) {
      return [];
    }
    return [
      for (final row in rows)
        if (row['category'] == parent['category'] &&
            row['parent_name'] == parent['name'])
          (row['id'] as int) < 0
              ? 'local:${session.deviceId}:medical_record_templates:${row['id']}'
              : 'server:medical_record_templates:${row['id']}',
    ];
  }

  @override
  Future<int> createTemplate(MedicalRecordTemplate template) =>
      session.saveAggregate(
        type: CommandType.recordTemplateSave,
        fields: replicaFields(
          session,
          'medical_record_templates',
          template.toMap(),
        ),
      );
  @override
  Future<bool> updateTemplate(MedicalRecordTemplate template) async {
    final id = template.id;
    if (id == null) throw SyncProtocolException('validation', '模板缺少 ID');
    await session.saveAggregate(
      type: CommandType.recordTemplateSave,
      id: id,
      fields: replicaFields(
        session,
        'medical_record_templates',
        template.toMap(),
      ),
      expectedMembers: await _templateMembers(id),
    );
    return true;
  }

  @override
  Future<bool> deleteTemplate(int templateId) async {
    await session.saveAggregate(
      type: CommandType.recordTemplateDelete,
      id: templateId,
      fields: const {},
      mutation: MutationKind.delete,
      expectedMembers: await _templateMembers(templateId),
    );
    return true;
  }
}

class ReplicaUserDataSource extends SqliteUserDataSource {
  ReplicaUserDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<User?> getUserById(int id) async =>
      super.getUserById(await session.resolveRowId('users', id));
  @override
  Future<int> createUser(User user) {
    final email = user.email;
    if (email == null || email.trim().isEmpty) {
      throw SyncProtocolException('validation', 'MySQL 用户表要求填写邮箱');
    }
    return session.saveAggregate(
      type: CommandType.userSave,
      fields: {
        ...replicaFields(session, 'users', user.toMap()),
        'updated_at': DateTimeFormatter.nowDbString(),
      },
    );
  }

  @override
  Future<bool> updateUser(User user) async {
    await session.saveAggregate(
      type: CommandType.userSave,
      id: _id(user.id),
      fields: {
        ...replicaFields(session, 'users', user.toMap()),
        'updated_at': DateTimeFormatter.nowDbString(),
      },
    );
    return true;
  }

  @override
  Future<bool> deleteUser(int id) =>
      _delete(session, CommandType.userDelete, id);
  @override
  Future<bool> updateUserPassword(int id, String passwordHash) async {
    await session.saveAggregate(
      type: CommandType.userChangePassword,
      id: id,
      fields: {'password': passwordHash},
    );
    return true;
  }

  @override
  Future<bool> updateUserPermissions(
    int userId,
    Map<String, bool> permissions,
  ) async {
    await session.saveAggregate(
      type: CommandType.userSave,
      id: userId,
      fields: {'module_permissions': jsonEncode(permissions)},
    );
    return true;
  }
}

int replicaFailureId(String reason) {
  if (boundReplicaSession != null) {
    throw SyncProtocolException('permission_denied', reason);
  }
  return -1;
}
