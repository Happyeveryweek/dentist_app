import 'dart:io';
import 'package:path/path.dart' as p;
import 'sync_protocol.dart';

/// 同目录临时写入、校验完整后发布整组；失败只清理本次临时目录。
Future<String> publishBackupBundle({
  required String archive,
  required List<File> companions,
  required String directory,
  required String outputName,
}) async {
  final destination = p.join(directory, p.basenameWithoutExtension(outputName));
  await Directory(directory).create(recursive: true);
  if (await FileSystemEntity.type(destination) !=
      FileSystemEntityType.notFound) {
    throw StateError('备份文件夹已存在，拒绝覆盖');
  }
  final pending = await Directory(directory).createTemp('.backup_pending_');
  try {
    for (final source in companions) {
      final suffix = source.path.substring(archive.length);
      final copy = File(p.join(pending.path, '$outputName$suffix'));
      await source.copy(copy.path);
      if (sha256Hex(await copy.readAsBytes()) !=
          sha256Hex(await source.readAsBytes())) {
        throw StateError('备份复制后的哈希校验失败');
      }
    }
    if (await FileSystemEntity.type(destination) !=
        FileSystemEntityType.notFound) {
      throw StateError('备份文件夹已存在，拒绝覆盖');
    }
    await pending.rename(destination);
    return p.join(destination, outputName);
  } finally {
    if (await pending.exists()) await pending.delete(recursive: true);
  }
}
