import 'dart:convert';

import '../../data_sources/financial_data_source.dart';
import '../../data_sources/purchase_data_source.dart';
import '../../data_sources/material_data_source.dart';
import '../../data_sources/medical_record_data_source.dart';
import '../../data_sources/user_data_source.dart';
import '../../data_sources/patient_data_source.dart';
import '../../models/financial_record.dart';
import '../../models/financial_item.dart';
import '../../models/purchase_record.dart';
import '../../models/purchase_item.dart';
import '../../models/material.dart';
import '../../models/patient_material.dart';
import '../../models/material_image.dart';
import '../../models/patient_medical_record.dart';
import '../../models/medical_record_template.dart';
import '../../models/template_initialization_result.dart';
import '../../models/user.dart';
import '../../features/users/services/password_service.dart';
import '../../utils/datetime_formatter.dart';
import 'patient_sync_session.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'local_outbox_store.dart';
import 'replica_row_codec.dart';

/// 初始化期间也必须留在新版数据源路径；退出后等待重新登录绑定，不能初始化旧库。
/// 业务读写仍通过 boundReplicaSession 严格校验会话是否可用。
bool get replicaInitializationPending =>
    SyncRuntime.instance.configurationRequiresRestart ||
    (SyncRuntime.instance.requiresConfiguredSession &&
        SyncRuntime.instance.session == null);

PatientSyncSession? get boundReplicaSession {
  if (SyncRuntime.instance.configurationRequiresRestart) {
    throw SyncProtocolException('not_ready', '数据源配置已保存，请重新启动应用后使用');
  }
  final session = SyncRuntime.instance.session;
  if (session == null && SyncRuntime.instance.requiresConfiguredSession) {
    throw SyncProtocolException(
        'not_ready', 'MySQL 主库会话未就绪，请重新登录或检查设置；已阻止旧数据源写入');
  }
  return session is PatientSyncSession ? session : null;
}

Map<String, Object?> replicaFields(
        PatientSyncSession session, String table, Map<String, dynamic> model) =>
    {
      for (final entry in model.entries)
        if (entry.key != 'id' &&
            session.registry.require(table)[entry.key] != null)
          entry.key: entry.value,
    };

