import 'dart:typed_data';

import 'primary_store.dart';
import 'replica_row_codec.dart';
import 'sync_protocol.dart';
import 'sync_table_registry.dart';

typedef BlobLookup = Future<Uint8List?> Function(String sha256, int length);

class CommandApplier {
  CommandApplier(this.registry);

  final SyncTableRegistry registry;

  Future<ApplyResult> apply({
    required PrimaryTransaction tx,
    required SyncCommand command,
    required BlobLookup readBlob,
    required Map<String, int> priorIdMap,
  }) async {
    final changes = <RowChange>[];
    final idMap = <IdMapping>[];
    final assigned = Map<String, int>.from(priorIdMap);

    switch (command.commandType) {
      case CommandType.syncDeleteMissingIndexes:
        return _deleteMissingIndexes(tx, command);
      case CommandType.financialSave:
        return _financialSave(tx, command, assigned, changes, idMap);
      case CommandType.financialDelete:
        return _deleteAggregate(
          tx,
          command,
          parentTable: 'financial_records',
          childTable: 'financial_items',
          childColumn: 'financial_record_id',
          assigned: assigned,
          changes: changes,
        );
      case CommandType.financialDeleteItemAndCleanup:
      case CommandType.purchaseDeleteItemAndCleanup:
        return _cleanupItem(tx, command, assigned, changes);
      case CommandType.purchaseSave:
        return _purchaseSave(tx, command, assigned, changes, idMap);
      case CommandType.purchaseDelete:
        return _deleteAggregate(
          tx,
          command,
          parentTable: 'purchase_records',
          childTable: 'purchase_items',
          childColumn: 'purchase_record_id',
          assigned: assigned,
          changes: changes,
        );
      case CommandType.patientDelete:
        return _deletePatient(tx, command, assigned, changes);
      case CommandType.recordTemplateDelete:
        return _deleteTemplate(tx, command, assigned, changes);
      case CommandType.recordTemplateSave:
        return _saveTemplate(tx, command, assigned, changes);
      case CommandType.userAuthUpgrade:
        return _upgradePassword(tx, command, changes);
      case CommandType.initialDataImport:
        return _importTemplates(tx, command, assigned, changes, idMap);
      case CommandType.materialDelete:
        return _deleteMaterial(tx, command, assigned, changes);
      case CommandType.patientMaterialSave:
        return _savePatientMaterial(
          tx,
          command,
          assigned,
          changes,
          idMap,
          readBlob,
        );
      case CommandType.patientMaterialDelete:
        return _deletePatientMaterial(tx, command, assigned, changes);
      default:
        _rejectUnexpectedChildren(command);
        return _simple(tx, command, assigned, changes, idMap, readBlob);
    }
  }

  void _rejectUnexpectedChildren(SyncCommand command) {
    final allowed = _allowedChildren(command.commandType);
    for (final table in command.payload.children.keys) {
      if (!allowed.contains(table)) {
        throw SyncProtocolException('validation', '命令不能写入子表 $table');
      }
    }
  }

  Future<ApplyResult> _deleteMissingIndexes(
    PrimaryTransaction tx,
    SyncCommand command,
  ) async {
    final payload = command.payload;
    if (payload.mutationKind != MutationKind.update ||
        payload.fields.isNotEmpty ||
        payload.children.isNotEmpty ||
        payload.expectedRows.isEmpty) {
      throw SyncProtocolException('validation', '删除版本索引的确认范围无效');
    }
    final states = {
      for (final row in await tx.listRowStates())
        '${row['table_name']}:${row['record_id']}': row,
    };
    for (final wire in payload.expectedRows.keys) {
      final ref = RowRef.parse(wire);
      registry.require(ref.table);
      if (!ref.server ||
          states['${ref.table}:${ref.id}']?['is_deleted'] != 0 ||
          await tx.readRow(ref.table, ref.id) != null) {
        throw SyncProtocolException('version_conflict', '记录已恢复或版本状态已变化，请重新检查');
      }
      await tx.deleteRowState(ref.table, ref.id);
    }
    return ApplyResult(changes: const [], idMap: const []);
  }

