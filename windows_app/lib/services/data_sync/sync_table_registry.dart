import 'dart:convert';

import 'schema_manifest_data.dart';
import 'sync_protocol.dart';

class SyncColumn {
  SyncColumn({
    required this.name,
    required this.logicalType,
    required this.nullable,
    required this.primaryKey,
    required this.sqliteType,
    required this.mysqlType,
    this.scale,
    this.defaultSql,
    this.references,
    bool? replicaNullable,
  }) : replicaNullable = replicaNullable ?? nullable;

  final String name;
  final String logicalType;
  final bool nullable;

  /// Nullability in the local replica (cache) only; MySQL keeps [nullable].
  /// Original patient images may be absent locally and fetched on demand.
  final bool replicaNullable;
  final bool primaryKey;
  final String sqliteType;
  final String mysqlType;
  final int? scale;
  final String? defaultSql;
  final String? references;

  bool get isReference => references != null;

  bool get isBlob => logicalType == 'blob';

  bool get isDecimal => logicalType == 'decimal';
}

class SyncForeignKey {
  SyncForeignKey({
    required this.columns,
    required this.refTable,
    required this.refColumns,
  });

  final List<String> columns;
  final String refTable;
  final List<String> refColumns;
}

class SyncIndex {
  SyncIndex({
    required this.name,
    required this.columns,
    required this.unique,
  });

  final String name;
  final List<String> columns;
  final bool unique;
}

class SyncTable {
  SyncTable({
    required this.name,
    required this.replicationOrder,
    required this.columns,
    required this.foreignKeys,
    required this.indexes,
  });

  final String name;
  final int replicationOrder;
  final List<SyncColumn> columns;
  final List<SyncForeignKey> foreignKeys;
  final List<SyncIndex> indexes;

  SyncColumn? operator [](String name) {
    for (final column in columns) {
      if (column.name == name) return column;
    }
    return null;
  }

  SyncColumn require(String name) {
    final column = this[name];
    if (column == null) {
      throw SyncProtocolException('schema_mismatch', '$name 不在表 ${this.name}');
    }
    return column;
  }
}

class SyncTableRegistry {
  SyncTableRegistry._(this.tables)
      : byName = {
          for (final table in tables) table.name: table,
        };

  final List<SyncTable> tables;
  final Map<String, SyncTable> byName;

  static final instance = SyncTableRegistry.parse(schemaManifestJson);

  static const allowedLogicalTypes = <String>{
    'integer',
    'text',
    'decimal',
    'float',
    'datetime',
    'date',
    'time',
    'blob',
    'json',
  };

  List<SyncTable> get replicationOrder {
    final copy = [...tables]..sort(
        (a, b) => a.replicationOrder.compareTo(b.replicationOrder),
      );
    return copy;
  }

  List<SyncTable> get deletionOrder => replicationOrder.reversed.toList();

  SyncTable require(String name) {
    final table = byName[name];
    if (table == null) {
      throw SyncProtocolException('schema_mismatch', '未登记业务表 $name');
    }
    return table;
  }

  static SyncTableRegistry parse(String jsonText) {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map) {
      throw SyncProtocolException('schema_mismatch', 'manifest 不是对象');
    }
    final protocol = decoded['protocol_version'];
    final schema = decoded['schema_version'];
    final migration = decoded['migration_id'];
    if (protocol != protocolVersion ||
        schema != schemaVersion ||
        migration != migrationId) {
      throw SyncProtocolException('schema_mismatch', 'manifest 版本不符');
    }
    final rawTables = decoded['business_tables'];
    if (rawTables is! List || rawTables.isEmpty) {
      throw SyncProtocolException('schema_mismatch', 'manifest 缺少业务表');
    }
    final tables = <SyncTable>[];
    final names = <String>{};
    for (final raw in rawTables) {
      if (raw is! Map) {
        throw SyncProtocolException('schema_mismatch', '表定义不是对象');
      }
      final name = raw['name'];
      final order = raw['replication_order'];
      if (name is! String || order is! int) {
        throw SyncProtocolException('schema_mismatch', '表名或顺序无效');
      }
      if (!names.add(name)) {
        throw SyncProtocolException('schema_mismatch', '表名重复 $name');
      }
      tables.add(
        SyncTable(
          name: name,
          replicationOrder: order,
          columns: _columns(raw['columns'], name),
          foreignKeys: _foreignKeys(raw['foreign_keys']),
          indexes: _indexes(raw['indexes']),
        ),
      );
    }
    const expected = [
      'users',
      'patients',
      'materials',
      'purchase_records',
      'financial_records',
      'patient_materials',
      'appointments',
      'patient_medical_records',
      'medical_record_templates',
      'clinical_text_templates',
      'purchase_items',
      'financial_items',
      'material_images',
      'ai_provider_settings',
    ];
    final actual = tables.map((table) => table.name).toList();
    if (actual.length != expected.length || !_sameSequence(actual, expected)) {
      throw SyncProtocolException('schema_mismatch', '业务表顺序与方案不一致');
    }
    return SyncTableRegistry._(tables);
  }

  String createTableSql(
    SyncTable table, {
    bool includeDefaults = false,
    bool replica = true,
  }) {
    final lines = <String>[];
    for (final column in table.columns) {
      final nullable = replica ? column.replicaNullable : column.nullable;
      final nullSql = nullable ? '' : ' NOT NULL';
      final pk = column.primaryKey ? ' PRIMARY KEY' : '';
      final defaultSql = includeDefaults && column.defaultSql != null ? ' DEFAULT ${column.defaultSql}' : '';
      lines.add('  ${column.name} ${column.sqliteType}$pk$nullSql$defaultSql');
    }
    for (final foreignKey in table.foreignKeys) {
      lines.add(
        '  FOREIGN KEY (${foreignKey.columns.join(', ')}) '
        'REFERENCES ${foreignKey.refTable} (${foreignKey.refColumns.join(', ')})',
      );
    }
    return 'CREATE TABLE ${table.name} (\n${lines.join(',\n')}\n)';
  }
}

