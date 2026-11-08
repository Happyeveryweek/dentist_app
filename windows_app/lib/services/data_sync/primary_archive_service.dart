import 'dart:convert';
import 'dart:io';
import 'package:mysql1/mysql1.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';
import 'sync_table_registry.dart';
import 'backup_file_name.dart';

/// Structured full protocol backup. Restoration only creates an empty isolated
/// target; no DROP, TRUNCATE, overwrite or source write is performed.
class PrimaryArchiveService {
  PrimaryArchiveService({required this.actorUserId});
  final int actorUserId;
  static const protocolTables = [
    'app_sync_meta',
    'app_sync_row_state',
    'app_sync_receipts',
    'app_schema_migrations'
  ];
  List<String> get tables => [
        ...SyncTableRegistry.instance.replicationOrder.map((t) => t.name),
        ...protocolTables
      ];

  Future<String> backup(
      SyncMysqlTarget source, String expectedUuid, String directory) async {
    final db = await SyncSessionFactory.connectExplicitMysql(source);
    try {
      await db.query('SET NAMES utf8mb4');
      await _identity(db, source.database, expectedUuid);
      await _authorize(db);
      await db.query('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ');
      await db.query('START TRANSACTION WITH CONSISTENT SNAPSHOT');
      try {
        final archive = <String, Object?>{
          'manifest_id': 'mysql_primary_sync_v1',
          'format_version': 1,
          'protocol_version': protocolVersion,
          'schema_version': schemaVersion,
          'source_database': source.database,
          'database_uuid': expectedUuid,
          'tables': <Object?>[]
        };
        final entries = archive['tables'] as List<Object?>;
        for (final table in tables) {
          final engine = await db.query(
              'SELECT ENGINE FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ?',
              [table]);
          if (engine.length != 1 ||
              engine.single[0]?.toString().toLowerCase() != 'innodb') {
            throw SyncProtocolException(
                'schema_mismatch', '$table 缺失或不支持一致性快照');
          }
          final create =
              (await db.query('SHOW CREATE TABLE `${_identifier(table)}`'))
                  .single[1] as String;
          _validateCreate(table, create);
          final names = (await db.query(
                  'SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? ORDER BY ORDINAL_POSITION',
                  [table]))
              .map((r) => r[0] as String)
              .toList();
          final encoded = await _readRows(db, table, names);
          encoded.sort((a, b) => canonicalJson(a).compareTo(canonicalJson(b)));
          entries.add({
            'name': table,
            'create_sql': create,
            'columns': names,
            'rows': encoded
          });
        }
        await _identity(db, source.database, expectedUuid);
        await db.query('COMMIT');
        final file = File(await nextBackupFilePath(
            directory, 'primary', DateTime.now(),
            extension: '.json'));
        await file.parent.create(recursive: true);
        final bytes = utf8.encode(jsonEncode(archive));
        await file.writeAsBytes(bytes, flush: true);
        await File('${file.path}.manifest.json').writeAsString(
            jsonEncode({
              'manifest_id': 'mysql_primary_sync_v1',
              'database_uuid': expectedUuid,
              'schema_version': schemaVersion,
              'protocol_version': protocolVersion,
              'sha256': sha256Hex(bytes),
              'size_bytes': bytes.length,
              'tables': [for (final entry in entries) (entry as Map)['name']],
            }),
            flush: true);
        await inspect(file.path);
        return file.path;
      } catch (_) {
        await db.query('ROLLBACK');
        rethrow;
      }
    } finally {
      await db.close();
    }
  }

  Future<Map<String, Object?>> inspect(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final manifest =
        jsonDecode(await File('$filePath.manifest.json').readAsString());
    final raw = jsonDecode(utf8.decode(bytes));
    if (manifest is! Map ||
        raw is! Map ||
        manifest['sha256'] != sha256Hex(bytes) ||
        manifest['size_bytes'] != bytes.length ||
        raw['manifest_id'] != 'mysql_primary_sync_v1' ||
        raw['format_version'] != 1 ||
        raw['protocol_version'] != protocolVersion ||
        raw['schema_version'] != schemaVersion ||
        manifest['manifest_id'] != 'mysql_primary_sync_v1' ||
        manifest['schema_version'] != schemaVersion ||
        manifest['protocol_version'] != protocolVersion ||
        manifest['database_uuid'] != raw['database_uuid']) {
      throw SyncProtocolException('validation', '主库备份哈希、身份或协议无效');
    }
    validateHexId(raw['database_uuid'] as String, 'database_uuid');
    final entries = raw['tables'];
    if (entries is! List ||
        entries.length != tables.length ||
        canonicalJson(entries.map((e) => (e as Map)['name']).toList()) !=
            canonicalJson(tables)) {
      throw SyncProtocolException('validation', '备份业务表或协议表不完整');
    }
    for (final entry in entries) {
      if (entry is! Map ||
          entry['name'] is! String ||
          entry['create_sql'] is! String ||
          entry['columns'] is! List ||
          entry['rows'] is! List) {
        throw SyncProtocolException('validation', '备份表格式错误');
      }
      _validateCreate(entry['name'] as String, entry['create_sql'] as String);
      final columns = entry['columns'] as List;
      if (columns.isEmpty || columns.toSet().length != columns.length) {
        throw SyncProtocolException('validation', '备份列重复或缺失');
      }
      for (final column in columns) {
        _identifier(column as String);
      }
      for (final row in entry['rows'] as List) {
        if (row is! List || row.length != columns.length) {
          throw SyncProtocolException('validation', '备份行列数错误');
        }
        for (final value in row) {
          _decode(value);
        }
      }
    }
    final meta =
        entries.cast<Map>().singleWhere((e) => e['name'] == 'app_sync_meta');
    final metaRows = meta['rows'] as List;
    final metaColumns = meta['columns'] as List;
    if (metaRows.length != 1 ||
        !metaColumns.contains('database_uuid') ||
        (metaRows.single as List)[metaColumns.indexOf('database_uuid')] !=
            raw['database_uuid']) {
      throw SyncProtocolException(
          'identity_mismatch', '备份内部元数据身份与 manifest 不符');
    }
    return Map<String, Object?>.from(raw);
  }