  Set<String> _allowedChildren(CommandType type) {
    switch (type) {
      case CommandType.patientSave:
        return const {'appointments'};
      case CommandType.userSave:
        return const {'ai_provider_settings'};
      case CommandType.financialSave:
      case CommandType.financialDeleteItemAndCleanup:
        return const {'financial_items'};
      case CommandType.purchaseSave:
      case CommandType.purchaseDeleteItemAndCleanup:
        return const {'purchase_items'};
      case CommandType.patientMaterialSave:
        return const {'material_images'};
      default:
        return const {};
    }
  }

  Future<ApplyResult> _simple(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap,
    BlobLookup readBlob,
  ) async {
    final table = command.commandType.rootTable;
    final payload = command.payload;
    if (command.commandType == CommandType.userSave &&
        payload.children.isNotEmpty) {
      final userId = _requireExisting(payload.rootRef, assigned);
      if (userId != command.actorUserId ||
          !payload.fields.containsKey('password')) {
        throw SyncProtocolException('permission_denied', '只能随本人密码更新 AI 密文');
      }
      for (final child
          in payload.children['ai_provider_settings'] ?? <ChildMutation>[]) {
        final ref = RowRef.parse(child.ref);
        final row = await tx.readRow(
          'ai_provider_settings',
          _requireExisting(child.ref, assigned),
        );
        if (ref.table != 'ai_provider_settings' ||
            child.mutationKind != MutationKind.update ||
            row == null ||
            row['account_user_id'] != userId ||
            row['database_uuid'] != command.databaseUuid ||
            child.fields.keys.any(
              (key) =>
                  !const {
                    'key_ciphertext',
                    'key_nonce',
                    'updated_at',
                  }.contains(key),
            )) {
          throw SyncProtocolException(
            'permission_denied',
            'AI 密文不属于当前账号或变更字段无效',
          );
        }
      }
    }
    if (payload.mutationKind == MutationKind.create) {
      final id = await _insert(tx, table, payload.fields, assigned, readBlob);
      _remember(payload.rootRef, id, assigned, idMap);
      changes.add(RowChange(table: table, id: id, deleted: false));
      await _applyChildren(tx, payload, assigned, changes, idMap, readBlob);
      return ApplyResult(changes: changes, idMap: idMap);
    }
    final id = _requireExisting(payload.rootRef, assigned);
    await _expectRow(tx, table, id, payload);
    if (payload.mutationKind == MutationKind.delete) {
      await tx.deleteRow(table, id);
      changes.add(RowChange(table: table, id: id, deleted: true));
      return ApplyResult(changes: changes, idMap: idMap);
    }
    final values = await _coerce(table, payload.fields, assigned, readBlob);
    final affected = await tx.updateRow(table, id, values);
    if (affected != 1) {
      throw SyncProtocolException('validation', '更新目标不存在，不能改为新增');
    }
    changes.add(RowChange(table: table, id: id, deleted: false));
    await _applyChildren(tx, payload, assigned, changes, idMap, readBlob);
    return ApplyResult(changes: changes, idMap: idMap);
  }

  Future<ApplyResult> _financialSave(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap,
  ) async {
    final payload = command.payload;
    _rejectUnexpectedChildren(command);
    if (payload.fields.containsKey('total_quantity')) {
      throw SyncProtocolException('validation', '收费数量由明细汇总，不能由客户端指定');
    }
    late int recordId;
    if (payload.mutationKind == MutationKind.create) {
      final values = await _coerce(
        'financial_records',
        payload.fields,
        assigned,
        _noBlob,
      );
      values['total_quantity'] = 0;
      recordId = await tx.insertRow('financial_records', values);
      _remember(payload.rootRef, recordId, assigned, idMap);
    } else {
      recordId = _requireExisting(payload.rootRef, assigned);
      await _expectRow(tx, 'financial_records', recordId, payload);
      final values = await _coerce(
        'financial_records',
        payload.fields,
        assigned,
        _noBlob,
      );
      values.remove('total_quantity');
      if (values.isNotEmpty) {
        final affected = await tx.updateRow(
          'financial_records',
          recordId,
          values,
        );
        if (affected != 1) {
          throw SyncProtocolException('validation', '收费主记录不存在');
        }
      }
    }
    await _applyChildTable(
      tx,
      'financial_items',
      payload.children['financial_items'] ?? const [],
      assigned,
      changes,
      idMap,
      parentColumn: 'financial_record_id',
      parentId: recordId,
      payload: payload,
    );
    final items = await _childrenOf(
      tx,
      'financial_items',
      'financial_record_id',
      recordId,
    );
    var quantity = 0;
    for (final item in items) {
      final raw = item['quantity'];
      if (raw == null) {
        throw SyncProtocolException('validation', '新收费明细数量不能为空');
      }
      if (raw is! int) {
        throw SyncProtocolException('validation', '收费数量不是整数');
      }
      quantity += raw;
    }
    await tx.updateRow('financial_records', recordId, {
      'total_quantity': quantity,
    });
    changes.add(
      RowChange(table: 'financial_records', id: recordId, deleted: false),
    );
    return ApplyResult(
      changes: changes,
      idMap: idMap,
      returnValues: {
        'total_quantity': quantity,
        'patient_total_cost_untouched': 1,
      },
    );
  }