/// 只发送模型中实际改动的字段；显示转换不能附带改写 NULL、旧日期或其他明细。
Map<String, Object?> replicaChangedFields(
    PatientSyncSession session,
    String table,
    Map<String, dynamic> proposed,
    Map<String, dynamic> previous) {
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

int _existingId(int? id) {
  if (id == null || id == 0) {
    throw SyncProtocolException('validation', '更新必须提供已存在的记录 ID');
  }
  return id;
}

Future<bool> _delete(
    PatientSyncSession session, CommandType type, int id) async {
  await session.saveAggregate(
      type: type, id: id, fields: const {}, mutation: MutationKind.delete);
  return true;
}

Future<int> _createChild(PatientSyncSession session, CommandType type,
    int parentId, String table, Map<String, Object?> fields) async {
  final id = await LocalOutboxStore(session.cache, session.registry)
      .allocateTemporaryId(table);
  await session.saveAggregate(
      type: type,
      id: parentId,
      fields: {'updated_at': DateTimeFormatter.nowDbString()},
      children: [AggregateChildInput(table: table, id: id, fields: fields)]);
  return session.resolveRowId(table, id);
}

class ReplicaFinancialDataSource extends SqliteFinancialDataSource {
  ReplicaFinancialDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<Map<int, FinancialRecord>> getLatestRecordsForPatients(
      List<int> patientIds) async {
    final resolved = <int, int>{};
    for (final id in patientIds.toSet()) {
      resolved[id] = await session.resolvePatientId(id);
    }
    final records =
        await super.getLatestRecordsForPatients(resolved.values.toList());
    return {
      for (final entry in resolved.entries)
        if (records[entry.value] case final record?) entry.key: record
    };
  }

  @override
  Future<FinancialRecord?> getFinancialRecordById(int id) async =>
      super.getFinancialRecordById(
          await session.resolveRowId('financial_records', id));
  @override
  Future<FinancialRecord?> getLatestRecordForPatient(int patientId) async =>
      super
          .getLatestRecordForPatient(await session.resolvePatientId(patientId));
  @override
  Future<List<FinancialRecord>> getFinancialRecordsByPatientId(
          int patientId) async =>
      super.getFinancialRecordsByPatientId(
          await session.resolvePatientId(patientId));
  @override
  Future<void> ensureTablesExist() async {}
  @override
  Future<int> createFinancialRecord(FinancialRecord record) =>
      session.saveAggregate(
          type: CommandType.financialSave,
          fields: replicaFields(session, 'financial_records', record.toMap()));
  @override
  Future<bool> updateFinancialRecord(FinancialRecord record) async {
    await session.saveAggregate(
        type: CommandType.financialSave,
        id: _existingId(record.id),
        fields: replicaFields(session, 'financial_records', record.toMap()));
    return true;
  }

  @override
  Future<bool> deleteFinancialRecord(int id) =>
      _delete(session, CommandType.financialDelete, id);
  @override
  Future<List<FinancialItem>> getFinancialItemsByRecordId(int recordId) async =>
      super.getFinancialItemsByRecordId(
          await session.resolveRowId('financial_records', recordId));
  Future<int> _item(FinancialItem item, MutationKind kind) async {
    final parent =
        await session.resolveRowId('financial_records', item.financialRecordId);
    if (kind == MutationKind.create) {
      return _createChild(
          session,
          CommandType.financialSave,
          parent,
          'financial_items',
          replicaFields(session, 'financial_items', item.toMap()));
    }
    await session
        .saveAggregate(type: CommandType.financialSave, id: parent, fields: {
      'updated_at': DateTimeFormatter.nowDbString()
    }, children: [
      AggregateChildInput(
          table: 'financial_items',
          id: kind == MutationKind.create ? null : _existingId(item.id),
          mutation: kind,
          fields: replicaFields(session, 'financial_items', item.toMap())),
    ]);
    return session.resolveRowId('financial_items', item.id as int);
  }

  @override
  Future<int> createFinancialItem(FinancialItem item) =>
      _item(item, MutationKind.create);
  @override
  Future<bool> updateFinancialItem(FinancialItem item) async {
    await _item(item, MutationKind.update);
    return true;
  }

  @override
  Future<bool> deleteFinancialItem(int id) async {
    final actual = await session.resolveRowId('financial_items', id);
    final rows = await session.cache
        .query('financial_items', where: 'id = ?', whereArgs: [actual]);
    if (rows.isEmpty) return false;
    await session.saveAggregate(
        type: CommandType.financialDeleteItemAndCleanup,
        id: rows.single['financial_record_id'] as int,
        fields: const {},
        children: [
          AggregateChildInput(
              table: 'financial_items',
              id: actual,
              mutation: MutationKind.delete)
        ]);
    return true;
  }
}

class ReplicaPurchaseDataSource extends SqlitePurchaseDataSource {
  ReplicaPurchaseDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<PurchaseRecord?> getPurchaseById(int id) async =>
      super.getPurchaseById(await session.resolveRowId('purchase_records', id));
  @override
  Future<void> ensureTablesExist() async {}
  @override
  Future<int> createPurchase(PurchaseRecord purchase) => session.saveAggregate(
      type: CommandType.purchaseSave,
      fields: replicaFields(session, 'purchase_records', purchase.toMap()));
  @override
  Future<bool> updatePurchase(PurchaseRecord purchase) async {
    await session.saveAggregate(
        type: CommandType.purchaseSave,
        id: _existingId(purchase.id),
        fields: replicaFields(session, 'purchase_records', purchase.toMap()));
    return true;
  }

  @override
  Future<bool> deletePurchase(int id) =>
      _delete(session, CommandType.purchaseDelete, id);
  @override
  Future<List<PurchaseItem>> getPurchaseItemsByRecordId(int recordId) async =>
      super.getPurchaseItemsByRecordId(
          await session.resolveRowId('purchase_records', recordId));
  Future<int> _item(PurchaseItem item, MutationKind kind) async {
    final parent = item.purchaseRecordId;
    if (kind == MutationKind.create) {
      return _createChild(
          session,
          CommandType.purchaseSave,
          parent,
          'purchase_items',
          replicaFields(session, 'purchase_items', item.toMap()));
    }
    await session
        .saveAggregate(type: CommandType.purchaseSave, id: parent, fields: {
      'updated_at': DateTimeFormatter.nowDbString()
    }, children: [
      AggregateChildInput(
          table: 'purchase_items',
          id: kind == MutationKind.create ? null : _existingId(item.id),
          mutation: kind,
          fields: replicaFields(session, 'purchase_items', item.toMap()))
    ]);
    return session.resolveRowId('purchase_items', item.id as int);
  }

  @override
  Future<int> createPurchaseItem(PurchaseItem item) =>
      _item(item, MutationKind.create);
  @override
  Future<bool> updatePurchaseItem(PurchaseItem item) async {
    await _item(item, MutationKind.update);
    return true;
  }

  @override
  Future<bool> deletePurchaseItem(int id) async {
    final actual = await session.resolveRowId('purchase_items', id);
    final rows = await session.cache
        .query('purchase_items', where: 'id = ?', whereArgs: [actual]);
    if (rows.isEmpty) return false;
    await session.saveAggregate(
        type: CommandType.purchaseDeleteItemAndCleanup,
        id: rows.single['purchase_record_id'] as int,
        fields: const {},
        children: [
          AggregateChildInput(
              table: 'purchase_items',
              id: actual,
              mutation: MutationKind.delete)
        ]);
    return true;
  }
}

class ReplicaMaterialDataSource extends SqliteMaterialDataSource {
  ReplicaMaterialDataSource(this.session) : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<MaterialInfo?> getMaterialById(int id) async =>
      super.getMaterialById(await session.resolveRowId('materials', id));
  @override
  Future<int> createMaterial(MaterialInfo material) => session.saveAggregate(
      type: CommandType.materialSave,
      fields: replicaFields(session, 'materials', material.toMap()));
  @override
  Future<bool> updateMaterial(MaterialInfo material) async {
    await session.saveAggregate(
        type: CommandType.materialSave,
        id: _existingId(material.id),
        fields: replicaFields(session, 'materials', material.toMap()));
    return true;
  }

  @override
  Future<bool> deleteMaterial(int id) =>
      _delete(session, CommandType.materialDelete, id);
  @override
  Future<bool> clearAllMaterials() async {
    for (final row in await session.readRows('materials')) {
      await deleteMaterial(row['id'] as int);
    }
    return true;
  }
}

class ReplicaMedicalRecordDataSource extends SqliteMedicalRecordDataSource {
  ReplicaMedicalRecordDataSource(this.session,
      {super.doctorName, super.isAdmin})
      : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<TemplateInitializationResult> initializeDefaultTemplates() async {
    // 先收敛已有任务与远端模板；模板配置沿用协议的仅联网写入要求。
    final result = await session.synchronize();
    if (!result.ok || session.offline) {
      throw SyncProtocolException(
          'online_required', '补充疾病预设需要联网且同步未受阻，请处理连接或同步任务后重试');
    }
    return super.initializeDefaultTemplates();
  }

  @override
  Future<List<PatientMedicalRecord>> getPatientMedicalRecords(
          int patientId) async =>
      super.getPatientMedicalRecords(await session.resolvePatientId(patientId));
  @override
  Future<PatientMedicalRecord?> getMedicalRecordById(int id) async =>
      super.getMedicalRecordById(
          await session.resolveRowId('patient_medical_records', id));
  @override
  Future<MedicalRecordTemplate?> getTemplateById(int id) async =>
      super.getTemplateById(
          await session.resolveRowId('medical_record_templates', id));
  @override
  Future<int> getMedicalRecordsCount(int patientId) async =>
      super.getMedicalRecordsCount(await session.resolvePatientId(patientId));
  @override
  Future<List<PatientMedicalRecord>> searchMedicalRecords(String query,
          {int? patientId}) async =>
      super.searchMedicalRecords(query,
          patientId: patientId == null
              ? null
              : await session.resolvePatientId(patientId));
  @override
  Future<List<PatientMedicalRecord>> getDoctorMedicalRecords(String doctorName,
          {int? patientId}) async =>
      super.getDoctorMedicalRecords(doctorName,
          patientId: patientId == null
              ? null
              : await session.resolvePatientId(patientId));
  @override
  Future<int> getDoctorMedicalRecordsCount(String doctorName,
          {int? patientId}) async =>
      super.getDoctorMedicalRecordsCount(doctorName,
          patientId: patientId == null
              ? null
              : await session.resolvePatientId(patientId));
  @override
  Future<Map<String, dynamic>> getMedicalRecordsPage(
          {required int patientId,
          required int page,
          required int pageSize,
          String? searchQuery,
          String? sortField,
          bool sortAscending = false}) async =>
      super.getMedicalRecordsPage(
          patientId: await session.resolvePatientId(patientId),
          page: page,
          pageSize: pageSize,
          searchQuery: searchQuery,
          sortField: sortField,
          sortAscending: sortAscending);
  @override
  Future<void> ensureTablesExist() async {}
  @override
  Future<int> createMedicalRecord(PatientMedicalRecord record) =>
      session.saveAggregate(
          type: CommandType.medicalRecordSave,
          fields: replicaFields(
              session, 'patient_medical_records', record.toMap()));
  @override
  Future<bool> updateMedicalRecord(PatientMedicalRecord record) async {
    await session.saveAggregate(
        type: CommandType.medicalRecordSave,
        id: _existingId(record.id),
        fields:
            replicaFields(session, 'patient_medical_records', record.toMap()));
    return true;
  }

  @override
  Future<bool> deleteMedicalRecord(int id) =>
      _delete(session, CommandType.medicalRecordDelete, id);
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
              : 'server:medical_record_templates:${row['id']}'
    ];
  }

  @override
  Future<int> createTemplate(MedicalRecordTemplate template) =>
      session.saveAggregate(
          type: CommandType.recordTemplateSave,
          fields: replicaFields(
              session, 'medical_record_templates', template.toMap()));
  @override
  Future<bool> updateTemplate(MedicalRecordTemplate template) async {
    final id = template.id;
    if (id == null) throw SyncProtocolException('validation', '模板缺少 ID');
    await session.saveAggregate(
        type: CommandType.recordTemplateSave,
        id: id,
        fields: replicaFields(
            session, 'medical_record_templates', template.toMap()),
        expectedMembers: await _templateMembers(id));
    return true;
  }

  @override
  Future<bool> deleteTemplate(int id) async {
    await session.saveAggregate(
        type: CommandType.recordTemplateDelete,
        id: id,
        fields: const {},
        mutation: MutationKind.delete,
        expectedMembers: await _templateMembers(id));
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
    return session.saveAggregate(type: CommandType.userSave, fields: {
      ...replicaFields(session, 'users', user.toMap()),
      'updated_at': DateTimeFormatter.nowDbString(),
    });
  }

  @override
  Future<bool> updateUser(User user) async {
    await session.saveAggregate(
        type: CommandType.userSave,
        id: _existingId(user.id),
        fields: {
          ...replicaFields(session, 'users', user.toMap()),
          'updated_at': DateTimeFormatter.nowDbString()
        });
    return true;
  }

  @override
  Future<bool> deleteUser(int id) =>
      _delete(session, CommandType.userDelete, id);
  @override
  Future<bool> updateUserPermissions(
      int userId, Map<String, bool> permissions) async {
    await session.saveAggregate(
        type: CommandType.userSave,
        id: userId,
        fields: {'module_permissions': jsonEncode(permissions)});
    return true;
  }

  @override
  Future<int> updateUserPassword(int userId, String hashedPassword) async {
    await session.saveAggregate(
        type: CommandType.userChangePassword,
        id: userId,
        fields: {'password': hashedPassword});
    return 1;
  }

  @override
  Future<bool> registerUser(String username, String? email,
      String hashedPassword, String role) async {
    await createUser(User(
        username: username,
        email: email,
        password: hashedPassword,
        role: role));
    return true;
  }

  @override
  Future<User?> authenticateUser(String username, String password) async {
    final user = await getUserByUsername(username);
    if (user == null ||
        !PasswordService().verifyPassword(password, user.password).isValid) {
      return null;
    }
    return user;
  }
}

