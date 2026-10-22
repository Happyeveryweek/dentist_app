import 'dart:convert';
import 'dart:typed_data';

import 'sync_protocol.dart';
import 'sync_table_registry.dart';

class EncodedReplicaRow {
  EncodedReplicaRow({
    required this.table,
    required this.values,
    required this.canonical,
    required this.rowHash,
    required this.byteLength,
  });

  final String table;
  final Map<String, Object?> values;
  final Map<String, Object?> canonical;
  final String rowHash;
  final int byteLength;
}

class ReplicaReadProjection {
  ReplicaReadProjection({
    required this.raw,
    required this.display,
    required this.missingRequired,
  });

  final Map<String, Object?> raw;
  final Map<String, Object?> display;
  final List<String> missingRequired;

  bool get readOnly => missingRequired.isNotEmpty;
}

class ReplicaRowCodec {
  ReplicaRowCodec(this.registry);

  final SyncTableRegistry registry;

  EncodedReplicaRow encode({
    required String tableName,
    required Map<String, Object?> driverRow,
  }) {
    final table = registry.require(tableName);
    if (driverRow.length != table.columns.length) {
      throw SyncProtocolException(
        'schema_mismatch',
        '$tableName 列数量与 manifest 不一致',
        details: {'expected': table.columns.length, 'actual': driverRow.length},
      );
    }
    final values = <String, Object?>{};
    final canonical = <String, Object?>{};
    var bytes = 0;
    for (final column in table.columns) {
      if (!driverRow.containsKey(column.name)) {
        throw SyncProtocolException(
          'schema_mismatch',
          '$tableName 缺少列 ${column.name}',
        );
      }
      final encoded = _encodeValue(table.name, column, driverRow[column.name]);
      values[column.name] = encoded.sqliteValue;
      canonical[column.name] = encoded.canonicalValue;
      bytes += encoded.byteLength;
    }
    for (final key in driverRow.keys) {
      if (table[key] == null) {
        throw SyncProtocolException('schema_mismatch', '$tableName 存在未知列 $key');
      }
    }
    return EncodedReplicaRow(
      table: tableName,
      values: values,
      canonical: canonical,
      rowHash: sha256Text(canonicalJson(canonical)),
      byteLength: bytes,
    );
  }

  ReplicaReadProjection projectForModel({
    required String tableName,
    required Map<String, Object?> raw,
    required Set<String> modelRequired,
  }) {
    final missing = <String>[];
    final display = <String, Object?>{};
    for (final entry in raw.entries) {
      if (modelRequired.contains(entry.key) && entry.value == null) {
        missing.add(entry.key);
        display[entry.key] = null;
      } else {
        display[entry.key] = entry.value;
      }
    }
    return ReplicaReadProjection(
      raw: raw,
      display: display,
      missingRequired: missing,
    );
  }
}

class _Encoded {
  _Encoded(this.sqliteValue, this.canonicalValue, this.byteLength);

  final Object? sqliteValue;
  final Object? canonicalValue;
  final int byteLength;
}

_Encoded _encodeValue(String table, SyncColumn column, Object? raw) {
  if (raw == null) {
    if (!column.replicaNullable) {
      throw SyncProtocolException(
        'schema_mismatch',
        '$table.${column.name} 不允许 NULL',
      );
    }
    return _Encoded(null, null, 0);
  }
  switch (column.logicalType) {
    case 'text':
    case 'json':
    case 'date':
    case 'time':
    case 'datetime':
      final text = _text(table, column, raw);
      if (column.logicalType == 'datetime') {
        _requireDateTime(text, table, column);
      } else if (column.logicalType == 'date') {
        _requireDate(text, table, column);
      } else if (column.logicalType == 'time') {
        _requireTime(text, table, column);
      }
      return _Encoded(text, text, utf8.encode(text).length);
    case 'integer':
      final number = _int(table, column, raw);
      return _Encoded(number, number, 8);
    case 'decimal':
      final parsed = _decimal(table, column, raw);
      parsed.validateDecimal10Scale2();
      return _Encoded(
        parsed.toSqliteReal(),
        parsed.canonical,
        parsed.canonical.length,
      );
    case 'float':
      final text = _floatCanonical(table, column, raw);
      return _Encoded(double.parse(text), text, text.length);
    case 'blob':
      final bytes = _bytes(table, column, raw);
      return _Encoded(bytes, {
        'sha256': sha256Hex(bytes),
        'length': bytes.length,
      }, bytes.length);
    default:
      throw SyncProtocolException(
        'schema_mismatch',
        '未实现的列类型 ${column.logicalType}',
      );
  }
}

String _text(String table, SyncColumn column, Object raw) {
  if (raw is String) return raw;
  if (raw is Uint8List) {
    try {
      return utf8.decode(raw);
    } on FormatException {
      throw SyncProtocolException(
        'schema_mismatch',
        '$table.${column.name} 无法按 UTF-8 无损解码',
        details: {'table': table, 'column': column.name},
      );
    }
  }
  if (raw is List<int>) {
    final bytes = Uint8List.fromList(raw);
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw SyncProtocolException(
        'schema_mismatch',
        '$table.${column.name} 无法按 UTF-8 无损解码',
        details: {'table': table, 'column': column.name},
      );
    }
  }
  if (raw is DateTime &&
      (column.logicalType == 'datetime' ||
          column.logicalType == 'date' ||
          column.logicalType == 'time')) {
    return _formatDateTime(raw, column.logicalType);
  }
  if (raw is Duration && column.logicalType == 'time') {
    return _formatDuration(raw);
  }
  throw SyncProtocolException(
    'schema_mismatch',
    '$table.${column.name} 文本类型不符 ${raw.runtimeType}',
    details: {'table': table, 'column': column.name},
  );
}