  Future<ApplyResult> _purchaseSave(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap,
  ) async {
    final payload = command.payload;
    _rejectUnexpectedChildren(command);
    if (payload.fields.containsKey('total_quantity') ||
        payload.fields.containsKey('total_amount')) {
      throw SyncProtocolException('validation', '采购汇总由明细计算，不能由客户端指定');
    }
    late int recordId;
    if (payload.mutationKind == MutationKind.create) {
      final values = await _coerce(
        'purchase_records',
        payload.fields,
        assigned,
        _noBlob,
      );
      values['total_quantity'] = 0;
      values['total_amount'] = '0.00';
      recordId = await tx.insertRow('purchase_records', values);
      _remember(payload.rootRef, recordId, assigned, idMap);
    } else {
      recordId = _requireExisting(payload.rootRef, assigned);
      await _expectRow(tx, 'purchase_records', recordId, payload);
      final values = await _coerce(
        'purchase_records',
        payload.fields,
        assigned,
        _noBlob,
      );
      if (values.isNotEmpty) {
        await tx.updateRow('purchase_records', recordId, values);
      }
    }
    await _applyChildTable(
      tx,
      'purchase_items',
      payload.children['purchase_items'] ?? const [],
      assigned,
      changes,
      idMap,
      parentColumn: 'purchase_record_id',
      parentId: recordId,
      payload: payload,
    );
    final items = await _childrenOf(
      tx,
      'purchase_items',
      'purchase_record_id',
      recordId,
    );
    var quantity = 0;
    var amount = ScaledDecimal(BigInt.zero, 2);
    for (final item in items) {
      final rawQuantity = item['quantity'];
      if (rawQuantity == null) {
        throw SyncProtocolException('validation', '新采购明细数量不能为空');
      }
      if (rawQuantity is! int) {
        throw SyncProtocolException('validation', '采购数量不是整数');
      }
      quantity += rawQuantity;
      final price = item['total_price'];
      if (price is! String) {
        throw SyncProtocolException('validation', '采购金额缺失');
      }
      amount += ScaledDecimal.parse(price, scale: 2);
    }
    await tx.updateRow('purchase_records', recordId, {
      'total_quantity': quantity,
      'total_amount': amount.canonical,
    });
    changes.add(
      RowChange(table: 'purchase_records', id: recordId, deleted: false),
    );
    return ApplyResult(changes: changes, idMap: idMap);
  }

  Future<ApplyResult> _deleteAggregate(
    PrimaryTransaction tx,
    SyncCommand command, {
    required String parentTable,
    required String childTable,
    required String childColumn,
    required Map<String, int> assigned,
    required List<RowChange> changes,
  }) async {
    final id = _requireExisting(command.payload.rootRef, assigned);
    await _expectRow(tx, parentTable, id, command.payload);
    final children = await _childrenOf(tx, childTable, childColumn, id);
    _requireMembers(command.payload, childTable, children, assigned);
    for (final child in children) {
      final childId = child['id'] as int;
      await tx.deleteRow(childTable, childId);
      changes.add(RowChange(table: childTable, id: childId, deleted: true));
    }
    await tx.deleteRow(parentTable, id);
    changes.add(RowChange(table: parentTable, id: id, deleted: true));
    return ApplyResult(changes: changes, idMap: const []);
  }