class ReplicaPatientDataSource extends SqlitePatientDataSource {
  ReplicaPatientDataSource(this.session, {super.doctorName, super.isAdmin})
      : super(session.cache);
  final PatientSyncSession session;
  @override
  Future<List<PatientMaterial>> getPatientMaterials(int patientId) async =>
      super.getPatientMaterials(await session.resolvePatientId(patientId));
  @override
  Future<List<MaterialImage>> getMaterialImages(int materialId) async =>
      super.getMaterialImages(
          await session.resolveRowId('patient_materials', materialId));
  @override
  Future<List<MaterialImage>> getMaterialImageMetadata(int materialId) async =>
      super.getMaterialImageMetadata(
          await session.resolveRowId('patient_materials', materialId));
  @override
  Future<MaterialImage?> getMaterialImage(int imageId) async {
    final id = await session.resolveRowId('material_images', imageId);
    final image = await super.getMaterialImage(id);
    if (image == null || image.imageData.isNotEmpty) return image;
    // 缓存只有缩略图：在线时按需取回原图并写回缓存同一列。
    final original = await session.fetchOriginalImage(id);
    return original == null ? image : await super.getMaterialImage(id);
  }

  @override
  Future<PatientMaterial> addPatientMaterial(PatientMaterial material) async {
    final id = await session.saveAggregate(
        type: CommandType.patientMaterialSave,
        fields: replicaFields(session, 'patient_materials', material.toMap()));
    return material.copyWith(
        id: id, patientId: await session.resolvePatientId(material.patientId));
  }

