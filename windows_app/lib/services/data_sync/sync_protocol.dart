import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 协议版本。与方案 1.2 的目标版本一致，不允许用默认版本继续。
const protocolVersion = 1;
const schemaVersion = 1;
const migrationId = 'mysql_primary_sync_v1';
const maxCollectedReplicaBytes = 64 * 1024 * 1024;
const defaultReconnectIntervalSeconds = 30;
const reconnectIntervalSeconds = <int>{15, 30, 60};
const onlinePullInterval = Duration(seconds: 60);
const connectionProbeTimeout = Duration(seconds: 5);

const receiptOutcomes = <String>{'committed', 'cancelled'};
const activeOutboxWhere =
    "(status IN ('prepared','sending','pending','blocked') OR (status = 'rejected' AND local_applied = 1))";

const outboxStatuses = <String>{
  'prepared',
  'sending',
  'pending',
  'acknowledged',
  'blocked',
  'rejected',
  'cancelled',
};
const repairPhases = <String>{
  'fencing',
  'refreshing',
  'rebuilding',
  'completed',
};
const repairActions = <String>{'discard', 'reedit'};

enum SyncRuntimeState {
  needsConfiguration,
  initializing,
  mysqlOnline,
  sqliteFallback,
  reconnecting,
  syncing,
  syncBlocked,
  sqliteStandalone,
  replicaUnavailable,
}

enum MutationKind { create, update, delete }

enum CommandType {
  patientSave('patient.save', 'patients', false),
  patientDelete('patient.delete', 'patients', false),
  appointmentSave('appointment.save', 'appointments', false),
  appointmentDelete('appointment.delete', 'appointments', false),
  financialSave('financial.save', 'financial', false),
  financialDelete('financial.delete', 'financial', false),
  financialDeleteItemAndCleanup(
    'financial.delete_item_and_cleanup',
    'financial',
    false,
  ),
  purchaseSave('purchase.save', 'purchase', false),
  purchaseDelete('purchase.delete', 'purchase', false),
  purchaseDeleteItemAndCleanup(
      'purchase.delete_item_and_cleanup', 'purchase', false),
  materialSave('material.save', 'materials', false),
  materialDelete('material.delete', 'materials', false),
  patientMaterialSave('patient_material.save', 'patients', false),
  patientMaterialDelete('patient_material.delete', 'patients', false),
  materialImageSave('material_image.save', 'patients', false),
  materialImageDelete('material_image.delete', 'patients', false),
  medicalRecordSave('medical_record.save', 'medical_records', false),
  medicalRecordDelete('medical_record.delete', 'medical_records', false),
  recordTemplateSave('record_template.save', 'medical_records', true),
  recordTemplateDelete('record_template.delete', 'medical_records', true),
  clinicalTextTemplateSave(
    'clinical_text_template.save',
    'medical_records',
    false,
  ),
  clinicalTextTemplateDelete(
    'clinical_text_template.delete',
    'medical_records',
    false,
  ),
  userSave('user.save', 'users', true),
  userDelete('user.delete', 'users', true),
  userChangePassword('user.change_password', 'users', true),
  userAuthUpgrade('user.auth_upgrade', 'users', true),
  initialDataImport('initial_data.import', 'settings', true),
  patientsRefreshPinyin('patients.refresh_pinyin', 'patients', true),
  invalidRecordsCleanup('invalid_records.cleanup', 'financial', true),
  syncDeleteMissingIndexes('sync.delete_missing_indexes', 'settings', true),
  aiProviderSettingsSave('ai_provider_settings.save', 'dashboard', false);

  const CommandType(this.wireName, this.moduleId, this.onlineOnly);

  final String wireName;
  final String moduleId;
  final bool onlineOnly;

  static CommandType parse(String wireName) {
    for (final type in values) {
      if (type.wireName == wireName) return type;
    }
    throw SyncProtocolException(
      'protocol_error',
      '未知命令类型',
    );
  }