  Future<ApplyResult> _cleanupItem(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
  ) async {
    final purchase =
        command.commandType == CommandType.purchaseDeleteItemAndCleanup;
    final parentTable = purchase ? 'purchase_records' : 'financial_records';
    final childTable = purchase ? 'purchase_items' : 'financial_items';
    final parentColumn =
        purchase ? 'purchase_record_id' : 'financial_record_id';
    final recordId = _requireExisting(command.payload.rootRef, assigned);
    await _expectRow(tx, parentTable, recordId, command.payload);
    final current = await _childrenOf(tx, childTable, parentColumn, recordId);
    _requireMembers(command.payload, childTable, current, assigned);
    final targets = command.payload.children[childTable] ?? const [];
    if (targets.length != 1 ||
        targets.single.mutationKind != MutationKind.delete) {
      throw SyncProtocolException('validation', '清空入口一次只删除一条已确认明细');
    }
    final itemId = _requireExisting(targets.single.ref, assigned);
    if (!current.any((row) => row['id'] == itemId)) {
      throw SyncProtocolException('validation', '待删除明细不属于当前主记录');
    }
    await tx.deleteRow(childTable, itemId);
    changes.add(RowChange(table: childTable, id: itemId, deleted: true));
    final left = await _childrenOf(tx, childTable, parentColumn, recordId);
    if (left.isEmpty) {
      await tx.deleteRow(parentTable, recordId);
      changes.add(RowChange(table: parentTable, id: recordId, deleted: true));
    } else {
      var quantity = 0;
      var amount = ScaledDecimal(BigInt.zero, 2);
      for (final item in left) {
        final raw = item['quantity'];
        if (raw is! int) {
          throw SyncProtocolException('validation', '剩余明细数量无效');
        }
        quantity += raw;
        if (purchase) {
          final price = item['total_price'];
          if (price is! String) {
            throw SyncProtocolException('validation', '采购金额缺失');
          }
          amount += ScaledDecimal.parse(price, scale: 2);
        }
      }
      await tx.updateRow(parentTable, recordId, {
        'total_quantity': quantity,
        if (purchase) 'total_amount': amount.canonical,
      });
      changes.add(RowChange(table: parentTable, id: recordId, deleted: false));
    }
    return ApplyResult(changes: changes, idMap: const []);
  }

  Future<ApplyResult> _deletePatient(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
  ) async {
    final patientId = _requireExisting(command.payload.rootRef, assigned);
    await _expectRow(tx, 'patients', patientId, command.payload);
    final materials = await _childrenOf(
      tx,
      'patient_materials',
      'patient_id',
      patientId,
    );
    final images = <Map<String, Object?>>[];
    for (final material in materials) {
      images.addAll(
        await _childrenOf(
          tx,
          'material_images',
          'material_id',
          material['id'] as int,
        ),
      );
    }
    final records = await _childrenOf(
      tx,
      'financial_records',
      'patient_id',
      patientId,
    );
    final items = <Map<String, Object?>>[];
    for (final record in records) {
      items.addAll(
        await _childrenOf(
          tx,
          'financial_items',
          'financial_record_id',
          record['id'] as int,
        ),
      );
    }
    final appointments = await _childrenOf(
      tx,
      'appointments',
      'patient_id',
      patientId,
    );
    final medical = await _childrenOf(
      tx,
      'patient_medical_records',
      'patient_id',
      patientId,
    );
    final actual = <String>{
      for (final row in images) 'material_images:${row['id']}',
      for (final row in materials) 'patient_materials:${row['id']}',
      for (final row in items) 'financial_items:${row['id']}',
      for (final row in records) 'financial_records:${row['id']}',
      for (final row in appointments) 'appointments:${row['id']}',
      for (final row in medical) 'patient_medical_records:${row['id']}',
    };
    final expected = _memberKeys(command.payload, assigned);
    if (expected.length != actual.length || !expected.containsAll(actual)) {
      throw SyncProtocolException('version_conflict', '患者关联成员已变化');
    }
    for (final row in images) {
      await _deleteMarked(tx, 'material_images', row['id'] as int, changes);
    }
    for (final row in materials) {
      await _deleteMarked(tx, 'patient_materials', row['id'] as int, changes);
    }
    for (final row in items) {
      await _deleteMarked(tx, 'financial_items', row['id'] as int, changes);
    }
    for (final row in records) {
      await _deleteMarked(tx, 'financial_records', row['id'] as int, changes);
    }
    for (final row in appointments) {
      await _deleteMarked(tx, 'appointments', row['id'] as int, changes);
    }
    for (final row in medical) {
      await _deleteMarked(
        tx,
        'patient_medical_records',
        row['id'] as int,
        changes,
      );
    }
    await _deleteMarked(tx, 'patients', patientId, changes);
    return ApplyResult(changes: changes, idMap: const []);
  }

