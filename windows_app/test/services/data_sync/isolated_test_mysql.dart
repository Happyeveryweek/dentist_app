import 'dart:io';

import 'package:dentist_app_windows/services/data_sync/mysql_primary_store.dart';
import 'package:dentist_app_windows/services/data_sync/isolated_sync_test_environment.dart';
import 'package:dentist_app_windows/services/data_sync/sync_table_registry.dart';
import 'package:mysql1/mysql1.dart';
import 'package:path/path.dart' as path;

/// 测试库入口。只允许 dental_clinic_test，不读取正式库里的业务数据。
class IsolatedTestMysql {
  IsolatedTestMysql._();

  static const databaseName = 'dental_clinic_test';
  static const blockedDatabaseName = 'dental_clinic';
  static const databaseUuid = 'c0ffee00c0ffee00c0ffee00c0ffee00';

  static Future<GuardedTestConnection> open() async {
    final credentials = await _credentials();
    MySqlConnection connection;
    try {
      connection = await MySqlConnection.connect(
        ConnectionSettings(
          host: credentials.host,
          port: credentials.port,
          user: credentials.user,
          password: credentials.password,
          db: databaseName,
        ),
      );
    } catch (error) {
      throw StateError(_safeError('连接 $databaseName 失败', error, credentials));
    }
    final guarded = GuardedTestConnection(connection, credentials.password);
    try {
      await guarded.assertCurrentDatabase();
    } catch (error) {
      await connection.close();
      rethrow;
    }
    return guarded;
  }

  static String businessTableSql(SyncTable table) {
    final lines = <String>[];
    for (final column in table.columns) {
      final buffer = StringBuffer('`${column.name}` ${column.mysqlType}');
      if (column.primaryKey) {
        buffer.write(' NOT NULL AUTO_INCREMENT');
      } else {
        buffer.write(column.nullable ? ' NULL' : ' NOT NULL');
        final defaultSql = column.defaultSql;
        if (defaultSql != null && defaultSql.isNotEmpty) {
          buffer.write(' DEFAULT ${_defaultSql(defaultSql)}');
        }
      }
      lines.add(buffer.toString());
    }
    final primary = table.columns.where((column) => column.primaryKey);
    lines.add(
      'PRIMARY KEY (${primary.map((column) => '`${column.name}`').join(', ')})',
    );
    for (final foreignKey in table.foreignKeys) {
      lines.add(
        'CONSTRAINT `fk_${table.name}_${foreignKey.columns.join('_')}` '
        'FOREIGN KEY (${foreignKey.columns.map((column) => '`$column`').join(', ')}) '
        'REFERENCES `${foreignKey.refTable}` '
        '(${foreignKey.refColumns.map((column) => '`$column`').join(', ')})',
      );
    }
    for (final index in table.indexes) {
      final unique = index.unique ? 'UNIQUE ' : '';
      lines.add(
        '${unique}KEY `${index.name}` '
        '(${index.columns.map((column) => '`$column`').join(', ')})',
      );
    }
    return 'CREATE TABLE `${table.name}` (\n${lines.join(',\n')}\n) '
        'ENGINE=InnoDB DEFAULT CHARSET=utf8mb4';
  }

  static Future<void> prepareFixture(GuardedTestConnection database) async {
    await database.assertCurrentDatabase();
    final metaTables = await database.query(
        "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'app_sync_meta'");
    if (metaTables.isNotEmpty) {
      final identity =
          await database.query('SELECT singleton_id FROM app_sync_meta');
      if (identity.isNotEmpty) await _verifyIdentity(database);
    }
    final registry = SyncTableRegistry.instance;
    for (final table in registry.replicationOrder) {
      await _createOrCompare(
        database,
        table.name,
        businessTableSql(table),
        table.columns.map((column) => column.name).toList(),
      );
    }
    final migration = await File(
      path.normalize(
        '../docs/migrations/mysql_primary_sync_v1/migration.sql',
      ),
    ).readAsString();
    for (final statement in _statements(migration)) {
      final name = _createTableName(statement);
      if (name == null) {
        throw StateError('迁移脚本含非建表语句，已停止');
      }
      await _createOrCompare(database, name, statement, const []);
    }
    await _ensureSyntheticAdmin(database);
    await _baselineIfNeeded(database);
    await _verifyIdentity(database);
  }

  static String _defaultSql(String raw) {
    if (raw == 'CURRENT_TIMESTAMP') return raw;
    if (RegExp(r'^-?\d+(\.\d+)?$').hasMatch(raw)) return raw;
    return "'${raw.replaceAll("'", "''")}'";
  }

