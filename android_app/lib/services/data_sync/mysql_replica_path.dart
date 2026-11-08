import 'dart:io';

import 'package:path/path.dart' as p;

import 'sync_protocol.dart';

/// 文件名只用于识别；完整主库身份仍用于目录隔离和打开时校验。
String mysqlReplicaLabel(String databaseName) {
  var value = databaseName.trim().replaceAll(
    RegExp(r'[<>:"/\\|?*\x00-\x1f]'),
    '_',
  );
  value = value.replaceAll(RegExp(r'[. ]+$'), '');
  if (value.isEmpty) value = 'mysql';
  if (value.length > 48) value = value.substring(0, 48);
  return 'mysql_$value';
}

/// 只读定位已有副本，不移动文件，不创建或重建副本。
/// 同一主库若有多个副本则拒绝猜测，避免遗漏待回传数据。
Future<String> resolveMysqlReplicaPath({
  required String dataDirectory,
  required String databaseUuid,
  String? databaseName,
}) async {
  validateHexId(databaseUuid, 'database_uuid');
  final root = Directory(p.join(dataDirectory, 'mysql_cache'));
  final legacy = p.join(root.path, databaseUuid, 'cache_v1.sqlite');
  final candidates = <String>[];
  if (await File(legacy).exists()) candidates.add(legacy);
  if (await root.exists()) {
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory ||
          !p.basename(entry.path).endsWith('__$databaseUuid')) {
        continue;
      }
      await for (final file in entry.list(followLinks: false)) {
        if (file is File && p.basename(file.path).endsWith('_replica.sqlite')) {
          candidates.add(file.path);
        }
      }
    }
  }
  if (candidates.length > 1) {
    throw SyncProtocolException(
      'identity_mismatch',
      '同一主库发现多个专属副本，已保留全部文件，请核对后再打开',
    );
  }
  if (candidates.isNotEmpty) return candidates.single;
  // 非 MySQL 主库没有数据库名称，沿用原路径协议。
  if (databaseName == null) return legacy;
  return newMysqlReplicaPath(dataDirectory, databaseUuid, databaseName);
}

/// 初始化即使已有旧库，也按新命名规则准备目标，定位旧库仍用上面的入口。
String newMysqlReplicaPath(
  String dataDirectory,
  String databaseUuid,
  String databaseName,
) {
  validateHexId(databaseUuid, 'database_uuid');
  final label = mysqlReplicaLabel(databaseName);
  return p.join(
    dataDirectory,
    'mysql_cache',
    '${label}__$databaseUuid',
    '${label}_replica.sqlite',
  );
}