  Future<ApplyResult> _deleteTemplate(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
  ) async {
    final id = _requireExisting(command.payload.rootRef, assigned);
    final row = await _expectRow(
      tx,
      'medical_record_templates',
      id,
      command.payload,
    );
    final category = row['category'];
    final name = row['name'];
    final parent = row['parent_name'];
    if (category is! String || name is! String) {
      throw SyncProtocolException('validation', '分类名称无效');
    }
    if (templateParentNameMeansRoot(parent is String ? parent : null)) {
      _rejectAmbiguousParent(
        await tx.listRows('medical_record_templates'),
        category,
        name,
        id,
      );
      final children = _templateChildren(
        await tx.listRows('medical_record_templates'),
        category,
        name,
      );
      _requireMembers(
        command.payload,
        'medical_record_templates',
        children,
        assigned,
      );
      for (final child in children) {
        await _deleteMarked(
          tx,
          'medical_record_templates',
          child['id'] as int,
          changes,
        );
      }
    }
    await _deleteMarked(tx, 'medical_record_templates', id, changes);
    return ApplyResult(changes: changes, idMap: const []);
  }

  Future<ApplyResult> _saveTemplate(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
  ) async {
    final payload = command.payload;
    if (payload.mutationKind == MutationKind.create) {
      return _simple(tx, command, assigned, changes, <IdMapping>[], _noBlob);
    }
    final id = _requireExisting(payload.rootRef, assigned);
    final row = await _expectRow(tx, 'medical_record_templates', id, payload);
    if (payload.fields.containsKey('category') &&
        payload.fields['category'] != row['category']) {
      throw SyncProtocolException('validation', '此版本不允许在普通编辑中改分类');
    }
    final nextName = payload.fields['name'];
    final parent = row['parent_name'];
    final isParent = templateParentNameMeansRoot(
      parent is String ? parent : null,
    );
    if (isParent && nextName is String && nextName != row['name']) {
      final category = row['category'] as String;
      final currentName = row['name'] as String;
      _rejectAmbiguousParent(
        await tx.listRows('medical_record_templates'),
        category,
        currentName,
        id,
      );
      _rejectNameCollision(
        await tx.listRows('medical_record_templates'),
        category,
        nextName,
        id,
      );
      final children = _templateChildren(
        await tx.listRows('medical_record_templates'),
        category,
        currentName,
      );
      _requireMembers(payload, 'medical_record_templates', children, assigned);
      await tx.updateRow('medical_record_templates', id, {'name': nextName});
      changes.add(
        RowChange(table: 'medical_record_templates', id: id, deleted: false),
      );
      for (final child in children) {
        final childId = child['id'] as int;
        await tx.updateRow('medical_record_templates', childId, {
          'parent_name': nextName,
        });
        changes.add(
          RowChange(
            table: 'medical_record_templates',
            id: childId,
            deleted: false,
          ),
        );
      }
      return ApplyResult(changes: changes, idMap: const []);
    }
    return _simple(tx, command, assigned, changes, <IdMapping>[], _noBlob);
  }

  Future<ApplyResult> _upgradePassword(
    PrimaryTransaction tx,
    SyncCommand command,
    List<RowChange> changes,
  ) async {
    final ref = RowRef.parse(command.payload.rootRef);
    final row = await tx.readRow('users', ref.id);
    if (row == null) {
      throw SyncProtocolException('validation', '升级目标用户不存在');
    }
    final password = command.payload.fields['password'];
    if (command.payload.fields.length != 1 || password is! String) {
      throw SyncProtocolException('validation', '密码升级只能更新密码哈希');
    }
    if (!password.startsWith('pbkdf2_sha256\$')) {
      throw SyncProtocolException('validation', '密码哈希格式无效');
    }
    final affected = await tx.updateRow('users', ref.id, {
      'password': password,
    });
    if (affected != 1) {
      throw SyncProtocolException('validation', '密码升级没有写到用户');
    }
    changes.add(RowChange(table: 'users', id: ref.id, deleted: false));
    return ApplyResult(changes: changes, idMap: const []);
  }