  @override
  Future<bool> updatePatientMaterial(PatientMaterial material) async {
    await session.saveAggregate(
        type: CommandType.patientMaterialSave,
        id: _existingId(material.id),
        fields: replicaFields(session, 'patient_materials', material.toMap()));
    return true;
  }

  @override
  Future<bool> deletePatientMaterial(int id) =>
      _delete(session, CommandType.patientMaterialDelete, id);
  Future<int> _image(MaterialImage image, MutationKind kind) async {
    final materialId = image.requiredMaterialId;
    if (kind == MutationKind.create) {
      return _createChild(
          session,
          CommandType.patientMaterialSave,
          materialId,
          'material_images',
          replicaFields(session, 'material_images', image.toMap()));
    }
    await session.saveAggregate(
        type: CommandType.patientMaterialSave,
        id: materialId,
        fields: const {},
        children: [
          AggregateChildInput(
              table: 'material_images',
              id: kind == MutationKind.create ? null : _existingId(image.id),
              mutation: kind,
              fields: replicaFields(session, 'material_images', image.toMap()))
        ]);
    return session.resolveRowId('material_images', image.id as int);
  }

  @override
  Future<MaterialImage> addMaterialImage(MaterialImage image) async =>
      image.copyWith(
          id: await _image(image, MutationKind.create),
          materialId: await session.resolveRowId(
              'patient_materials', image.requiredMaterialId));
  @override
  Future<bool> updateMaterialImage(MaterialImage image) async {
    await _image(image, MutationKind.update);
    return true;
  }

  @override
  Future<bool> deleteMaterialImage(int imageId) async {
    final actual = await session.resolveRowId('material_images', imageId);
    final rows = await session.cache
        .query('material_images', where: 'id = ?', whereArgs: [actual]);
    if (rows.isEmpty) return false;
    final materialId = rows.single['material_id'];
    if (materialId is! int) {
      throw SyncProtocolException('validation', '图片未关联患者材料，无法通过患者材料删除图片');
    }
    await session.saveAggregate(
        type: CommandType.patientMaterialSave,
        id: materialId,
        fields: const {},
        children: [
          AggregateChildInput(
              table: 'material_images',
              id: actual,
              mutation: MutationKind.delete)
        ]);
    return true;
  }
}
