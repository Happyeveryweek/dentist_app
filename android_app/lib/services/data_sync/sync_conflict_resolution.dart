part of 'patient_sync_session.dart';

/// 冲突（被主库拒绝而搁置）的本地任务，供同步页「冲突待处理」显示。两端共用，Windows 为准。
class SyncConflictItem {
  SyncConflictItem({
    required this.operationId,
    required this.localSeq,
    required this.table,
    required this.recordId,
    required this.title,
    required this.reason,
    required this.detectedAt,
    required this.differences,
    required this.waiting,
    required this.remoteMissing,
  });

  final String operationId;
  final int localSeq;
  final String table;
  final int recordId;

  /// 例如「患者 张三」「预约 2026-10-25 09:00」。
  final String title;

  /// 中文原因，说明本机待上传修改与主库状态之间的差异。
  final String reason;
  final String? detectedAt;

  /// 字段对比（只列本机修改过的字段）。
  final List<SyncConflictField> differences;

  /// 同一行上排在它后面、正在等待的本机修改条数。
  final int waiting;

  /// 主库已删除该记录：只能「用主库的」。
  final bool remoteMissing;

  String get tableLabel => syncTableLabel(table);
}

class SyncConflictField {
  SyncConflictField(this.column, this.label, this.master, this.local);

  final String column;
  final String label;
  final String master;
  final String local;

  bool get differs => master != local;
}

const _syncTableLabels = <String, String>{
  'patients': '患者',
  'appointments': '预约',
  'financial_records': '收费',
  'financial_items': '收费项目',
  'patient_materials': '图片分组',
  'material_images': '图片',
  'patient_medical_records': '病历',
  'purchase_records': '采购',
  'purchase_items': '采购项目',
  'materials': '材料',
  'medical_record_templates': '病历模板',
  'clinical_text_templates': '常用语',
  'users': '用户',
  'ai_provider_settings': 'AI 设置',
};

String syncTableLabel(String table) => _syncTableLabels[table] ?? table;

const _syncFieldLabels = <String, String>{
  'name': '姓名',
  'medical_record_number': '病历号',
  'age': '年龄',
  'gender': '性别',
  'phone': '电话',
  'identification_number': '证件号',
  'doctor': '医生',
  'address': '地址',
  'first_visit_date': '初诊日期',
  'dental_condition': '牙位情况',
  'treatment_items': '治疗项目',
  'total_cost': '总费用',
  'medical_history': '病史',
  'patient_id': '患者',
  'appointment_date': '预约日期',
  'appointment_time': '预约时间',
  'status': '状态',
  'treatment_type': '治疗类型',
  'notes': '备注',
  'cost': '费用',
  'description': '说明',
  'total_quantity': '总数量',
  'total_amount': '总金额',
  'supplier': '供应商',
  'purchase_date': '采购日期',
  'item_name': '项目',
  'item_price': '单价',
  'unit_price': '单价',
  'quantity': '数量',
  'total_price': '金额',
  'charge_date': '收费日期',
  'processing_fee': '加工费',
  'payment_method': '支付方式',
  'record_number': '病历编号',
  'record_date': '就诊日期',
  'chief_complaint': '主诉',
  'present_illness': '现病史',
  'past_medical_history': '既往史',
  'past_dental_history': '口腔既往史',
  'allergy_history': '过敏史',
  'oral_examination': '口腔检查',
  'diagnosis': '诊断',
  'treatment_plan': '治疗计划',
  'doctor_name': '医生',
  'material_name': '材料名称',
  'material_code': '材料编号',
  'material_type': '类型',
  'specification': '规格',
  'unit': '单位',
  'default_price': '默认价格',
  'stock_quantity': '库存',
  'min_stock': '最低库存',
  'title': '标题',
  'content': '内容',
  'category': '分类',
  'original_name': '文件名',
  'username': '用户名',
  'email': '邮箱',
  'role': '角色',
};

const _hiddenConflictFields = <String>{
  'id',
  'created_at',
  'updated_at',
  'name_pinyin',
  'name_initials',
  'address_pinyin',
  'password',
  'key_ciphertext',
  'key_nonce',
};

String syncFieldLabel(String column) => _syncFieldLabels[column] ?? column;