  Future<ApplyResult> _importTemplates(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap,
  ) async {
    final children =
        command.payload.children['clinical_text_templates'] ?? const [];
    final existing = await tx.listRows('clinical_text_templates');
    for (final child in children) {
      if (child.mutationKind != MutationKind.create) {
        throw SyncProtocolException('validation', '模板导入只允许新增');
      }
      final key = child.fields['legacy_source_key'];
      if (key is! String || key.length != 64) {
        throw SyncProtocolException('validation', '模板来源键无效');
      }
      Map<String, Object?>? found;
      for (final row in existing) {
        if (row['legacy_source_key'] == key) found = row;
      }
      if (found != null) {
        for (final field in [
          'template_type',
          'title',
          'content',
          'sort_order',
          'created_at',
          'updated_at',
        ]) {
          if (found[field] != child.fields[field]) {
            throw SyncProtocolException(
              'business_constraint',
              '同一来源键内容不同，已停止导入',
            );
          }
        }
        continue;
      }
      final id = await _insert(
        tx,
        'clinical_text_templates',
        child.fields,
        assigned,
        _noBlob,
      );
      _remember(child.ref, id, assigned, idMap);
      changes.add(
        RowChange(table: 'clinical_text_templates', id: id, deleted: false),
      );
      existing.add({'id': id, ...child.fields});
    }
    return ApplyResult(changes: changes, idMap: idMap);
  }

  Future<ApplyResult> _deleteMaterial(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
  ) async {
    final id = _requireExisting(command.payload.rootRef, assigned);
    await _expectRow(tx, 'materials', id, command.payload);
    await tx.deleteRow('materials', id);
    changes.add(RowChange(table: 'materials', id: id, deleted: true));
    return ApplyResult(changes: changes, idMap: const []);
  }

  Future<void> _applyChildren(
    PrimaryTransaction tx,
    SyncPayload payload,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap,
    BlobLookup readBlob,
  ) async {
    for (final entry in payload.children.entries) {
      await _applyChildTable(
        tx,
        entry.key,
        entry.value,
        assigned,
        changes,
        idMap,
        readBlob: readBlob,
        payload: payload,
      );
    }
  }

  Future<void> _applyChildTable(
    PrimaryTransaction tx,
    String table,
    List<ChildMutation> children,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap, {
    String? parentColumn,
    int? parentId,
    BlobLookup? readBlob,
    SyncPayload? payload,
  }) async {
    final blobs = readBlob ?? _noBlob;
    for (final child in children) {
      final ref = RowRef.parse(child.ref);
      if (ref.table != table) {
        throw SyncProtocolException('validation', '子记录引用的表与命令不一致');
      }
      if (child.mutationKind == MutationKind.create) {
        final fields = Map<String, Object?>.from(child.fields);
        if (parentColumn != null) fields[parentColumn] = parentId;
        final id = await _insert(tx, table, fields, assigned, blobs);
        _remember(child.ref, id, assigned, idMap);
        changes.add(RowChange(table: table, id: id, deleted: false));
        continue;
      }
      if (payload != null && !payload.expectedRows.containsKey(child.ref)) {
        throw SyncProtocolException('validation', '子记录缺少编辑基准');
      }
      final id = _requireExisting(child.ref, assigned);
      final current = await tx.readRow(table, id);
      if (current == null) {
        throw SyncProtocolException('version_conflict', '子记录不存在');
      }
      if (parentColumn != null && current[parentColumn] != parentId) {
        throw SyncProtocolException('validation', '子记录不属于当前聚合');
      }
      if (child.mutationKind == MutationKind.delete) {
        await tx.deleteRow(table, id);
        changes.add(RowChange(table: table, id: id, deleted: true));
      } else {
        final values = await _coerce(table, child.fields, assigned, blobs);
        final affected = await tx.updateRow(table, id, values);
        if (affected != 1) {
          throw SyncProtocolException('validation', '子记录更新目标不存在');
        }
        changes.add(RowChange(table: table, id: id, deleted: false));
      }
    }
  }

  Future<int> _insert(
    PrimaryTransaction tx,
    String table,
    Map<String, Object?> fields,
    Map<String, int> assigned,
    BlobLookup readBlob,
  ) async {
    final values = await _coerce(table, fields, assigned, readBlob);
    values.remove('id');
    return tx.insertRow(table, values);
  }