  Future<Map<String, Object?>> restoreToEmptyIsolatedDatabase(
      {required String filePath,
      required SyncMysqlTarget target,
      required SyncMysqlTarget activeSource,
      required String typedConfirmation}) async {
    if (typedConfirmation != 'RESTORE ${target.database}' ||
        target.database == activeSource.database ||
        !RegExp(r'^[a-zA-Z0-9_]+_restore_[a-zA-Z0-9_]+$')
            .hasMatch(target.database)) {
      throw SyncProtocolException(
          'validation', '仅允许明确命名为 *_restore_* 的空隔离库，且必须逐字确认，禁止恢复当前主库');
    }
    final archive = await inspect(filePath);
    final authority =
        await SyncSessionFactory.connectExplicitMysql(activeSource);
    try {
      await _authorize(authority);
    } finally {
      await authority.close();
    }
    if (target.database == archive['source_database']) {
      throw SyncProtocolException('validation', '不能覆盖备份来源库');
    }
    final db = await SyncSessionFactory.connectExplicitMysql(target);
    final newUuid = newSyncHexId();
    try {
      await db.query('SET NAMES utf8mb4');
      final identity = await db.query('SELECT DATABASE()');
      if (identity.single[0] != target.database ||
          (await db.query('SHOW FULL TABLES')).isNotEmpty) {
        throw SyncProtocolException('not_ready', '目标身份不符或不是空库，未执行恢复');
      }
      await db.query('SELECT GET_LOCK(?, 5)',
          ['dentist_restore_${target.database}']).then((rows) {
        if (rows.single[0] != 1) {
          throw SyncProtocolException('not_ready', '无法取得隔离恢复锁');
        }
      });
      if ((await db.query('SHOW FULL TABLES')).isNotEmpty) {
        throw SyncProtocolException('not_ready', '隔离目标已经变化');
      }
      final entries = archive['tables'] as List;
      // DDL is not transactional. A failed target is left isolated for inspection.
      await db.query('SET FOREIGN_KEY_CHECKS = 0');
      for (final entry in entries) {
        await db.query((entry as Map)['create_sql'] as String);
      }
      await db.query('SET FOREIGN_KEY_CHECKS = 1');
      await db.query('START TRANSACTION');
      try {
        for (final entry in entries.cast<Map>()) {
          final name = _identifier(entry['name'] as String);
          final columns = (entry['columns'] as List).cast<String>();
          final sql =
              'INSERT INTO `$name` (${columns.map((c) => '`${_identifier(c)}`').join(',')}) VALUES (${List.filled(columns.length, '?').join(',')})';
          for (final row in entry['rows'] as List) {
            await db.query(sql, (row as List).map(_decode).toList());
          }
        }
        // Check every declared FK before the restored database receives a new identity.
        for (final table in SyncTableRegistry.instance.tables) {
          for (final fk in table.foreignKeys) {
            final condition = [
              for (var i = 0; i < fk.columns.length; i++)
                'p.`${fk.refColumns[i]}` = c.`${fk.columns[i]}`'
            ].join(' AND ');
            final nonNull =
                fk.columns.map((c) => 'c.`$c` IS NOT NULL').join(' AND ');
            final missing = await db.query(
                'SELECT 1 FROM `${table.name}` c WHERE $nonNull AND NOT EXISTS (SELECT 1 FROM `${fk.refTable}` p WHERE $condition) LIMIT 1');
            if (missing.isNotEmpty) {
              throw SyncProtocolException('validation', '恢复外键校验失败');
            }
          }
        }
        await _identity(
            db, target.database, archive['database_uuid'] as String);
        for (final entry in entries.cast<Map>()) {
          final table = _identifier(entry['name'] as String);
          final columns = (entry['columns'] as List).cast<String>();
          final expectedRows = (entry['rows'] as List).cast<List>();
          final actualRows = await _readRows(db, table, columns);
          actualRows
              .sort((a, b) => canonicalJson(a).compareTo(canonicalJson(b)));
          if (canonicalJson(actualRows) != canonicalJson(expectedRows)) {
            throw SyncProtocolException('validation', '$table 恢复逐字段核对失败');
          }
        }
        await db.query(
            'UPDATE app_sync_meta SET database_uuid = ? WHERE singleton_id = 1',
            [newUuid]);
        await db.query('COMMIT');
      } catch (_) {
        await db.query('ROLLBACK');
        rethrow;
      }
      final report = <String, Object?>{
        'source_uuid': archive['database_uuid'],
        'new_database_uuid': newUuid,
        'target_database': target.database,
        'business_ids_preserved': true,
        'verified': true
      };
      await File('$filePath.restore_$newUuid.json')
          .writeAsString(jsonEncode(report), flush: true);
      return report;
    } finally {
      await db.close();
    }
  }

