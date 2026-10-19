import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'sync_protocol.dart';

class MigrationCheck {
  MigrationCheck({
    required this.migrationId,
    required this.files,
    required this.dangerous,
    required this.checksums,
  });

  final String migrationId;
  final List<String> files;
  final List<String> dangerous;
  final Map<String, String> checksums;

  bool get passes => dangerous.isEmpty && files.isNotEmpty;
}

class SchemaMigrationService {
  MigrationCheck dryRun(Directory directory) {
    const names = [
      'preflight.sql',
      'migration.sql',
      'baseline.sql',
      'verify.sql',
    ];
    final dangerous = <String>[];
    final checksums = <String, String>{};
    for (final name in names) {
      final file = File('${directory.path}/$name');
      if (!file.existsSync()) {
        throw SyncProtocolException('schema_mismatch', '缺少迁移文件 $name');
      }
      final text = file.readAsStringSync();
      if (text.contains('DROP ') ||
          text.contains('TRUNCATE ') ||
          text.contains('DELETE FROM patients') ||
          text.contains('DELETE FROM users')) {
        dangerous.add(name);
      }
      checksums[name] = sha256.convert(utf8.encode(text)).toString();
    }
    return MigrationCheck(
      migrationId: migrationId,
      files: names,
      dangerous: dangerous,
      checksums: checksums,
    );
  }

  Never executeAgainstRealDatabase() {
    throw SyncProtocolException('not_ready', '真实库迁移必须先取得确认，此入口拒绝执行');
  }

  /// 在内存目录上执行迁移语句：建表、重复执行、中断续跑和 baseline。
  /// 这不是连接生产库，也不扫描关键字充当通过。
  MigrationRehearsal rehearse(
    Directory directory, {
    Map<String, List<Map<String, Object?>>> businessRows = const {},
    String databaseUuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  }) {
    final scripts = _readScripts(directory);
    final catalog = MigrationCatalog(businessRows: businessRows);
    catalog.applyScript('migration.sql', scripts['migration.sql']!);
    catalog.applyScript(
      'baseline.sql',
      scripts['baseline.sql']!.replaceAll(':database_uuid', "'$databaseUuid'"),
    );
    final report = catalog.verify();
    return MigrationRehearsal(
      catalog: catalog,
      checksums: {
        for (final entry in scripts.entries)
          entry.key: sha256.convert(utf8.encode(entry.value)).toString(),
      },
      verified: report,
    );
  }

  Map<String, String> _readScripts(Directory directory) {
    const names = ['migration.sql', 'baseline.sql', 'verify.sql'];
    return {
      for (final name in names)
        name: File('${directory.path}/$name').readAsStringSync(),
    };
  }
}

class MigrationRehearsal {
  MigrationRehearsal({
    required this.catalog,
    required this.checksums,
    required this.verified,
  });

  final MigrationCatalog catalog;
  final Map<String, String> checksums;
  final List<String> verified;
}

class MigrationCatalog {
  MigrationCatalog({
    Map<String, List<Map<String, Object?>>> businessRows = const {},
  }) : businessRows = {
         for (final entry in businessRows.entries)
           entry.key: [
             for (final row in entry.value) Map<String, Object?>.from(row),
           ],
       };

  final Map<String, List<String>> tables = {};
  final Map<String, String> appliedScripts = {};
  final Map<String, List<Map<String, Object?>>> businessRows;
  final List<Map<String, Object?>> rowState = [];
  Map<String, Object?>? meta;
  final List<String> statementsApplied = [];

  void applyScript(String name, String sql) {
    final checksum = sha256.convert(utf8.encode(sql)).toString();
    final previous = appliedScripts[name];
    if (previous != null && previous != checksum) {
      throw SyncProtocolException('schema_mismatch', '$name 校验和变化，不能当成同一次迁移');
    }
    final statements = _statements(sql);
    if (previous == checksum && _alreadyComplete(name, statements)) {
      return;
    }
    for (final statement in statements) {
      _applyStatement(statement);
      statementsApplied.add(statement);
    }
    appliedScripts[name] = checksum;
  }