  String get rootTable {
    switch (this) {
      case patientSave:
      case patientDelete:
        return 'patients';
      case appointmentSave:
      case appointmentDelete:
        return 'appointments';
      case financialSave:
      case financialDelete:
      case financialDeleteItemAndCleanup:
        return 'financial_records';
      case purchaseSave:
      case purchaseDelete:
      case purchaseDeleteItemAndCleanup:
        return 'purchase_records';
      case materialSave:
      case materialDelete:
        return 'materials';
      case patientMaterialSave:
      case patientMaterialDelete:
        return 'patient_materials';
      case materialImageSave:
      case materialImageDelete:
        return 'material_images';
      case medicalRecordSave:
      case medicalRecordDelete:
        return 'patient_medical_records';
      case recordTemplateSave:
      case recordTemplateDelete:
        return 'medical_record_templates';
      case clinicalTextTemplateSave:
      case clinicalTextTemplateDelete:
        return 'clinical_text_templates';
      case userSave:
      case userDelete:
      case userChangePassword:
      case userAuthUpgrade:
        return 'users';
      case initialDataImport:
        return 'clinical_text_templates';
      case patientsRefreshPinyin:
      case syncDeleteMissingIndexes:
        return 'patients';
      case invalidRecordsCleanup:
        return 'financial_records';
      case aiProviderSettingsSave:
        return 'ai_provider_settings';
    }
  }
}

/// 主库还没有这张表时，快照不能在同一事务里继续查它。
bool isMissingTableError(Object error, String table) {
  final text = error.toString().toLowerCase();
  if (!text.contains(table.toLowerCase())) return false;
  return text.contains('no such table') ||
      text.contains("doesn't exist") ||
      text.contains('does not exist') ||
      text.contains('1146');
}

class SyncProtocolException implements Exception {
  SyncProtocolException(this.code, this.message, {this.details = const {}});

  final String code;
  final String message;
  final Map<String, Object?> details;

  @override
  String toString() => 'SyncProtocolException($code): $message';
}

class SyncIds {
  static bool isAssigned(int? id) => id != null && id != 0;

  static bool isServer(int? id) => id != null && id > 0;

  static bool isTemporary(int? id) => id != null && id < 0;
}

String newSyncHexId() {
  final random = Random.secure();
  final bytes = Uint8List(16);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

void validateHexId(String value, String field) {
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(value)) {
    throw SyncProtocolException('protocol_error', '$field 必须是 32 位小写十六进制');
  }
}

/// 字典序、无空白、区分 null / 空串 / 缺失的协议 JSON。
String canonicalJson(Object? value) {
  if (value == null) return 'null';
  if (value is bool) {
    throw SyncProtocolException('protocol_error', '协议值不能是布尔');
  }
  if (value is double) {
    throw SyncProtocolException('protocol_error', '协议值不能是双精度浮点');
  }
  if (value is int) return value.toString();
  if (value is String) return jsonEncode(value);
  if (value is Uint8List || value is List<int>) {
    throw SyncProtocolException('protocol_error', '二进制必须先换成哈希引用');
  }
  if (value is List) {
    return '[${value.map(canonicalJson).join(',')}]';
  }
  if (value is Map) {
    final keys = <String>[];
    for (final key in value.keys) {
      if (key is! String) {
        throw SyncProtocolException('protocol_error', '协议对象键必须是字符串');
      }
      keys.add(key);
    }
    keys.sort();
    final body = keys
        .map((key) => '${jsonEncode(key)}:${canonicalJson(value[key])}')
        .join(',');
    return '{$body}';
  }
  throw SyncProtocolException(
    'protocol_error',
    '无法规范化的协议值 ${value.runtimeType}',
  );
}

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

String sha256Text(String value) => sha256Hex(utf8.encode(value));

class RowRef {
  RowRef.server(this.table, this.id)
      : server = true,
        deviceId = null;

  RowRef.local({
    required this.deviceId,
    required this.table,
    required this.id,
  }) : server = false;

  final bool server;
  final String? deviceId;
  final String table;
  final int id;

  String get wire =>
      server ? 'server:$table:$id' : 'local:$deviceId:$table:$id';

