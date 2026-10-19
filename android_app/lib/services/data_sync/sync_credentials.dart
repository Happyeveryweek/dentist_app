import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../models/database_config.dart';
import '../../utils/app_paths.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';

/// 正式切换时只迁移同一 MySQL 目标的既有凭据，不在 v2 文件保存密码。
Future<String> readMysqlSyncCredential(String reference) async {
  const storage = FlutterSecureStorage();
  final stored = await storage.read(key: reference);
  if (stored != null && stored.isNotEmpty) return stored;
  if (reference != SyncConfigurationService.credentialReference) {
    throw SyncProtocolException('not_ready', '同步凭据不存在，请在全局数据源中保存连接配置');
  }

  final profile =
      await SyncConfigurationStore(await AppPaths.configDirectory).read();
  final target = profile?['mysql'];
  if (profile?['selected_source'] != 'mysql_primary' ||
      target is! Map ||
      target['password_ref'] != reference) {
    throw SyncProtocolException('not_ready', '同步凭据缺少对应的主库配置');
  }
  final legacy = (await DatabaseConfig.loadConfig()).mysql;
  if (legacy.host.trim() != target['host'] ||
      int.tryParse(legacy.port) != target['port'] ||
      legacy.database != target['database'] ||
      legacy.username != target['user'] ||
      legacy.password.isEmpty) {
    throw SyncProtocolException(
        'not_ready', '旧连接与当前主库不一致，请在全局数据源中保存当前主库密码');
  }
  await storage.write(key: reference, value: legacy.password);
  return legacy.password;
}