  void applyPartial(String sql, {required int statementCount}) {
    final statements = _statements(sql);
    if (statementCount > statements.length) {
      throw SyncProtocolException('schema_mismatch', '中断位置超出脚本');
    }
    for (var i = 0; i < statementCount; i++) {
      _applyStatement(statements[i]);
    }
  }

  bool _alreadyComplete(String name, List<String> statements) {
    if (name == 'migration.sql') {
      return statements.every((statement) {
        final table = _createTableName(statement);
        return table == null || tables.containsKey(table);
      });
    }
    return meta != null;
  }

  void _applyStatement(String statement) {
    final create = _createTableName(statement);
    if (create != null) {
      final columns = _columns(statement);
      final existing = tables[create];
      if (existing != null) {
        if (existing.join(',') != columns.join(',')) {
          throw SyncProtocolException(
            'schema_mismatch',
            '已存在的 $create 与脚本定义不同',
          );
        }
        return;
      }
      tables[create] = columns;
      return;
    }
    if (statement.startsWith('INSERT INTO app_sync_row_state')) {
      final table = RegExp(
        r"SELECT '([a-z_]+)'",
      ).firstMatch(statement)?.group(1);
      if (table == null) {
        throw SyncProtocolException('schema_mismatch', '无法识别 baseline 表');
      }
      final source = businessRows[table] ?? const <Map<String, Object?>>[];
      for (final row in source) {
        final id = row['id'];
        if (id is! int) {
          throw SyncProtocolException('schema_mismatch', '$table 缺少整数主键');
        }
        rowState.add({
          'table_name': table,
          'record_id': id,
          'revision': 1,
          'is_deleted': 0,
        });
      }
      return;
    }
    if (statement.startsWith('INSERT INTO app_sync_meta')) {
      if (meta != null) {
        throw SyncProtocolException('schema_mismatch', 'meta 已存在，不能重复激活');
      }
      final uuid = RegExp(r"'([0-9a-f]{32})'").firstMatch(statement)?.group(1);
      if (uuid == null) {
        throw SyncProtocolException('schema_mismatch', 'baseline 缺少数据库身份');
      }
      meta = {
        'singleton_id': 1,
        'database_uuid': uuid,
        'protocol_version': 1,
        'schema_version': 1,
        'current_revision': 1,
      };
      return;
    }
    throw SyncProtocolException('schema_mismatch', '迁移排练不能执行未识别语句');
  }

  List<String> verify() {
    const required = [
      'app_sync_meta',
      'app_sync_row_state',
      'app_sync_receipts',
      'app_schema_migrations',
      'clinical_text_templates',
    ];
    for (final name in required) {
      if (!tables.containsKey(name)) {
        throw SyncProtocolException('schema_mismatch', '迁移后缺少 $name');
      }
    }
    if (meta == null || meta!['current_revision'] != 1) {
      throw SyncProtocolException('schema_mismatch', 'baseline 没有写唯一 meta');
    }
    for (final entry in businessRows.entries) {
      final expected = entry.value.length;
      final actual =
          rowState.where((row) => row['table_name'] == entry.key).length;
      if (actual != expected) {
        throw SyncProtocolException('schema_mismatch', '${entry.key} 行状态数量不符');
      }
    }
    return required;
  }
}

List<String> _statements(String sql) {
  final withoutComments = [
    for (final line in sql.split('\n'))
      if (!line.trim().startsWith('--')) line,
  ].join('\n');
  return [
    for (final part in withoutComments.split(';'))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

String? _createTableName(String statement) {
  return RegExp(
    r'^CREATE TABLE ([a-z_]+)',
    caseSensitive: false,
  ).firstMatch(statement)?.group(1);
}

List<String> _columns(String statement) {
  final body = statement.substring(
    statement.indexOf('(') + 1,
    statement.lastIndexOf(')'),
  );
  final columns = <String>[];
  for (final raw in body.split(',')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final upper = line.toUpperCase();
    if (upper.startsWith('PRIMARY ') ||
        upper.startsWith('UNIQUE ') ||
        upper.startsWith('KEY ') ||
        upper.startsWith('CONSTRAINT ')) {
      continue;
    }
    columns.add(line.split(RegExp(r'\s+')).first);
  }
  return columns;
}