  static Future<void> _createOrCompare(
    GuardedTestConnection database,
    String table,
    String createSql,
    List<String> expectedColumns,
  ) async {
    final existing = await database.query(
      'SELECT COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_KEY '
      'FROM information_schema.COLUMNS '
      'WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? '
      'ORDER BY ORDINAL_POSITION',
      [table],
    );
    if (existing.isEmpty) {
      await database.query(createSql);
      return;
    }
    // Compare every column in both business and protocol tables. MySQL integer
    // display widths vary by server version; they do not change the type.
    String normalizeType(String value) => value
        .toLowerCase()
        .replaceAllMapped(
            RegExp(r'\b(tinyint|smallint|mediumint|int|bigint)\(\d+\)'),
            (m) => m.group(1)!)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final definitions = <String, String>{};
    for (final line in createSql.split('\n')) {
      final match = RegExp(
              r'^\s*`?([a-z_][a-z0-9_]*)`?\s+((?:tinyint|int|bigint|varchar|char|text|longtext|mediumtext|datetime|date|time|decimal|blob|longblob|mediumblob|double|float|boolean|json)(?:\([^)]*\))?)(.*)',
              caseSensitive: false)
          .firstMatch(line);
      if (match != null) {
        definitions[match.group(1)!] = '${match.group(2)}${match.group(3)}';
      }
    }
    final names =
        expectedColumns.isEmpty ? definitions.keys.toList() : expectedColumns;
    final actual = [for (final row in existing) row['COLUMN_NAME'].toString()];
    if (!_same(actual, names)) {
      throw StateError('测试库表 $table 的列与 manifest 不一致，未修改');
    }
    for (final row in existing) {
      final name = row['COLUMN_NAME'].toString();
      final definition = definitions[name];
      if (definition == null) throw StateError('无法核对 $table.$name，已停止');
      final type = RegExp(r'^([a-z]+(?:\([^)]*\))?)', caseSensitive: false)
          .firstMatch(definition)!
          .group(1)!;
      final nullable = !definition.toUpperCase().contains('NOT NULL') &&
          !definition.toUpperCase().contains('PRIMARY KEY');
      if (normalizeType(row['COLUMN_TYPE'].toString()) != normalizeType(type) ||
          (row['IS_NULLABLE'] == 'YES') != nullable) {
        throw StateError(
            '测试库表 $table.$name 的类型或空值约束不一致（${row['COLUMN_TYPE']}/$type），未修改');
      }
    }
    final engines = await database.query(
        'SELECT ENGINE FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ?',
        [table]);
    if (engines.single['ENGINE'].toString().toLowerCase() != 'innodb') {
      throw StateError('测试表 $table 不是 InnoDB，已停止');
    }
  }

  static bool _same(List<String> actual, List<String> expected) {
    for (var i = 0; i < actual.length; i++) {
      if (actual[i] != expected[i]) return false;
    }
    return true;
  }

