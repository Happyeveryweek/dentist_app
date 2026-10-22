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
    throw SyncProtocolException('not_ready', '旧连接与当前主库不一致，请在全局数据源中保存当前主库密码');
  }
  await storage.write(key: reference, value: legacy.password);
  return legacy.password;
}

/// 旧 MySQL 连接代码取密码的唯一入口。
///
/// 旧配置的主机/端口/库/账号与全局数据源保存的主库一致时，只用安全存储里的密码；
/// 安全存储还没有时，读一次旧配置明文并迁入安全存储，之后不再读明文。
/// 不一致（或从未用新页面保存过）时才沿用旧配置里的密码。
Future<String> resolveLegacyMysqlPassword(
  MySqlConfig legacy, {
  Future<String?> Function(String key)? readSecure,
  Future<void> Function(String key, String value)? writeSecure,
  Future<Map<String, Object?>?> Function()? readProfile,
}) async {
  const storage = FlutterSecureStorage();
  final read = readSecure ?? (key) => storage.read(key: key);
  final write =
      writeSecure ?? (key, value) => storage.write(key: key, value: value);
  Map<String, Object?>? profile;
  try {
    profile =
        await (readProfile ??
            () async =>
                SyncConfigurationStore(
                  await AppPaths.configDirectory,
                ).read())();
  } catch (_) {
    profile = null;
  }
  final target = profile?['mysql'];
  final reference = target is Map ? target['password_ref'] : null;
  final matches =
      profile?['selected_source'] == 'mysql_primary' &&
      target is Map &&
      reference is String &&
      legacy.host.trim() == target['host'] &&
      int.tryParse(legacy.port.trim()) == target['port'] &&
      legacy.database.trim() == target['database'] &&
      legacy.username.trim() == target['user'];
  if (!matches) return legacy.password;
  final stored = await read(reference);
  if (stored != null && stored.isNotEmpty) return stored;
  if (legacy.password.isEmpty) return '';
  await write(reference, legacy.password);
  return legacy.password;
}
