import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

bool isBackupFileName(String name, String prefix) =>
    RegExp('^${prefix}_\\d{8}_\\d{6}(?:_\\d{2,})?\\.sqlite\$').hasMatch(name);

/// 使用本地备份时间；同秒重名时递增序号，连同配套文件一起检查。
Future<String> nextBackupFilePath(
  String directory,
  String prefix,
  DateTime createdAt, {
  Set<String> reservedNames = const {},
}) async {
  final base = '${prefix}_${DateFormat('yyyyMMdd_HHmmss').format(createdAt)}';
  for (var index = 0; ; index++) {
    final suffix = index == 0 ? '' : '_${index.toString().padLeft(2, '0')}';
    final name = '$base$suffix.sqlite';
    if (reservedNames.contains(name) ||
        reservedNames.contains('$name.manifest.json') ||
        reservedNames.contains('$name.meta.json') ||
        reservedNames.contains(p.basenameWithoutExtension(name))) {
      continue;
    }
    final file = p.join(directory, name);
    var occupied =
        await FileSystemEntity.type(
          p.join(directory, p.basenameWithoutExtension(name)),
        ) !=
        FileSystemEntityType.notFound;
    for (final extra in ['', '.manifest.json', '.meta.json']) {
      if (await FileSystemEntity.type('$file$extra') !=
          FileSystemEntityType.notFound) {
        occupied = true;
        break;
      }
    }
    if (!occupied) return file;
  }
}