  static RowRef parse(String wire) {
    final parts = wire.split(':');
    if (parts.length == 3 && parts[0] == 'server') {
      final id = _parseId(parts[2], positive: true);
      return RowRef.server(parts[1], id);
    }
    if (parts.length == 4 && parts[0] == 'local') {
      validateHexId(parts[1], 'device_id');
      final id = _parseId(parts[3], positive: false);
      if (id >= 0) {
        throw SyncProtocolException('protocol_error', '本地引用必须是负数 ID');
      }
      return RowRef.local(deviceId: parts[1], table: parts[2], id: id);
    }
    throw SyncProtocolException('protocol_error', '无法解析行引用');
  }

  static int _parseId(String raw, {required bool positive}) {
    if (!RegExp(r'^-?\d+$').hasMatch(raw)) {
      throw SyncProtocolException('protocol_error', '行引用 ID 不是整数');
    }
    final id = int.tryParse(raw);
    if (id == null) {
      throw SyncProtocolException('protocol_error', '行引用 ID 溢出');
    }
    if (positive && id <= 0) {
      throw SyncProtocolException('protocol_error', '服务器引用必须是正数 ID');
    }
    return id;
  }
}

class ExpectedVersion {
  ExpectedVersion.server(this.revision)
      : operationId = null,
        rowRef = null;

  ExpectedVersion.previousOperation({
    required this.operationId,
    required this.rowRef,
  }) : revision = null;

  final int? revision;
  final String? operationId;
  final String? rowRef;

  Object toWire() {
    final revisionValue = revision;
    if (revisionValue != null) return revisionValue;
    return 'previous_operation:$operationId:$rowRef';
  }

  static ExpectedVersion parse(Object? wire) {
    if (wire is int) {
      if (wire < 0) {
        throw SyncProtocolException('protocol_error', '基准版本不能为负');
      }
      return ExpectedVersion.server(wire);
    }
    if (wire is String && wire.startsWith('previous_operation:')) {
      final rest = wire.substring('previous_operation:'.length);
      final splitAt = rest.indexOf(':');
      if (splitAt != 32) {
        throw SyncProtocolException('protocol_error', '前序操作引用格式错误');
      }
      final operationId = rest.substring(0, splitAt);
      validateHexId(operationId, 'operation_id');
      final rowRef = rest.substring(splitAt + 1);
      RowRef.parse(rowRef);
      return ExpectedVersion.previousOperation(
        operationId: operationId,
        rowRef: rowRef,
      );
    }
    throw SyncProtocolException('protocol_error', '基准版本格式错误');
  }
}

class ChildMutation {
  ChildMutation({
    required this.ref,
    required this.mutationKind,
    required Map<String, Object?> fields,
  }) : fields = Map.unmodifiable(fields);

  final String ref;
  final MutationKind mutationKind;
  final Map<String, Object?> fields;

  Map<String, Object?> toWire() => {
        'ref': ref,
        'mutation_kind': mutationKind.name,
        'fields': fields,
      };

  static ChildMutation parse(Object? raw) {
    if (raw is! Map) {
      throw SyncProtocolException('protocol_error', '子变更必须是对象');
    }
    final ref = raw['ref'];
    final kind = raw['mutation_kind'];
    final fields = raw['fields'];
    if (ref is! String || kind is! String || fields is! Map) {
      throw SyncProtocolException('protocol_error', '子变更字段不完整');
    }
    RowRef.parse(ref);
    return ChildMutation(
      ref: ref,
      mutationKind: _mutation(kind),
      fields: _stringKeyMap(fields),
    );
  }
}

class SyncPayload {
  SyncPayload({
    required this.schemaVersion,
    required this.rootRef,
    required this.mutationKind,
    required Map<String, Object?> fields,
    required Map<String, List<ChildMutation>> children,
    required Map<String, ExpectedVersion> expectedRows,
    required List<String> expectedMembers,
    required List<String> blobRefs,
    required List<String> dependencies,
  })  : fields = Map.unmodifiable(fields),
        children = Map.unmodifiable({
          for (final entry in children.entries)
            entry.key: List<ChildMutation>.unmodifiable(entry.value),
        }),
        expectedRows = Map.unmodifiable(expectedRows),
        expectedMembers = List.unmodifiable(expectedMembers),
        blobRefs = List.unmodifiable(blobRefs),
        dependencies = List.unmodifiable(dependencies);