int _int(String table, SyncColumn column, Object raw) {
  if (raw is int) return raw;
  if (raw is BigInt) {
    if (raw > BigInt.from(9223372036854775807) ||
        raw < BigInt.from(-9223372036854775808)) {
      throw SyncProtocolException(
        'schema_mismatch',
        '$table.${column.name} 整数溢出',
      );
    }
    return raw.toInt();
  }
  throw SyncProtocolException(
    'schema_mismatch',
    '$table.${column.name} 不是整数',
    details: {'table': table, 'column': column.name},
  );
}

ScaledDecimal _decimal(String table, SyncColumn column, Object raw) {
  final scale = column.scale;
  if (scale == null) {
    throw SyncProtocolException(
      'schema_mismatch',
      '$table.${column.name} 缺少精度',
    );
  }
  if (raw is String) return ScaledDecimal.parse(raw, scale: scale);
  if (raw is int) {
    return ScaledDecimal(BigInt.from(raw) * BigInt.from(_pow10(scale)), scale);
  }
  throw SyncProtocolException(
    'irreversible_decimal',
    '$table.${column.name} 拒绝从双精度反推金额',
    details: {'table': table, 'column': column.name},
  );
}

String _floatCanonical(String table, SyncColumn column, Object raw) {
  if (raw is double) {
    if (raw.isNaN || raw.isInfinite) {
      throw SyncProtocolException(
        'schema_mismatch',
        '$table.${column.name} 浮点非法',
      );
    }
    return raw.toString();
  }
  if (raw is int) return raw.toDouble().toString();
  if (raw is String) {
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      throw SyncProtocolException(
        'schema_mismatch',
        '$table.${column.name} 浮点无法解析',
      );
    }
    if (parsed.toString() != raw &&
        raw != parsed.toStringAsFixed(1) &&
        !_sameDouble(raw, parsed)) {
      return parsed.toString();
    }
    return parsed.toString();
  }
  throw SyncProtocolException(
    'schema_mismatch',
    '$table.${column.name} 浮点类型不符',
  );
}

bool _sameDouble(String raw, double parsed) {
  final again = double.tryParse(raw);
  return again == parsed;
}

Uint8List _bytes(String table, SyncColumn column, Object raw) {
  if (raw is Uint8List) return Uint8List.fromList(raw);
  if (raw is List<int>) return Uint8List.fromList(raw);
  throw SyncProtocolException(
    'schema_mismatch',
    '$table.${column.name} 二进制类型不符',
    details: {'table': table, 'column': column.name},
  );
}

void _requireDateTime(String text, String table, SyncColumn column) {
  if (!RegExp(
    r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(\.\d{1,6})?$',
  ).hasMatch(text)) {
    throw SyncProtocolException(
      'schema_mismatch',
      '$table.${column.name} 日期时间非法',
      details: {'table': table, 'column': column.name},
    );
  }
}

void _requireDate(String text, String table, SyncColumn column) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
    throw SyncProtocolException(
      'schema_mismatch',
      '$table.${column.name} 日期非法',
      details: {'table': table, 'column': column.name},
    );
  }
}

void _requireTime(String text, String table, SyncColumn column) {
  if (!RegExp(r'^\d{2}:\d{2}:\d{2}(\.\d{1,6})?$').hasMatch(text)) {
    throw SyncProtocolException(
      'schema_mismatch',
      '$table.${column.name} 时间非法',
      details: {'table': table, 'column': column.name},
    );
  }
}

String formatDriverDateTime(DateTime value) =>
    _formatDateTime(value, 'datetime');

String _formatDateTime(DateTime value, String logicalType) {
  String two(int number) => number.toString().padLeft(2, '0');
  final year = value.year.toString().padLeft(4, '0');
  if (logicalType == 'date') {
    return '$year-${two(value.month)}-${two(value.day)}';
  }
  if (logicalType == 'time') {
    return '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }
  final base =
      '$year-${two(value.month)}-${two(value.day)} ${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  final micros = value.millisecond * 1000 + value.microsecond;
  if (micros == 0) return base;
  final fraction = micros
      .toString()
      .padLeft(6, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$base.$fraction';
}

String _formatDuration(Duration value) {
  final total = value.inSeconds;
  if (value.inMicroseconds.isNegative || total > 86399) {
    throw SyncProtocolException('schema_mismatch', 'TIME 超出当天范围');
  }
  String two(int number) => number.toString().padLeft(2, '0');
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  return '${two(hours)}:${two(minutes)}:${two(seconds)}';
}

int _pow10(int scale) {
  var value = 1;
  for (var i = 0; i < scale; i++) {
    value *= 10;
  }
  return value;
}

bool templateParentNameMeansRoot(String? value) {
  if (value == null || value.isEmpty) return true;
  if (value.toLowerCase() == 'null') return true;
  return value == '(Null)';
}