  Future<void> _authorize(MySqlConnection db) async {
    final rows =
        await db.query('SELECT role FROM users WHERE id = ?', [actorUserId]);
    if (rows.length != 1 || rows.single[0]?.toString() != 'admin') {
      throw SyncProtocolException('permission_denied', '完整主库备份恢复仅允许管理员');
    }
  }

  Future<void> _identity(
      MySqlConnection db, String database, String uuid) async {
    if ((await db.query('SELECT DATABASE()')).single[0] != database) {
      throw SyncProtocolException('identity_mismatch', '连接的数据库不符');
    }
    final rows = await db.query(
        'SELECT database_uuid,protocol_version,schema_version FROM app_sync_meta WHERE singleton_id = 1');
    if (rows.length != 1 ||
        rows.single[0] != uuid ||
        rows.single[1] != protocolVersion ||
        rows.single[2] != schemaVersion) {
      throw SyncProtocolException('identity_mismatch', '主库身份或协议不符');
    }
  }

  String _identifier(String name) {
    if (!RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$').hasMatch(name)) {
      throw SyncProtocolException('validation', '无效标识符');
    }
    return name;
  }

  void _validateCreate(String name, String sql) {
    final scan = sql.replaceAll(
        RegExp(r'ON DELETE (CASCADE|RESTRICT|SET NULL|NO ACTION)',
            caseSensitive: false),
        '');
    if (!tables.contains(name) ||
        !sql.startsWith('CREATE TABLE `${_identifier(name)}` (') ||
        RegExp(r';|/\*|--|\b(DROP|TRUNCATE|ALTER|INSERT|DELETE|TRIGGER|PROCEDURE|OUTFILE|INFILE)\b',
                caseSensitive: false)
            .hasMatch(scan) ||
        RegExp(r'REFERENCES\s+`[^`]+`\s*\.', caseSensitive: false)
            .hasMatch(sql)) {
      throw SyncProtocolException('validation', '备份建表定义包含未允许的内容');
    }
  }

  Object? _encode(Object? value) {
    if (value is Blob) return {'base64': base64Encode(value.toBytes())};
    if (value is double) {
      if (!value.isFinite) throw SyncProtocolException('validation', '备份数值非法');
      return {'float': value.toString()};
    }
    if (value == null || value is String || value is num) return value;
    throw SyncProtocolException('validation', '备份遇到未定义的值类型');
  }

  Future<List<List<Object?>>> _readRows(
      MySqlConnection db, String table, List<String> columns) async {
    final info = await db.query(
        'SELECT COLUMN_NAME,DATA_TYPE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ?',
        [table]);
    final types = {for (final row in info) row[0] as String: row[1]};
    final projection = columns.map((column) {
      final name = _identifier(column);
      return const {
        'decimal',
        'numeric',
        'date',
        'datetime',
        'timestamp',
        'time'
      }.contains(types[name])
          ? 'CAST(`$name` AS CHAR) AS `$name`'
          : '`$name`';
    }).join(',');
    final rows =
        await db.query('SELECT $projection FROM `${_identifier(table)}`');
    return [
      for (final row in rows) [for (final name in columns) _encode(row[name])]
    ];
  }

  Object? _decode(Object? value) {
    if (value is Map && value.length == 1 && value['float'] is String) {
      final number = double.tryParse(value['float'] as String);
      if (number == null || !number.isFinite) {
        throw SyncProtocolException('validation', '备份数值非法');
      }
      return number;
    }
    if (value is Map && value.length == 1 && value['base64'] is String) {
      return base64Decode(value['base64'] as String);
    }
    if (value == null || value is String || value is num) return value;
    throw SyncProtocolException('validation', '无效备份值');
  }
}