  final int schemaVersion;
  final String rootRef;
  final MutationKind mutationKind;
  final Map<String, Object?> fields;
  final Map<String, List<ChildMutation>> children;
  final Map<String, ExpectedVersion> expectedRows;
  final List<String> expectedMembers;
  final List<String> blobRefs;
  final List<String> dependencies;

  Map<String, Object?> toWire() => {
        'schema_version': schemaVersion,
        'root_ref': rootRef,
        'mutation_kind': mutationKind.name,
        'fields': fields,
        'children': {
          for (final entry in children.entries)
            entry.key: entry.value.map((child) => child.toWire()).toList(),
        },
        'expected_rows': [
          for (final entry in expectedRows.entries)
            {'ref': entry.key, 'version': entry.value.toWire()},
        ],
        'expected_members': expectedMembers,
        'blob_refs': blobRefs,
        'dependencies': dependencies,
      };

  static SyncPayload parse(Object? raw) {
    if (raw is! Map) {
      throw SyncProtocolException('protocol_error', 'payload 必须是对象');
    }
    final version = raw['schema_version'];
    final rootRef = raw['root_ref'];
    final kind = raw['mutation_kind'];
    if (version is! int || rootRef is! String || kind is! String) {
      throw SyncProtocolException('protocol_error', 'payload 头字段不完整');
    }
    if (version != 1) {
      throw SyncProtocolException('schema_mismatch', 'payload schema 版本不符');
    }
    if (rootRef.isNotEmpty) RowRef.parse(rootRef);
    final expected = <String, ExpectedVersion>{};
    final expectedRaw = raw['expected_rows'];
    if (expectedRaw is! List) {
      throw SyncProtocolException('protocol_error', 'expected_rows 必须是数组');
    }
    for (final item in expectedRaw) {
      if (item is! Map || item['ref'] is! String) {
        throw SyncProtocolException('protocol_error', 'expected_rows 项无效');
      }
      final ref = item['ref'] as String;
      RowRef.parse(ref);
      expected[ref] = ExpectedVersion.parse(item['version']);
    }
    return SyncPayload(
      schemaVersion: version,
      rootRef: rootRef,
      mutationKind: _mutation(kind),
      fields: _stringKeyMap(raw['fields']),
      children: _children(raw['children']),
      expectedRows: expected,
      expectedMembers: _stringList(raw['expected_members']),
      blobRefs: _stringList(raw['blob_refs']),
      dependencies: _stringList(raw['dependencies']),
    );
  }
}

class SyncCommand {
  SyncCommand({
    required this.protocolVersion,
    required this.databaseUuid,
    required this.deviceId,
    required this.operationId,
    required this.actorUserId,
    required this.commandType,
    required this.payload,
  }) : payloadHash = _hash(
          protocolVersion: protocolVersion,
          databaseUuid: databaseUuid,
          deviceId: deviceId,
          operationId: operationId,
          actorUserId: actorUserId,
          commandType: commandType,
          payload: payload,
        ) {
    if (protocolVersion != 1) {
      throw SyncProtocolException('schema_mismatch', '协议版本不符');
    }
    validateHexId(databaseUuid, 'database_uuid');
    validateHexId(deviceId, 'device_id');
    validateHexId(operationId, 'operation_id');
    if (actorUserId <= 0 && commandType != CommandType.initialDataImport) {
      throw SyncProtocolException('protocol_error', 'actor_user_id 必须是正数');
    }
  }

  final int protocolVersion;
  final String databaseUuid;
  final String deviceId;
  final String operationId;
  final int actorUserId;
  final CommandType commandType;
  final SyncPayload payload;
  final String payloadHash;

  Map<String, Object?> identityWire() => {
        'protocol_version': protocolVersion,
        'database_uuid': databaseUuid,
        'device_id': deviceId,
        'operation_id': operationId,
        'actor_user_id': actorUserId,
        'command_type': commandType.wireName,
        'payload': payload.toWire(),
      };

  static String _hash({
    required int protocolVersion,
    required String databaseUuid,
    required String deviceId,
    required String operationId,
    required int actorUserId,
    required CommandType commandType,
    required SyncPayload payload,
  }) {
    return sha256Text(
      canonicalJson({
        'protocol_version': protocolVersion,
        'database_uuid': databaseUuid,
        'device_id': deviceId,
        'operation_id': operationId,
        'actor_user_id': actorUserId,
        'command_type': commandType.wireName,
        'payload': payload.toWire(),
      }),
    );
  }
}