String _conflictReason(String code, String message) {
  switch (code) {
    case 'version_conflict':
      return '本机待上传修改的编辑基准，与 MySQL 主库当前的记录版本或关联明细不一致，已暂停提交这次修改。'
          '${message.isEmpty ? '' : '检测详情：$message。'}';
    case 'permission_denied':
      return '本机保留了待上传修改，但 MySQL 主库拒绝当前账号提交；请核对账号角色、模块权限和记录所属医生。';
    case 'validation':
      return '本机待上传修改未通过 MySQL 主库的数据校验，尚未写入主库。'
          '${message.isEmpty ? '请核对必填字段和关联记录。' : '检测详情：$message。'}';
    case 'schema_mismatch':
      return '本机同步协议或字段结构，与 MySQL 主库要求不一致。'
          '${message.isEmpty ? '请检查主库结构检测结果。' : '检测详情：$message。'}';
    default:
      return message.isEmpty ? '主库未接受这项修改' : message;
  }
}

String _plainValue(Object? value) {
  if (value == null) return '（空）';
  if (value is Map && value['ref'] is String) return '（本机新建）';
  if (value is List<int>) return '（图片）';
  final text = '$value'.trim();
  return text.isEmpty ? '（空）' : text;
}

/// 一个任务涉及的行。own：根行和子行（「同一行」）；refs：字段里引用的行。
class _TaskRows {
  _TaskRows(this.own, this.refs);
  final Set<String> own;
  final Set<String> refs;
  Set<String> get all => {...own, ...refs};
}

extension PatientSyncConflicts on PatientSyncSession {
  static const parkedWhere =
      "(status = 'blocked' OR (status = 'rejected' AND local_applied = 1))";

  Future<String> _rowKey(String wire) async {
    final ref = RowRef.parse(wire);
    return '${ref.table}:${await _resolveId(ref.table, ref.id)}';
  }

  Future<_TaskRows> _taskRows(Map<String, Object?> task) async {
    final own = <String>{};
    final refs = <String>{};
    final raw = task['payload_json'];
    if (raw is! String) return _TaskRows(own, refs);
    final decoded = jsonDecode(raw);
    final body = decoded is Map ? decoded['payload'] : null;
    if (body is! Map) return _TaskRows(own, refs);
    Future<void> scanFields(Object? fields) async {
      if (fields is! Map) return;
      for (final value in fields.values) {
        if (value is Map && value['ref'] is String) {
          refs.add(await _rowKey(value['ref'] as String));
        }
      }
    }

    final root = body['root_ref'];
    if (root is String && root.isNotEmpty) own.add(await _rowKey(root));
    await scanFields(body['fields']);
    final children = body['children'];
    if (children is Map) {
      for (final list in children.values) {
        if (list is! List) continue;
        for (final child in list) {
          if (child is! Map) continue;
          if (child['ref'] is String) {
            own.add(await _rowKey(child['ref'] as String));
          }
          await scanFields(child['fields']);
        }
      }
    }
    refs.removeAll(own);
    return _TaskRows(own, refs);
  }

  /// 仍有本机未确认修改（冲突或等待中）的行；增量拉取不覆盖这些行的本机内容。
  Future<Set<String>> heldRowKeys() async {
    final held = <String>{};
    for (final task in await cache.query(
      'app_local_outbox',
      where: activeOutboxWhere,
      orderBy: 'local_seq',
    )) {
      held.addAll((await _taskRows(task)).own);
    }
    return held;
  }