  Future<Map<String, Object?>> _coerce(
    String tableName,
    Map<String, Object?> fields,
    Map<String, int> assigned,
    BlobLookup readBlob,
  ) async {
    final table = registry.require(tableName);
    final values = <String, Object?>{};
    for (final entry in fields.entries) {
      final column = table[entry.key];
      if (column == null || column.primaryKey) {
        throw SyncProtocolException(
          'validation',
          '$tableName.${entry.key} 不是可写列',
        );
      }
      values[entry.key] = await _coerceValue(
        column,
        entry.value,
        assigned,
        readBlob,
      );
    }
    return values;
  }

  Future<Object?> _coerceValue(
    SyncColumn column,
    Object? raw,
    Map<String, int> assigned,
    BlobLookup readBlob,
  ) async {
    if (column.isReference) {
      if (raw == null) {
        if (!column.nullable) {
          throw SyncProtocolException('validation', '${column.name} 不能为空引用');
        }
        return null;
      }
      if (raw is Map && raw['ref'] is String) {
        return _resolve(raw['ref'] as String, assigned);
      }
      if (raw is int) return raw;
      throw SyncProtocolException('validation', '${column.name} 必须是行引用');
    }
    if (raw == null) {
      if (!column.nullable) {
        throw SyncProtocolException('validation', '${column.name} 不能为空');
      }
      return null;
    }
    if (column.isDecimal) {
      if (raw is! String) {
        throw SyncProtocolException('validation', '${column.name} 必须是十进制字符串');
      }
      return ScaledDecimal.parse(raw, scale: column.scale ?? 2).canonical;
    }
    if (column.isBlob) {
      if (raw is! Map || raw['sha256'] is! String || raw['length'] is! int) {
        throw SyncProtocolException('validation', '${column.name} 必须是二进制引用');
      }
      final bytes = await readBlob(
        raw['sha256'] as String,
        raw['length'] as int,
      );
      if (bytes == null || bytes.length != raw['length']) {
        throw SyncProtocolException('validation', '${column.name} 二进制缺失或长度不符');
      }
      if (sha256Hex(bytes) != raw['sha256']) {
        throw SyncProtocolException('validation', '${column.name} 二进制哈希不符');
      }
      return bytes;
    }
    return raw;
  }

  int _resolve(String ref, Map<String, int> assigned) {
    final parsed = RowRef.parse(ref);
    if (parsed.server) return parsed.id;
    final mapped = assigned[ref];
    if (mapped == null) {
      throw SyncProtocolException('dependency_blocked', '本地引用尚未映射');
    }
    return mapped;
  }

  int _requireExisting(String ref, Map<String, int> assigned) {
    if (ref.isEmpty) {
      throw SyncProtocolException('validation', '缺少目标行引用');
    }
    return _resolve(ref, assigned);
  }

  Future<Map<String, Object?>> _expectRow(
    PrimaryTransaction tx,
    String table,
    int id,
    SyncPayload payload,
  ) async {
    final row = await tx.readRow(table, id);
    if (row == null) {
      throw SyncProtocolException('version_conflict', '目标行已不存在');
    }
    final ref = payload.rootRef;
    if (payload.mutationKind != MutationKind.create &&
        (ref.isEmpty || !payload.expectedRows.containsKey(ref))) {
      throw SyncProtocolException('validation', '更新或删除缺少根行基准');
    }
    return row;
  }

  Future<ApplyResult> _savePatientMaterial(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
    List<IdMapping> idMap,
    BlobLookup readBlob,
  ) async {
    _rejectUnexpectedChildren(command);
    final payload = command.payload;
    late int materialId;
    if (payload.mutationKind == MutationKind.create) {
      materialId = await _insert(
        tx,
        'patient_materials',
        payload.fields,
        assigned,
        readBlob,
      );
      _remember(payload.rootRef, materialId, assigned, idMap);
    } else {
      materialId = _requireExisting(payload.rootRef, assigned);
      await _expectRow(tx, 'patient_materials', materialId, payload);
      final values = await _coerce(
        'patient_materials',
        payload.fields,
        assigned,
        readBlob,
      );
      if (values.isNotEmpty) {
        final affected = await tx.updateRow(
          'patient_materials',
          materialId,
          values,
        );
        if (affected != 1) {
          throw SyncProtocolException('validation', '患者材料组不存在');
        }
      }
    }
    await _applyChildTable(
      tx,
      'material_images',
      payload.children['material_images'] ?? const [],
      assigned,
      changes,
      idMap,
      parentColumn: 'material_id',
      parentId: materialId,
      readBlob: readBlob,
      payload: payload,
    );
    changes.add(
      RowChange(table: 'patient_materials', id: materialId, deleted: false),
    );
    return ApplyResult(changes: changes, idMap: idMap);
  }