class ChangedRow {
  ChangedRow({
    required this.tableName,
    required this.recordId,
    required this.revision,
    required this.isDeleted,
  });

  final String tableName;
  final int recordId;
  final int revision;
  final bool isDeleted;

  Map<String, Object?> toWire() => {
        'table_name': tableName,
        'record_id': recordId,
        'revision': revision,
        'is_deleted': isDeleted ? 1 : 0,
      };
}

class IdMapping {
  IdMapping({required this.localRef, required this.serverId});

  final String localRef;
  final int serverId;

  Map<String, Object?> toWire() => {
        'local_ref': localRef,
        'server_id': serverId,
      };
}

class SyncReceipt {
  SyncReceipt.committed({
    required this.operationId,
    required this.deviceId,
    required this.actorUserId,
    required this.payloadHash,
    required this.decisionRevision,
    required List<IdMapping> idMap,
    required List<ChangedRow> changedRows,
    Map<String, Object?> returnValues = const {},
  })  : outcome = 'committed',
        idMap = List.unmodifiable(idMap),
        changedRows = List.unmodifiable(changedRows),
        returnValues = Map.unmodifiable(returnValues);

  SyncReceipt.cancelled({
    required this.operationId,
    required this.deviceId,
    required this.actorUserId,
    required this.payloadHash,
    required this.decisionRevision,
  })  : outcome = 'cancelled',
        idMap = const [],
        changedRows = const [],
        returnValues = const {};

  final String operationId;
  final String deviceId;
  final int actorUserId;
  final String payloadHash;
  final String outcome;
  final int decisionRevision;
  final List<IdMapping> idMap;
  final List<ChangedRow> changedRows;
  final Map<String, Object?> returnValues;

  Map<String, Object?> resultJson() => {
        'outcome': outcome,
        'id_map': idMap.map((item) => item.toWire()).toList(),
        'changed_rows': changedRows.map((item) => item.toWire()).toList(),
        'return_values': returnValues,
      };

  String get resultText => canonicalJson(resultJson());
}

class ScaledDecimal {
  ScaledDecimal(this.unscaled, this.scale) {
    if (scale < 0) {
      throw SyncProtocolException('protocol_error', '小数位不能为负');
    }
  }

  final BigInt unscaled;
  final int scale;

  static ScaledDecimal parse(String raw, {required int scale}) {
    if (raw != raw.trim() || raw.isEmpty) {
      throw SyncProtocolException('validation', '金额文本含空白或为空');
    }
    final negative = raw.startsWith('-');
    final body = negative ? raw.substring(1) : raw;
    if (body.startsWith('+') || body.isEmpty) {
      throw SyncProtocolException('validation', '金额格式错误');
    }
    final pieces = body.split('.');
    if (pieces.length > 2) {
      throw SyncProtocolException('validation', '金额格式错误');
    }
    final whole = pieces[0];
    final fraction = pieces.length == 2 ? pieces[1] : '';
    if (whole.isEmpty || (pieces.length == 2 && fraction.isEmpty)) {
      throw SyncProtocolException('validation', '金额格式错误');
    }
    if (!RegExp(r'^\d+$').hasMatch(whole) ||
        (fraction.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fraction))) {
      throw SyncProtocolException('validation', '金额含非数字');
    }
    if (fraction.length > scale) {
      throw SyncProtocolException('validation', '金额小数位超过列精度');
    }
    final padded = fraction.padRight(scale, '0');
    final digits = '$whole$padded'.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    var unscaled = BigInt.parse(digits.isEmpty ? '0' : digits);
    if (negative) {
      if (unscaled == BigInt.zero) {
        throw SyncProtocolException('validation', '负零不是合法金额');
      }
      unscaled = -unscaled;
    }
    return ScaledDecimal(unscaled, scale);
  }

  String get canonical {
    final negative = unscaled.isNegative;
    final digits = unscaled.abs().toString().padLeft(scale + 1, '0');
    final whole = digits.substring(0, digits.length - scale);
    final fraction = scale == 0 ? '' : digits.substring(digits.length - scale);
    final text = scale == 0 ? whole : '$whole.$fraction';
    return negative ? '-$text' : text;
  }

  static final BigInt _decimal10Max =
      BigInt.parse('99999999.99'.replaceAll('.', ''));

  void validateDecimal10Scale2() {
    if (scale != 2 || unscaled.abs() > _decimal10Max) {
      throw SyncProtocolException('validation', '超出 DECIMAL(10,2)');
    }
  }

  double toSqliteReal() {
    final negative = unscaled.isNegative;
    final magnitude = unscaled.abs();
    final asDouble = magnitude.toDouble() / _pow10(scale);
    final back = _fromDouble(asDouble, scale);
    if (back != magnitude) {
      throw SyncProtocolException(
        'irreversible_decimal',
        'DECIMAL 无法经 SQLite REAL 无损回转',
      );
    }
    return negative ? -asDouble : asDouble;
  }

  static BigInt _fromDouble(double value, int scale) {
    final factor = _pow10(scale).toDouble();
    final scaled = value * factor;
    final rounded = scaled.round();
    if ((scaled - rounded).abs() > 1e-6) {
      throw SyncProtocolException('irreversible_decimal', '小数无法对齐到列精度');
    }
    return BigInt.from(rounded);
  }

  static int _pow10(int scale) {
    var value = 1;
    for (var i = 0; i < scale; i++) {
      value *= 10;
    }
    return value;
  }

  ScaledDecimal operator +(ScaledDecimal other) {
    if (scale != other.scale) {
      throw SyncProtocolException('protocol_error', '金额精度不一致');
    }
    return ScaledDecimal(unscaled + other.unscaled, scale);
  }
}