bool _sameSequence(List<String> actual, List<String> expected) {
  for (var i = 0; i < actual.length; i++) {
    if (actual[i] != expected[i]) return false;
  }
  return true;
}

List<SyncColumn> _columns(Object? raw, String table) {
  if (raw is! List || raw.isEmpty) {
    throw SyncProtocolException('schema_mismatch', '$table 没有列');
  }
  final columns = <SyncColumn>[];
  final names = <String>{};
  for (final item in raw) {
    if (item is! Map) {
      throw SyncProtocolException('schema_mismatch', '$table 列不是对象');
    }
    final name = item['name'];
    final logical = item['logical_type'];
    final nullable = item['nullable'];
    final replicaNullable = item['replica_nullable'];
    final primaryKey = item['primary_key'];
    final sqliteType = item['sqlite_type'];
    final mysqlType = item['mysql_type'];
    if (name is! String ||
        logical is! String ||
        nullable is! bool ||
        primaryKey is! bool ||
        sqliteType is! String ||
        mysqlType is! String) {
      throw SyncProtocolException('schema_mismatch', '$table.$name 列定义不完整');
    }
    if (!SyncTableRegistry.allowedLogicalTypes.contains(logical)) {
      throw SyncProtocolException('schema_mismatch', '未知列类型 $logical');
    }
    if (!names.add(name)) {
      throw SyncProtocolException('schema_mismatch', '列重复 $table.$name');
    }
    final scale = item['scale'];
    if (logical == 'decimal') {
      if (scale is! int) {
        throw SyncProtocolException('schema_mismatch', '$table.$name 缺少精度');
      }
    } else if (scale != null) {
      throw SyncProtocolException('schema_mismatch', '$table.$name 不应有精度');
    }
    final reference = item['references'];
    columns.add(
      SyncColumn(
        name: name,
        logicalType: logical,
        nullable: nullable,
        replicaNullable: replicaNullable is bool ? replicaNullable : null,
        primaryKey: primaryKey,
        sqliteType: sqliteType,
        mysqlType: mysqlType,
        scale: scale is int ? scale : null,
        defaultSql: item['default_sql'] as String?,
        references: reference is String ? reference : null,
      ),
    );
  }
  if (columns.first.name != 'id' || !columns.first.primaryKey) {
    throw SyncProtocolException('schema_mismatch', '$table 必须以 id 主键开头');
  }
  return columns;
}

List<SyncForeignKey> _foreignKeys(Object? raw) {
  if (raw is! List) {
    throw SyncProtocolException('schema_mismatch', 'foreign_keys 必须是数组');
  }
  return [
    for (final item in raw)
      if (item is Map &&
          item['columns'] is List &&
          item['ref_table'] is String &&
          item['ref_columns'] is List)
        SyncForeignKey(
          columns: [for (final column in item['columns'] as List) '$column'],
          refTable: item['ref_table'] as String,
          refColumns: [
            for (final column in item['ref_columns'] as List) '$column',
          ],
        )
      else
        throw SyncProtocolException('schema_mismatch', '外键定义无效'),
  ];
}

List<SyncIndex> _indexes(Object? raw) {
  if (raw is! List) {
    throw SyncProtocolException('schema_mismatch', 'indexes 必须是数组');
  }
  return [
    for (final item in raw)
      if (item is Map && item['name'] is String && item['columns'] is List)
        SyncIndex(
          name: item['name'] as String,
          columns: [for (final column in item['columns'] as List) '$column'],
          unique: item['unique'] == true,
        )
      else
        throw SyncProtocolException('schema_mismatch', '索引定义无效'),
  ];
}