  Future<int> openConflictCount() async {
    final rows = await cache.rawQuery(
      'SELECT COUNT(*) AS n FROM app_local_outbox WHERE $parkedWhere',
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  /// 按本机顺序回放：冲突任务搁置，与它同一行（或引用它新建的行）的后续任务等待，
  /// 其他任务照常提交。返回本轮新搁置的条数。
  Future<int> _replayParking(List<Map<String, Object?>> tasks) async {
    final held = <String>{};
    for (final parked in await cache.query(
      'app_local_outbox',
      where: parkedWhere,
    )) {
      held.addAll((await _taskRows(parked)).own);
    }
    var newlyParked = 0;
    for (final task in tasks) {
      final rows = await _taskRows(task);
      if (rows.all.any(held.contains)) {
        held.addAll(rows.own);
        continue;
      }
      try {
        await _replay(task);
        if (await _receiptStillPending(task['operation_id'] as String)) {
          return newlyParked;
        }
      } on SyncProtocolException catch (error) {
        if (isSyncConnectionFailure(error)) rethrow;
        await _keepConflict(task, error);
        held.addAll(rows.own);
        newlyParked++;
      }
    }
    return newlyParked;
  }

  Future<List<Map<String, Object?>>> _followers(
    Map<String, Object?> task, {
    required bool forDiscard,
  }) async {
    final seq = task['local_seq'] as int;
    final keys = {...(await _taskRows(task)).own};
    final result = <Map<String, Object?>>[];
    for (final next in await cache.query(
      'app_local_outbox',
      where: '$activeOutboxWhere AND local_seq > ?',
      whereArgs: [seq],
      orderBy: 'local_seq',
    )) {
      final rows = await _taskRows(next);
      final sameRow = rows.own.any(keys.contains);
      // 丢弃时，只连带引用了「本机新建且被丢弃」行的任务（负 ID）。
      final dependent = rows.refs.any(
        (key) =>
            keys.contains(key) &&
            (forDiscard ? int.parse(key.split(':').last) <= 0 : true),
      );
      if (sameRow || dependent) {
        result.add(next);
        keys.addAll(rows.own);
      }
    }
    return result;
  }

  Future<List<SyncConflictItem>> listOpenConflicts() async {
    final tasks = await cache.query(
      'app_local_outbox',
      where: parkedWhere,
      orderBy: 'local_seq',
    );
    final items = <SyncConflictItem>[];
    for (final task in tasks) {
      final operationId = task['operation_id'] as String;
      final conflicts = await cache.query(
        'app_local_conflicts',
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      final conflict = conflicts.isEmpty ? null : conflicts.single;
      final raw = jsonDecode(task['payload_json'] as String) as Map;
      final body = raw['payload'] as Map;
      final root = RowRef.parse(body['root_ref'] as String);
      final id = await _resolveId(root.table, root.id);
      Map<String, Object?> remote = const {};
      final remoteText = conflict?['remote_json'];
      if (remoteText is String) {
        final decoded = jsonDecode(remoteText);
        if (decoded is Map && !decoded.containsKey('message')) {
          remote = Map<String, Object?>.from(decoded);
        }
      }
      final local = Map<String, Object?>.from(
        body['fields'] is Map ? body['fields'] as Map : const {},
      );
      final localRow = await _readLocal(id, table: root.table) ?? const {};
      final differences = <SyncConflictField>[
        for (final entry in local.entries)
          if (!_hiddenConflictFields.contains(entry.key) &&
              entry.value is! List<int>)
            SyncConflictField(
              entry.key,
              syncFieldLabel(entry.key),
              _plainValue(remote[entry.key]),
              _plainValue(entry.value),
            ),
      ];
      final code =
          (task['error_code'] as String?) ??
          (conflict?['error_code'] as String?) ??
          '';
      final message =
          remoteText is String && remote.isEmpty
              ? ((jsonDecode(remoteText) as Map)['message']?.toString() ?? '')
              : '';
      final display = {...localRow, ...remote, ...local};
      items.add(
        SyncConflictItem(
          operationId: operationId,
          localSeq: task['local_seq'] as int,
          table: root.table,
          recordId: id,
          title:
              _titleOf(root.table, display).isEmpty
                  ? syncTableLabel(root.table)
                  : '${syncTableLabel(root.table)}「${_titleOf(root.table, display)}」',
          reason:
              '${_conflictReason(code, message)}\n'
              '本次修改的主记录：${syncTableLabel(root.table)}（${root.table}），ID $id。\n'
              '${id <= 0
                  ? '本机：新建记录尚未取得主库 ID。'
                  : remote.isEmpty
                  ? '冲突检测时：未取得这条主记录的 MySQL 业务行，不能仅凭此判断它已被删除；需核对同步版本记录和关联记录。'
                  : '冲突检测时：MySQL 业务行存在；本机待上传修改也已保留，下方对比两者的字段值。'}',
          detectedAt: conflict?['detected_at'] as String?,
          differences: differences,
          waiting: (await _followers(task, forDiscard: false)).length,
          remoteMissing: id <= 0 || remote.isEmpty,
        ),
      );
    }
    return items;
  }

  String _titleOf(String table, Map<String, Object?> row) {
    String text(String key) => row[key] == null ? '' : '${row[key]}'.trim();
    switch (table) {
      case 'patients':
        return text('name');
      case 'appointments':
        return '${text('appointment_date').split(' ').first} ${text('appointment_time')}'
            .trim();
      case 'patient_materials':
        return text('description');
      case 'materials':
        return text('material_name');
      default:
        return row['id'] is int && (row['id'] as int) > 0
            ? '#${row['id']}'
            : '';
    }
  }

  /// 「用主库的」：放弃该任务及同一行上排在后面的全部本机修改，本机改用主库数据。
  Future<SyncRunResult> resolveUseMaster(String operationId) =>
      SyncRuntime.instance.enqueue(() async {
        final task = await _parkedTask(operationId);
        final followers = await _followers(task, forDiscard: true);
        final discarded = [task, ...followers];
        final keys = <String>{};
        for (final item in discarded) {
          keys.addAll((await _taskRows(item)).own);
        }
        final master = await store.readCommitted((tx) async {
          final rows = <String, (Map<String, Object?>?, int?)>{};
          for (final key in keys) {
            final table = key.substring(0, key.lastIndexOf(':'));
            final id = int.parse(key.substring(key.lastIndexOf(':') + 1));
            if (id <= 0) {
              rows[key] = (null, null);
              continue;
            }
            rows[key] = (
              await tx.readRow(table, id),
              await tx.readRevision(table, id),
            );
          }
          return rows;
        });
        final ordered =
            keys.toList()..sort(
              (a, b) => _orderOf(
                a.substring(0, a.lastIndexOf(':')),
              ).compareTo(_orderOf(b.substring(0, b.lastIndexOf(':')))),
            );
        await cache.transaction((txn) async {
          await txn.execute('PRAGMA defer_foreign_keys = ON');
          for (final item in discarded) {
            await txn.update(
              'app_local_outbox',
              {'status': 'cancelled', 'error_code': 'use_master'},
              where: 'operation_id = ?',
              whereArgs: [item['operation_id']],
            );
            await txn.update(
              'app_local_conflicts',
              {'resolution': 'use_master'},
              where: 'operation_id = ? AND resolution IS NULL',
              whereArgs: [item['operation_id']],
            );
          }
          // 删除先子后父，写入先父后子。
          for (final key in ordered.reversed) {
            final (row, revision) = master[key]!;
            if (row != null) continue;
            final table = key.substring(0, key.lastIndexOf(':'));
            final id = int.parse(key.substring(key.lastIndexOf(':') + 1));
            await txn.delete(table, where: 'id = ?', whereArgs: [id]);
            if (revision != null) {
              await _writeLocalState(txn, table, id, revision, true);
            }
          }
          for (final key in ordered) {
            final (row, revision) = master[key]!;
            if (row == null || revision == null) continue;
            final table = key.substring(0, key.lastIndexOf(':'));
            await txn.insert(
              table,
              _sqliteRow(row),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            await _writeLocalState(
              txn,
              table,
              row['id'] as int,
              revision,
              false,
            );
          }
        });
        baselines.clear();
        blockedMessage = null;
        _notifyStateChanged();
        return _continueAfterResolution('已改用主库数据，放弃本机修改 ${discarded.length} 条');
      });

  /// 「用本机的」：以主库当前版本为基准重新提交本机修改（覆盖主库），并放行后续等待任务。
  Future<SyncRunResult> resolveUseLocal(
    String operationId,
  ) => SyncRuntime.instance.enqueue(() async {
    final task = await _parkedTask(operationId);
    final raw = Map<String, Object?>.from(
      jsonDecode(task['payload_json'] as String) as Map,
    );
    final body = Map<String, Object?>.from(raw['payload'] as Map);
    final root = RowRef.parse(body['root_ref'] as String);
    final rootId = await _resolveId(root.table, root.id);
    final expected = [
      for (final item in (body['expected_rows'] as List? ?? const []))
        Map<String, Object?>.from(item as Map),
    ];
    final rebased = await store.readCommitted((tx) async {
      for (final item in expected) {
        if (item['version'] is! int) continue;
        final ref = RowRef.parse(item['ref'] as String);
        final id = await _resolveId(ref.table, ref.id);
        if (id <= 0) continue;
        final revision = await tx.readRevision(ref.table, id);
        if (revision == null || await tx.readRow(ref.table, id) == null) {
          return null;
        }
        item['version'] = revision;
      }
      final members =
          (body['expected_members'] as List? ?? const [])
              .whereType<String>()
              .toList();
      if (members.isEmpty || rootId <= 0) return members;
      final tables = {for (final m in members) RowRef.parse(m).table};
      final current = <String>[];
      for (final table in tables) {
        final defined = registry.require(table);
        final fk =
            defined.foreignKeys
                .where((f) => f.refTable == root.table && f.columns.length == 1)
                .map((f) => f.columns.single)
                .firstOrNull;
        if (fk == null) {
          current.addAll(members.where((m) => RowRef.parse(m).table == table));
          continue;
        }
        final blobs = {
          for (final c in defined.columns)
            if (c.isBlob) c.name,
        };
        for (final row in await tx.listRowsExcluding(table, blobs)) {
          if (row[fk] == rootId) current.add(_ref(table, row['id'] as int));
        }
      }
      return current;
    });
    if (rebased == null) {
      return SyncRunResult(ok: false, message: '主库已删除这条记录，不能用本机的覆盖，请选择「用主库的」');
    }
    body['expected_rows'] = expected;
    body['expected_members'] = rebased;
    raw['payload'] = body;
    await cache.transaction((txn) async {
      await txn.update(
        'app_local_outbox',
        {
          'status': 'pending',
          'error_code': null,
          'payload_json': jsonEncode(raw),
        },
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      await txn.update(
        'app_local_conflicts',
        {'resolution': 'use_local'},
        where: 'operation_id = ? AND resolution IS NULL',
        whereArgs: [operationId],
      );
    });
    blockedMessage = null;
    _notifyStateChanged();
    return _continueAfterResolution('已用本机数据覆盖主库');
  });

  Future<Map<String, Object?>> _parkedTask(String operationId) async {
    final rows = await cache.query(
      'app_local_outbox',
      where: 'operation_id = ? AND $parkedWhere',
      whereArgs: [operationId],
    );
    if (rows.length != 1) {
      throw SyncProtocolException('not_ready', '这条冲突已处理或不存在');
    }
    return rows.single;
  }

  Future<SyncRunResult> _continueAfterResolution(String done) async {
    try {
      final result = await _synchronizeNow();
      final left = await openConflictCount();
      return SyncRunResult(
        ok: result.ok,
        message:
            left > 0
                ? '$done；还有 $left 条冲突待处理'
                : (result.ok ? '$done，同步完成' : '$done；${result.message}'),
        pulled: result.pulled,
      );
    } catch (error) {
      if (!isSyncConnectionFailure(error)) rethrow;
      markOffline('同步时连接断开，原任务已保留，将按所选周期重试');
      return SyncRunResult(ok: false, message: '$done；主库连接不可用，稍后自动回传');
    }
  }
}

/// 本地副本里原图的统计，用于同步页「本地副本」卡片。
class ReplicaImageStats {
  ReplicaImageStats(this.total, this.cached, this.cachedBytes);

  final int total;
  final int cached;
  final int cachedBytes;
}

extension PatientSyncReplicaImages on PatientSyncSession {
  Future<ReplicaImageStats> replicaImageStats() async {
    final rows = await cache.rawQuery(
      'SELECT COUNT(*) AS total, COUNT(image_data) AS cached, '
      'COALESCE(SUM(LENGTH(image_data)), 0) AS bytes FROM material_images',
    );
    final row = rows.single;
    return ReplicaImageStats(
      (row['total'] as int?) ?? 0,
      (row['cached'] as int?) ?? 0,
      (row['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  /// 释放本机原图空间：已在主库的原图清空（全屏查看时再联网取回），
  /// 本机新建未上传或仍有本机未确认修改的图片保留。返回释放的张数。
  Future<int>
  releaseCachedOriginals() => SyncRuntime.instance.enqueue(() async {
    final held = await heldRowKeys();
    final ids =
        [
          for (final row in await cache.rawQuery(
            'SELECT id FROM material_images WHERE id > 0 AND image_data IS NOT NULL',
          ))
            row['id'] as int,
        ].where((id) => !held.contains('material_images:$id')).toList();
    var released = 0;
    for (var i = 0; i < ids.length; i += 200) {
      final batch = ids.sublist(i, (i + 200).clamp(0, ids.length));
      released += await cache.rawUpdate(
        'UPDATE material_images SET image_data = NULL '
        'WHERE id IN (${List.filled(batch.length, '?').join(',')})',
        batch,
      );
    }
    if (released > 0) await cache.execute('VACUUM');
    return released;
  });
}

const _commandLabels = <String, String>{
  'patient': '患者',
  'appointment': '预约',
  'financial': '收费',
  'purchase': '采购',
  'material': '材料',
  'patient_material': '图片分组',
  'material_image': '图片',
  'medical_record': '病历',
  'record_template': '病历模板',
  'clinical_text_template': '常用语',
  'user': '用户',
  'initial_data_import': '初始数据导入',
  'ai_provider': 'AI 设置',
};

/// 「patient.save」→「患者 · 保存」。
String syncCommandLabel(Object? commandType) {
  final text = '${commandType ?? ''}';
  final parts = text.split('.');
  final module = _commandLabels[parts.first] ?? '记录';
  final action =
      parts.length < 2
          ? ''
          : const {
                'save': '保存',
                'delete': '删除',
                'create': '新建',
                'update': '修改',
              }[parts[1]] ??
              parts[1];
  return action.isEmpty ? module : '$module · $action';
}

String syncTaskStatusLabel(Object? status) => switch (status) {
  'pending' => '待上传',
  'sending' => '上传中',
  'prepared' => '待确认',
  'blocked' => '冲突待处理',
  'rejected' => '主库未接受',
  'acknowledged' => '已上传',
  'cancelled' => '已放弃',
  _ => '$status',
};

/// 队列任务的一行中文摘要：模块 · 动作 · 关键字段 · 状态 · 原因。
bool syncTaskHasCommittedReceipt(Map<String, Object?> task) {
  final raw = task['receipt_json'];
  if (raw is! String) return false;
  final receipt = jsonDecode(raw);
  return receipt is Map && receipt['outcome'] == 'committed';
}

String syncTaskResultLabel(Map<String, Object?> task) {
  if (syncTaskHasCommittedReceipt(task)) {
    return task['status'] == 'acknowledged' ? '主库已保存' : '主库已保存，本地副本待更新';
  }
  if (task['status'] == 'sending') return '结果待核实';
  if (task['status'] == 'prepared') return '尚未提交';
  if (task['status'] == 'pending') {
    final raw = task['payload_json'];
    final payload = raw is String ? jsonDecode(raw) : null;
    return payload is Map && payload['write_policy'] == _emergencyPolicy
        ? '应急离线待回传'
        : '原操作待核对';
  }
  return syncTaskStatusLabel(task['status']);
}

String syncTaskSummary(Map<String, Object?> task) {
  final parts = <String>[syncCommandLabel(task['command_type'])];
  final raw = task['payload_json'];
  if (raw is String) {
    try {
      final decoded = jsonDecode(raw);
      final body = decoded is Map ? decoded['payload'] : null;
      final fields =
          body is Map && body['fields'] is Map
              ? Map<String, Object?>.from(body['fields'] as Map)
              : const <String, Object?>{};
      final shown = [
        for (final entry in fields.entries)
          if (!_hiddenConflictFields.contains(entry.key) &&
              entry.value is! Map &&
              entry.value is! List)
            '${syncFieldLabel(entry.key)}：${_plainValue(entry.value)}',
      ];
      if (shown.isNotEmpty) parts.add(shown.take(3).join('，'));
    } catch (_) {}
  }
  parts.add(syncTaskResultLabel(task));
  final code = task['error_code'];
  if (code is String && code.isNotEmpty) parts.add(_conflictReason(code, ''));
  return parts.join(' · ');
}