MutationKind _mutation(String name) {
  for (final kind in MutationKind.values) {
    if (kind.name == name) return kind;
  }
  throw SyncProtocolException('protocol_error', '未知 mutation_kind');
}

Map<String, Object?> _stringKeyMap(Object? raw) {
  if (raw is! Map) {
    throw SyncProtocolException('protocol_error', '字段集合必须是对象');
  }
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    if (entry.key is! String) {
      throw SyncProtocolException('protocol_error', '字段名必须是字符串');
    }
    result[entry.key as String] = _freeze(entry.value);
  }
  return result;
}

Object? _freeze(Object? value) {
  if (value == null || value is String || value is int || value is bool) {
    if (value is bool) {
      throw SyncProtocolException('protocol_error', '协议值不能是布尔');
    }
    return value;
  }
  if (value is double) {
    throw SyncProtocolException('protocol_error', '协议值不能是双精度浮点');
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(_freeze));
  }
  if (value is Map) return _stringKeyMap(value);
  throw SyncProtocolException('protocol_error', '不支持的协议值');
}

Map<String, List<ChildMutation>> _children(Object? raw) {
  if (raw is! Map) {
    throw SyncProtocolException('protocol_error', 'children 必须是对象');
  }
  final result = <String, List<ChildMutation>>{};
  for (final entry in raw.entries) {
    if (entry.key is! String || entry.value is! List) {
      throw SyncProtocolException('protocol_error', 'children 结构错误');
    }
    result[entry.key as String] = [
      for (final child in entry.value as List) ChildMutation.parse(child),
    ];
  }
  return result;
}

List<String> _stringList(Object? raw) {
  if (raw is! List || raw.any((item) => item is! String)) {
    throw SyncProtocolException('protocol_error', '字符串列表无效');
  }
  return [for (final item in raw) item as String];
}

/// 历史重连间隔不在当前选项中时，调用方提示并使用默认间隔。
int normalizeReconnectInterval(int? stored) {
  if (stored != null && reconnectIntervalSeconds.contains(stored)) {
    return stored;
  }
  return defaultReconnectIntervalSeconds;
}

bool reconnectIntervalKnown(int? stored) =>
    stored != null && reconnectIntervalSeconds.contains(stored);

/// 查不到回执只能视为结果未知，不能当成取消。
String classifyReceiptObservation(String? outcome) {
  if (outcome == null || outcome.isEmpty) return 'unknown';
  if (outcome == 'committed' || outcome == 'cancelled') return outcome;
  throw SyncProtocolException('protocol_error', '未知回执结果');
}