  static Future<void> _ensureSyntheticAdmin(
    GuardedTestConnection database,
  ) async {
    final existing = await database.query(
      'SELECT id FROM users WHERE username = ?',
      ['sync-test-admin'],
    );
    if (existing.isNotEmpty) return;
    await database.query(
      'INSERT INTO users ('
      'username, email, password, role, doctor, created_at, updated_at'
      ') VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        'sync-test-admin',
        'sync-test-admin@example.test',
        'pbkdf2_sha256\$1\$aa\$bb',
        'admin',
        '会话医生',
        '2026-10-18 09:00:00',
        '2026-10-18 09:00:00',
      ],
    );
  }

  static Future<void> _baselineIfNeeded(GuardedTestConnection database) async {
    final meta = await database.query(
      'SELECT database_uuid, protocol_version, schema_version '
      'FROM app_sync_meta WHERE singleton_id = 1',
    );
    if (meta.isNotEmpty) return;
    final baseline = await File(
      path.normalize(
        '../docs/migrations/mysql_primary_sync_v1/baseline.sql',
      ),
    ).readAsString();
    final partial = await database
        .query('SELECT COUNT(*) AS total FROM app_sync_row_state');
    if (partial.single['total'] != 0) {
      throw StateError('检测到未激活的部分 baseline，需审查，未覆盖');
    }
    final sql = baseline.replaceAll(':database_uuid', databaseUuid);
    await database.query('START TRANSACTION');
    try {
      for (final statement in _statements(sql)) {
        if (statement.startsWith('INSERT INTO app_sync_meta')) {
          await database.query(
            'INSERT INTO app_sync_meta ('
            'singleton_id, database_uuid, protocol_version, schema_version, '
            'current_revision, activated_at'
            ') VALUES (1, ?, 1, 1, 1, UTC_TIMESTAMP())',
            [databaseUuid],
          );
          continue;
        }
        await database.query(statement);
      }
      await database.query('COMMIT');
    } catch (_) {
      await database.query('ROLLBACK');
      rethrow;
    }
  }

  static Future<void> _verifyIdentity(GuardedTestConnection database) async {
    await database.assertCurrentDatabase();
    final rows = await database.query(
      'SELECT database_uuid, protocol_version, schema_version '
      'FROM app_sync_meta WHERE singleton_id = 1',
    );
    if (rows.length != 1) {
      throw StateError('测试库 meta 不是一行，已停止');
    }
    final row = rows.single;
    if (row['database_uuid'].toString() != databaseUuid ||
        row['protocol_version'] != 1 ||
        row['schema_version'] != 1) {
      throw StateError('测试库身份或协议版本不符，已停止且未覆盖');
    }
  }

  static String? _createTableName(String statement) {
    final match = RegExp(
      r'^CREATE TABLE\s+`?([A-Za-z0-9_]+)`?',
      caseSensitive: false,
    ).firstMatch(statement);
    return match?.group(1);
  }

  static List<String> _statements(String source) {
    final withoutComments = source
        .split('\n')
        .where((line) => !line.trim().startsWith('--'))
        .join('\n');
    return [
      for (final part in withoutComments.split(';'))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  static Future<_Credentials> _credentials() async {
    final target = await IsolatedSyncTestEnvironment.readTarget();
    return _Credentials(
        host: target.host,
        port: target.port,
        user: target.user,
        password: target.password,
        database: databaseName);
  }

  static String _safeError(
    String message,
    Object error,
    _Credentials credentials,
  ) {
    final text = error.toString().replaceAll(credentials.password, '******');
    return '$message: $text';
  }
}

class GuardedTestConnection {
  GuardedTestConnection(this.connection, this._password);

  final MySqlConnection connection;
  final String _password;

  Future<void> assertCurrentDatabase() async {
    final rows = await connection.query(
      'SELECT DATABASE() AS current_database',
    );
    final current = rows.isEmpty ? null : rows.first['current_database'];
    if (current?.toString() != IsolatedTestMysql.databaseName) {
      throw StateError('当前库不是 ${IsolatedTestMysql.databaseName}，已停止');
    }
  }

  Future<Results> query(String sql, [List<Object?>? values]) async {
    _reject(sql);
    await assertCurrentDatabase();
    try {
      return await connection.query(sql, values);
    } catch (error) {
      final text = error.toString().replaceAll(_password, '******');
      throw StateError('测试库语句失败: $text');
    }
  }

  Future<void> close() => connection.close();

  void _reject(String sql) {
    final lowered = sql.toLowerCase();
    if (RegExp(r'\buse\b').hasMatch(lowered) ||
        RegExp(r'\bdrop\s+database\b').hasMatch(lowered) ||
        RegExp(r'\bcreate\s+database\b').hasMatch(lowered) ||
        RegExp(r'\btruncate\b').hasMatch(lowered) ||
        RegExp(r'\bdrop\s+table\b').hasMatch(lowered)) {
      throw StateError('测试语句试图切换、清空或删除对象，已停止');
    }
    if (RegExp(r'\bdental_clinic\b').hasMatch(lowered)) {
      throw StateError('测试语句指向正式库名，已停止');
    }
    final dotted = RegExp(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*\.\s*`?[A-Za-z_]');
    for (final match in dotted.allMatches(sql)) {
      final schema = match.group(1);
      if (schema == 'information_schema') continue;
      throw StateError('测试语句含跨库限定名，已停止');
    }
  }
}

class _Credentials {
  _Credentials({
    required this.host,
    required this.port,
    required this.user,
    required this.password,
    required this.database,
  });

  final String host;
  final int port;
  final String user;
  final String password;
  final String? database;
}

MysqlPrimaryStore testPrimaryStore(GuardedTestConnection database) {
  return MysqlPrimaryStore(
    connection: database.connection,
    registry: SyncTableRegistry.instance,
    databaseUuid: IsolatedTestMysql.databaseUuid,
    expectedDatabase: IsolatedTestMysql.databaseName,
  );
}
