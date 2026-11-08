import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../models/backup_log.dart';
import '../../providers/settings_provider.dart';
import 'database_targets.dart';
import 'patient_sync_session.dart';
import 'primary_archive_service.dart';
import 'replica_backup_service.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'sync_session_factory.dart';
import 'backup_file_name.dart';
import 'backup_bundle.dart';

class TargetBackupResult {
  TargetBackupResult(this.batchId, this.files, this.failures);
  final String batchId;
  final List<String> files;
  final Map<String, String> failures;
  bool get success => files.isNotEmpty;
  bool get partial => success && failures.isNotEmpty;
}

/// Manual and automatic backup share one snapshot, lock and target dispatcher.
class TargetBackupService {
  static bool _running = false;
  static Future<TargetBackupResult> backup(SettingsProvider settings,
      {bool automatic = false}) async {
    if (_running) throw StateError('已有备份正在执行，请稍候');
    final target = settings.backupTargetV2;
    if (target == null) throw StateError('请先确认备份对象，原目录和自动备份设置已保留');
    _running = true;
    final batch = newSyncHexId();
    final createdAt = DateTime.now();
    String? backupIdentity;
    Directory? staging;
    try {
      final info = await DatabaseTargets.resolve(target,
          standalonePath: settings.sqliteDbPath);
      backupIdentity = info.identity;
      if (!info.available) throw StateError(info.unavailable ?? '对象不可用');
      final directories = <String, String>{};
      for (final dir in [settings.backupPath, settings.backupPath2]) {
        if (dir.trim().isNotEmpty) {
          final normalized = p.normalize(p.absolute(dir.trim()));
          directories[normalized.toLowerCase()] = normalized;
        }
      }
      if (directories.isEmpty) throw StateError('请至少设置一个备份目录');
      staging = await Directory.systemTemp.createTemp('dentist_backup_');
      final String archive;
      final session = SyncRuntime.instance.session;
      switch (target) {
        case BackupTarget.mysqlPrimary:
          if (session is! PatientSyncSession ||
              !session.authenticatedForMaintenance ||
              info.identity != '${target.value}:${session.databaseUuid}') {
            throw StateError('请登录当前已配置主库后备份；不会改备其他数据源');
          }
          archive =
              await PrimaryArchiveService(actorUserId: session.actorUserId)
                  .backup(await SyncSessionFactory.configuredMysqlTarget(),
                      session.databaseUuid, staging.path);
          break;
        case BackupTarget.mysqlReplica:
          if (session is! PatientSyncSession ||
              info.identity != '${target.value}:${session.databaseUuid}') {
            throw StateError('专属副本会话不可用，已拒绝改备独立 SQLite');
          }
          archive = await ReplicaBackupService().backup(session, staging.path);
          break;
        case BackupTarget.sqliteStandalone:
          archive =
              await nextBackupFilePath(staging.path, 'standalone', createdAt);
          await snapshotStandalone(info.location, archive);
          break;
      }
      final companions = [File(archive)];
      if (target != BackupTarget.sqliteStandalone) {
        final manifest = File('$archive.manifest.json');
        if (!await manifest.exists()) {
          throw StateError('备份缺少 manifest，未发布到备份目录');
        }
        companions.add(manifest);
      }
      final reservedNames = <String>{};
      for (final directory in directories.values) {
        if (!await Directory(directory).exists()) continue;
        await for (final entity in Directory(directory).list()) {
          reservedNames.add(p.basename(entity.path));
        }
      }
      final prefix = switch (target) {
        BackupTarget.mysqlPrimary => 'primary',
        BackupTarget.mysqlReplica => 'replica',
        BackupTarget.sqliteStandalone => 'standalone',
      };
      final outputName = p.basename(await nextBackupFilePath(
          directories.values.first, prefix, createdAt,
          extension: p.extension(archive), reservedNames: reservedNames));
      final files = <String>[];
      final failures = <String, String>{};
      for (final directory in directories.values) {
        String? output;
        String? failure;
        try {
          output = await publishBackupBundle(
              archive: archive,
              companions: companions,
              directory: directory,
              outputName: outputName);
          files.add(output);
        } catch (_) {
          failure = '目录不可写、空间不足或文件成套复制失败；请检查该目录';
          failures[directory] = failure;
        }
        await BackupLog.addLog(BackupLog(
            backupDate: DateTime.now(),
            backupPath: output ?? directory,
            success: output != null,
            errorMessage: failure,
            batchId: batch,
            target: target.value,
            identity: info.identity,
            trigger: automatic ? 'automatic' : 'manual'));
      }
      if (files.isNotEmpty) {
        await settings.recordBackupSuccess(info.identity, DateTime.now());
      }
      return TargetBackupResult(batch, files, failures);
    } catch (_) {
      await BackupLog.addLog(BackupLog(
          backupDate: DateTime.now(),
          backupPath: '',
          success: false,
          target: target.value,
          trigger: automatic ? 'automatic' : 'manual',
          batchId: batch,
          identity: backupIdentity,
          errorMessage: '备份未完成，请检查目标连接、登录状态和目录；未切换备份对象'));
      rethrow;
    } finally {
      _running = false;
      // Only this invocation's temporary snapshot is removed.
      if (staging != null && await staging.exists()) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          /* A retained temporary snapshot does not invalidate published backups. */
        }
      }
    }
  }

  static Future<void> snapshotStandalone(
      String source, String destination) async {
    if (!await File(source).exists() || await File(destination).exists()) {
      throw StateError('源文件不存在或保护目标已存在，未覆盖文件');
    }
    final db =
        await openDatabase(source, readOnly: true, singleInstance: false);
    try {
      final local = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'app_local_%'");
      if (local.isNotEmpty) throw StateError('该文件是 MySQL 专属副本，不能作为独立 SQLite');
      await db.execute('VACUUM INTO ?', [destination]);
    } finally {
      await db.close();
    }
    final copy =
        await openDatabase(destination, readOnly: true, singleInstance: false);
    try {
      final check = await copy.rawQuery('PRAGMA integrity_check');
      if (check.length != 1 || check.single.values.single != 'ok') {
        throw StateError('备份完整性校验失败');
      }
    } finally {
      await copy.close();
    }
  }

  /// Finish WAL writes before moving a closed database file. A busy result is a
  /// hard refusal: preserving the main file alone would lose WAL-resident rows.
  static Future<void> prepareClosedFileForReplacement(String path) async {
    if (!await File(path).exists()) throw StateError('待替换数据库不存在');
    final db = await openDatabase(path, singleInstance: false);
    try {
      final rows = await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      if (rows.isEmpty || rows.single['busy'] != 0) {
        throw StateError('数据库仍有活动连接，未替换原文件，请完整关闭其他窗口后重试');
      }
    } finally {
      await db.close();
    }
  }

  static Future<void> checkDue(SettingsProvider settings) async {
    final target = settings.backupTargetV2;
    if (!settings.autoBackup ||
        target == null ||
        _running ||
        SyncRuntime.instance.configurationRequiresRestart) {
      return;
    }
    final info = await DatabaseTargets.resolve(target,
        standalonePath: settings.sqliteDbPath);
    final last = settings.backupLastSuccessV2[info.identity];
    if (last == null ||
        DateTime.now().difference(last).inDays >= settings.backupInterval) {
      await backup(settings, automatic: true);
    }
  }
}
