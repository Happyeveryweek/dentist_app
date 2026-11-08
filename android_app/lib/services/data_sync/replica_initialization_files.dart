import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'sync_protocol.dart';
import 'primary_store.dart';

/// 固定后缀只在已确认的初始化切换期间使用，供中断后恢复。
const replicaBeforeInitializationSuffix = '.before_initialize';

Future<void> validateInitializedReplica(
  String file,
  String databaseUuid, {
  String? deviceId,
}) async {
  final db = await openDatabase(file, readOnly: true, singleInstance: false);
  try {
    final integrity = await db.rawQuery('PRAGMA quick_check');
    if (integrity.length != 1 ||
        integrity.single.values.single != 'ok' ||
        (await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw SyncProtocolException('validation', '新副本完整性校验失败，原副本已保留');
    }
    final rows = await db.query('app_local_sync_state');
    if (rows.length != 1 ||
        rows.single['database_uuid'] != databaseUuid ||
        (deviceId != null && rows.single['device_id'] != deviceId) ||
        rows.single['protocol_version'] != protocolVersion ||
        rows.single['schema_version'] != schemaVersion ||
        rows.single['snapshot_complete'] != 1) {
      throw SyncProtocolException('identity_mismatch', '新副本身份或快照状态不符，原副本已保留');
    }
  } finally {
    await db.close();
  }
}

/// 只清理明确归属的数据库文件；同目录的其他内容不删除。
Future<void> removeInitializedReplicaOriginal(String file) async {
  for (final suffix in ['', '-wal', '-shm', '-journal']) {
    final entry = File('$file$suffix');
    if (await entry.exists()) await entry.delete();
  }
  final parent = File(file).parent;
  if (await parent.exists() && await parent.list().isEmpty) {
    await parent.delete();
  }
}

/// 只在启动打开会话前执行，页面查询路径时不运行恢复。
Future<void> recoverReplicaInitialization(
  String dataDirectory,
  String uuid, {
  String? deviceId,
}) async {
  final root = Directory(p.join(dataDirectory, 'mysql_cache'));
  if (!await root.exists()) return;
  final originals = <File>[];
  final published = <File>[];
  final stages = <Directory>[];
  await for (final entry in root.list(followLinks: false)) {
    if (entry is! Directory) continue;
    final directoryName = p.basename(entry.path);
    if (directoryName.startsWith('.initialize_${uuid}_')) {
      stages.add(entry);
      continue;
    }
    final legacy = directoryName == uuid;
    if (!legacy && !directoryName.endsWith('__$uuid')) continue;
    await for (final file in entry.list(followLinks: false)) {
      if (file is! File) continue;
      final name = p.basename(file.path);
      final before = name.endsWith(replicaBeforeInitializationSuffix);
      final originalName =
          before
              ? name.substring(
                0,
                name.length - replicaBeforeInitializationSuffix.length,
              )
              : name;
      if (legacy
          ? originalName != 'cache_v1.sqlite'
          : !originalName.endsWith('_replica.sqlite')) {
        continue;
      }
      (before ? originals : published).add(file);
    }
  }
  Future<void> clearStages() async {
    for (final stage in stages) {
      await stage.delete(recursive: true);
    }
  }

  if (originals.isEmpty) {
    await clearStages();
    return;
  }
  if (originals.length != 1 || published.length > 1) {
    throw SyncProtocolException(
      'identity_mismatch',
      '初始化中断后发现多个副本，已保留文件，请核对后重试',
    );
  }
  final original = originals.single;
  if (published.isEmpty) {
    final restored = original.path.substring(
      0,
      original.path.length - replicaBeforeInitializationSuffix.length,
    );
    await original.rename(restored);
    await clearStages();
    return;
  }
  await validateInitializedReplica(
    published.single.path,
    uuid,
    deviceId: deviceId,
  );
  final oldSource = original.path.substring(
    0,
    original.path.length - replicaBeforeInitializationSuffix.length,
  );
  if (!p.equals(oldSource, published.single.path)) {
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final sidecar = File('$oldSource$suffix');
      if (await sidecar.exists()) await sidecar.delete();
    }
  }
  await removeInitializedReplicaOriginal(original.path);
  await clearStages();
}

/// 调用方已关闭旧会话。返回 true 表示新库已发布但旧文件清理需启动时重试。
Future<bool> replaceInitializedReplica({
  required String source,
  required String destination,
  required String candidate,
  required String databaseUuid,
  required String deviceId,
  PhaseHook? onPhase,
}) async {
  final original = File(source);
  final previous = File('$source$replicaBeforeInitializationSuffix');
  if (!await original.exists() || await previous.exists()) {
    throw SyncProtocolException('not_ready', '原副本不可替换，已保留现有文件，请完整重启后重试');
  }
  if (!p.equals(source, destination) &&
      await FileSystemEntity.type(destination, followLinks: false) !=
          FileSystemEntityType.notFound) {
    throw SyncProtocolException('identity_mismatch', '新副本位置已存在，拒绝覆盖其他文件');
  }
  final db = await openDatabase(source, singleInstance: false);
  try {
    final checkpoint = await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    if (checkpoint.length != 1 || checkpoint.single['busy'] != 0) {
      throw SyncProtocolException('not_ready', '原副本仍有活动连接，请完整重启后重试');
    }
  } finally {
    await db.close();
  }
  for (final suffix in ['-wal', '-journal']) {
    final sidecar = File('$source$suffix');
    if (await sidecar.exists() && await sidecar.length() != 0) {
      throw SyncProtocolException('not_ready', '原副本尚未安全关闭，未替换文件');
    }
  }
  await File(destination).parent.create(recursive: true);
  await original.rename(previous.path);
  var installed = false;
  try {
    await onPhase?.call('before_install');
    await File(candidate).rename(destination);
    installed = true;
    await onPhase?.call('after_install');
    await validateInitializedReplica(
      destination,
      databaseUuid,
      deviceId: deviceId,
    );
  } catch (_) {
    if (installed) await File(destination).delete();
    await previous.rename(source);
    rethrow;
  }
  try {
    // 这些附属文件已在关库后确认不含待落盘内容。
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final sidecar = File('$source$suffix');
      if (await sidecar.exists()) await sidecar.delete();
    }
    await removeInitializedReplicaOriginal(previous.path);
    return false;
  } on FileSystemException {
    return true;
  }
}