  Future<ApplyResult> _deletePatientMaterial(
    PrimaryTransaction tx,
    SyncCommand command,
    Map<String, int> assigned,
    List<RowChange> changes,
  ) async {
    final id = _requireExisting(command.payload.rootRef, assigned);
    await _expectRow(tx, 'patient_materials', id, command.payload);
    final images = await _childrenOf(tx, 'material_images', 'material_id', id);
    _requireMembers(command.payload, 'material_images', images, assigned);
    for (final image in images) {
      await _deleteMarked(tx, 'material_images', image['id'] as int, changes);
    }
    await _deleteMarked(tx, 'patient_materials', id, changes);
    return ApplyResult(changes: changes, idMap: const []);
  }

  void _remember(
    String ref,
    int serverId,
    Map<String, int> assigned,
    List<IdMapping> idMap,
  ) {
    if (ref.isEmpty) return;
    assigned[ref] = serverId;
    if (ref.startsWith('local:')) {
      idMap.add(IdMapping(localRef: ref, serverId: serverId));
    }
  }

  Future<List<Map<String, Object?>>> _childrenOf(
    PrimaryTransaction tx,
    String table,
    String column,
    int parentId,
  ) async {
    final rows = await tx.listRows(table);
    return [
      for (final row in rows)
        if (row[column] == parentId) row,
    ];
  }

  void _requireMembers(
    SyncPayload payload,
    String table,
    List<Map<String, Object?>> rows,
    Map<String, int> assigned,
  ) {
    final actual = {for (final row in rows) '$table:${row['id']}'};
    final expected =
        _memberKeys(
          payload,
          assigned,
        ).where((key) => key.startsWith('$table:')).toSet();
    if (expected.length != actual.length || !expected.containsAll(actual)) {
      throw SyncProtocolException('version_conflict', '关联成员与确认集合不一致');
    }
  }

  Set<String> _memberKeys(SyncPayload payload, Map<String, int> assigned) {
    final keys = <String>{};
    for (final member in payload.expectedMembers) {
      final id = _resolve(member, assigned);
      final ref = RowRef.parse(member);
      keys.add('${ref.table}:$id');
    }
    return keys;
  }

  Future<void> _deleteMarked(
    PrimaryTransaction tx,
    String table,
    int id,
    List<RowChange> changes,
  ) async {
    await tx.deleteRow(table, id);
    changes.add(RowChange(table: table, id: id, deleted: true));
  }

  List<Map<String, Object?>> _templateChildren(
    List<Map<String, Object?>> rows,
    String category,
    String parentName,
  ) {
    return [
      for (final row in rows)
        if (row['category'] == category && row['parent_name'] == parentName)
          row,
    ];
  }

  void _rejectAmbiguousParent(
    List<Map<String, Object?>> rows,
    String category,
    String name,
    int selfId,
  ) {
    final matches = [
      for (final row in rows)
        if (row['category'] == category &&
            row['name'] == name &&
            templateParentNameMeansRoot(
              row['parent_name'] is String
                  ? row['parent_name'] as String
                  : null,
            ) &&
            row['id'] != selfId)
          row,
    ];
    if (matches.isNotEmpty) {
      throw SyncProtocolException('business_constraint', '同类别父名称不唯一');
    }
  }

  void _rejectNameCollision(
    List<Map<String, Object?>> rows,
    String category,
    String name,
    int selfId,
  ) {
    for (final row in rows) {
      if (row['id'] == selfId) continue;
      if (row['category'] == category &&
          row['name'] == name &&
          templateParentNameMeansRoot(
            row['parent_name'] is String ? row['parent_name'] as String : null,
          )) {
        throw SyncProtocolException('business_constraint', '更名将与同类别父项重名');
      }
    }
  }
}

Future<Uint8List?> _noBlob(String sha256, int length) async => null;
