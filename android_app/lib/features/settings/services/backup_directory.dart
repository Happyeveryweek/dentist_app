import 'package:flutter/services.dart';

/// Android 系统文件夹授权及备份传输；URI 不作为普通文件路径使用。
class BackupDirectory {
  static const _channel = MethodChannel('dentist_app/backup_directory');

  static Future<T?> invoke<T>(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw BackupDirectoryException(error.message ?? '备份文件夹无法访问，请重新选择');
    } on MissingPluginException {
      throw BackupDirectoryException('文件夹授权功能尚未加载，请完整重启应用');
    }
  }
}

class BackupDirectoryException implements Exception {
  BackupDirectoryException(this.message);
  final String message;
  @override
  String toString() => message;
}
