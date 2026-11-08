import 'package:flutter/services.dart';

/// Android 系统文件夹授权及备份传输；URI 不作为普通文件路径使用。
class BackupDirectory {
  static const _channel = MethodChannel('dentist_app/backup_directory');

  /// 仅生成展示路径；备份读写仍使用系统授权 URI，不转换为文件系统路径。
  static String displayTreePath(String value, {String? label}) {
    final uri = Uri.tryParse(value);
    if (uri != null &&
        uri.authority == 'com.android.externalstorage.documents') {
      final segments = uri.pathSegments;
      final tree = segments.indexOf('tree');
      if (tree >= 0 && tree + 1 < segments.length) {
        final documentId = segments[tree + 1];
        final colon = documentId.indexOf(':');
        if (colon > 0) {
          final volume = documentId.substring(0, colon);
          final relative = documentId.substring(colon + 1);
          final root = volume == 'primary' ? '内部共享存储' : '外部存储（$volume）';
          return relative.isEmpty ? root : '$root/$relative';
        }
      }
    }
    // 其他提供方的文档 ID 是不透明标识；展示完整 URI，避免伪造物理路径。
    return label == null || label.isEmpty ? value : '$label（$value）';
  }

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
