import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../../services/data_sync/patient_sync_session.dart';
import '../../../services/data_sync/replica_backup_service.dart';
import '../../../services/data_sync/sync_runtime.dart';
import '../../../services/data_sync/backup_file_name.dart';
import 'backup_directory.dart';

/// 备份对象：只处理本机 SQLite 文件，不连接 MySQL。
enum LocalBackupTarget {
  replica('MySQL 本地副本'),
  standalone('独立 SQLite');

  const LocalBackupTarget(this.label);
  final String label;
}

/// 自动备份周期。
enum AutoBackupInterval {
  daily(1, '每天'),
  every3Days(3, '每3天'),
  weekly(7, '每周'),
  off(0, '关闭');

  const AutoBackupInterval(this.days, this.label);
  final int days;
  final String label;

  static AutoBackupInterval fromDays(int? days) => values.firstWhere(
    (v) => v.days == days,
    orElse: () => AutoBackupInterval.daily,
  );
}

/// 保留份数选项，默认 5。
const backupKeepOptions = [3, 5, 10];
const defaultBackupKeep = 5;

/// 每个备份对象独立保存的设置。
class LocalBackupSettings {
  const LocalBackupSettings({
    required this.interval,
    required this.keep,
    this.lastBackupAt,
    this.directoryUri,
    this.directoryLabel,
  });

  final AutoBackupInterval interval;
  final int keep;
  final DateTime? lastBackupAt;
  final String? directoryUri;
  final String? directoryLabel;

  static String _key(LocalBackupTarget t, String name) =>
      'local_backup_${t.name}_$name';

  static Future<LocalBackupSettings> load(LocalBackupTarget target) async {
    final prefs = await SharedPreferences.getInstance();
    final keep = prefs.getInt(_key(target, 'keep'));
    final last = prefs.getInt(_key(target, 'last'));
    return LocalBackupSettings(
      interval: AutoBackupInterval.fromDays(
        prefs.getInt(_key(target, 'interval')),
      ),
      keep: backupKeepOptions.contains(keep) ? keep! : defaultBackupKeep,
      directoryUri: prefs.getString(_key(target, 'directory_uri')),
      directoryLabel: prefs.getString(_key(target, 'directory_label')),
      lastBackupAt:
          last == null ? null : DateTime.fromMillisecondsSinceEpoch(last),
    );
  }

  static Future<void> saveInterval(
    LocalBackupTarget target,
    AutoBackupInterval value,
  ) async => (await SharedPreferences.getInstance()).setInt(
    _key(target, 'interval'),
    value.days,
  );

  static Future<void> saveKeep(LocalBackupTarget target, int value) async {
    if (!backupKeepOptions.contains(value)) {
      throw ArgumentError.value(value, 'keep');
    }
    await (await SharedPreferences.getInstance()).setInt(
      _key(target, 'keep'),
      value,
    );
  }

  static Future<void> saveLast(LocalBackupTarget target, DateTime time) async =>
      (await SharedPreferences.getInstance()).setInt(
        _key(target, 'last'),
        time.millisecondsSinceEpoch,
      );

  static Future<void> saveDirectory(
    LocalBackupTarget target,
    String? uri,
    String? label,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (uri == null) {
      await prefs.remove(_key(target, 'directory_uri'));
      await prefs.remove(_key(target, 'directory_label'));
    } else {
      await prefs.setString(_key(target, 'directory_uri'), uri);
      await prefs.setString(_key(target, 'directory_label'), label ?? uri);
    }
    // 新位置尚未有成功备份，不沿用另一目录的自动备份时间。
    await prefs.remove(_key(target, 'last'));
  }
}

/// 一份备份：数据库文件 + `.meta.json`（时间、大小、哈希、手动/自动）。
class LocalBackupEntry {
  const LocalBackupEntry({
    required this.path,
    required this.target,
    required this.createdAt,
    required this.sizeBytes,
    required this.sha256,
    required this.auto,
    required this.verified,
    this.directoryUri,
    this.documentName,
    this.grouped = false,
  });

  final String path;
  final LocalBackupTarget target;
  final DateTime createdAt;
  final int sizeBytes;
  final String sha256;
  final bool auto;

  /// 文件仍在且大小（校验时为哈希）与记录一致。
  final bool verified;
  final String? directoryUri;
  final String? documentName;
  final bool grouped;
}

class LocalBackupException implements Exception {
  LocalBackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Android「备份还原」：手动/自动备份、列表、删除、还原、按份数清理。
/// 本地副本复用 [ReplicaBackupService]（含任务队列与图片的完整快照及校验）；
/// 独立 SQLite 用 `VACUUM INTO` 生成一致快照。全程不连接 MySQL。
class LocalBackupService {
  LocalBackupService({
    Future<String> Function()? rootDirectory,
    Future<String?> Function()? standalonePath,
    PatientSyncSession? Function()? session,
    DateTime Function()? now,
    Future<Directory> Function()? temporaryDirectory,
  }) : _root = rootDirectory ?? _defaultRoot,
       _standalone = standalonePath ?? (() async => null),
       _session = session ?? _defaultSession,
       _now = now ?? DateTime.now,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  final Future<String> Function() _root;
  final Future<String?> Function() _standalone;
  final PatientSyncSession? Function() _session;
  final DateTime Function() _now;
  final Future<Directory> Function() _temporaryDirectory;

  static bool _running = false;
  static bool get running => _running;

  static Future<String> _defaultRoot() async =>
      p.join(await getDatabasesPath(), 'local_backups');

  static PatientSyncSession? _defaultSession() {
    final s = SyncRuntime.instance.session;
    return s is PatientSyncSession ? s : null;
  }

  Future<String> directory(LocalBackupTarget target) async =>
      p.join(await _root(), target.name);

  Future<void> chooseDirectory(LocalBackupTarget target) =>
      _exclusive(() async {
        final selected = await BackupDirectory.invoke<Object?>('choose');
        if (selected == null) return;
        if (selected is! Map ||
            selected['uri'] is! String ||
            selected['label'] is! String ||
            Uri.tryParse(selected['uri'] as String)?.scheme != 'content') {
          throw LocalBackupException('系统未返回有效文件夹，请重新选择');
        }
        await LocalBackupSettings.saveDirectory(
          target,
          selected['uri'] as String,
          selected['label'] as String,
        );
      });

  Future<void> useDefaultDirectory(LocalBackupTarget target) =>
      _exclusive(() => LocalBackupSettings.saveDirectory(target, null, null));

  Future<String> directoryDescription(LocalBackupTarget target) async {
    final settings = await LocalBackupSettings.load(target);
    final tree = settings.directoryUri;
    if (tree == null) return '应用内部目录（默认）';
    await BackupDirectory.invoke<String>('check', {'tree': tree});
    final selected = BackupDirectory.displayTreePath(
      tree,
      label: settings.directoryLabel,
    );
    return '$selected/dentist_app_backups/${target.name}';
  }

  /// 当前对象的源文件；未配置或文件不存在时返回 null。
  Future<String?> sourcePath(LocalBackupTarget target) async {
    final path = switch (target) {
      LocalBackupTarget.replica => _session()?.cache.path,
      LocalBackupTarget.standalone => await _standalone(),
    };
    if (path == null || path.isEmpty || !await File(path).exists()) {
      return null;
    }
    return path;
  }

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_running) throw LocalBackupException('已有备份或还原正在执行，请稍候');
    _running = true;
    try {
      return await action();
    } finally {
      _running = false;
    }
  }

  /// 生成一份备份并按保留份数清理旧备份。
  Future<LocalBackupEntry> backup(
    LocalBackupTarget target, {
    bool auto = false,
  }) => _exclusive(() => _backup(target, auto: auto));

  Future<LocalBackupEntry> _backup(
    LocalBackupTarget target, {
    required bool auto,
  }) async {
    final tree = (await LocalBackupSettings.load(target)).directoryUri;
    if (tree == null) return _createBackup(target, auto: auto);
    // 先检查授权，失败不回退到其他位置，也不更新成功时间。
    await BackupDirectory.invoke<String>('check', {'tree': tree});
    final reservedNames = {
      for (final entry in await list(target))
        if (entry.documentName case final name?) name,
    };
    final stage = await (await _temporaryDirectory()).createTemp(
      'backup_transfer_',
    );
    try {
      final entry = await _createBackup(
        target,
        auto: auto,
        stagingDirectory: stage.path,
        reservedNames: reservedNames,
      );
      final name = p.basename(entry.path);
      final uri = await BackupDirectory.invoke<String>('upload', {
        'tree': tree,
        'target': target.name,
        'name': name,
        'directory': stage.path,
        'grouped': true,
      });
      if (uri == null || Uri.tryParse(uri)?.scheme != 'content') {
        throw LocalBackupException('备份未返回有效文件，未记录为成功');
      }
      await prune(target, (await LocalBackupSettings.load(target)).keep);
      await LocalBackupSettings.saveLast(target, entry.createdAt);
      return LocalBackupEntry(
        path: uri,
        target: target,
        createdAt: entry.createdAt,
        sizeBytes: entry.sizeBytes,
        sha256: entry.sha256,
        auto: auto,
        verified: true,
        directoryUri: tree,
        documentName: name,
        grouped: true,
      );
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<LocalBackupEntry> _createBackup(
    LocalBackupTarget target, {
    required bool auto,
    String? stagingDirectory,
    Set<String> reservedNames = const {},
  }) async {
    final source = await sourcePath(target);
    if (source == null) {
      throw LocalBackupException('${target.label}尚未配置或文件不存在');
    }
    var dir = stagingDirectory ?? await directory(target);
    await Directory(dir).create(recursive: true);
    final created = _now();
    if (stagingDirectory == null) {
      reservedNames = {
        ...reservedNames,
        await for (final entity in Directory(dir).list(followLinks: false))
          entity is Directory
              ? '${p.basename(entity.path)}.sqlite'
              : p.basename(entity.path),
      };
      final next = await nextBackupFilePath(dir, target.name, created);
      dir = p.join(dir, p.basenameWithoutExtension(next));
      await Directory(dir).create();
    }
    String file;
    if (target == LocalBackupTarget.replica) {
      file = await ReplicaBackupService().backup(
        _session()!,
        dir,
        createdAt: created,
        reservedNames: reservedNames,
      );
    } else {
      file = await nextBackupFilePath(
        dir,
        'standalone',
        created,
        reservedNames: reservedNames,
      );
      if (await File(file).exists()) {
        throw LocalBackupException('备份文件已存在，未覆盖');
      }
      final db = await openDatabase(source, singleInstance: false);
      try {
        await _ensureStandalone(db);
        await db.execute('VACUUM INTO ?', [file]);
      } finally {
        await db.close();
      }
      await _integrity(file);
    }
    final bytes = await File(file).readAsBytes();
    final digest = sha256.convert(bytes).toString();
    final meta = {
      'target': target.name,
      'created_at': created.millisecondsSinceEpoch,
      'size_bytes': bytes.length,
      'sha256': digest,
      'auto': auto,
    };
    await File('$file.meta.json').writeAsString(jsonEncode(meta), flush: true);
    if (stagingDirectory == null) {
      await LocalBackupSettings.saveLast(target, created);
      await prune(target, (await LocalBackupSettings.load(target)).keep);
    }
    return LocalBackupEntry(
      path: file,
      target: target,
      createdAt: created,
      sizeBytes: bytes.length,
      sha256: digest,
      auto: auto,
      verified: true,
    );
  }

  static Future<void> _ensureStandalone(Database db) async {
    final local = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'app_local_%'",
    );
    if (local.isNotEmpty) {
      throw LocalBackupException('该文件是 MySQL 本地副本，不能作为独立 SQLite 备份或还原');
    }
  }

  static Future<void> _integrity(String file) async {
    final db = await openDatabase(file, readOnly: true, singleInstance: false);
    try {
      final check = await db.rawQuery('PRAGMA integrity_check');
      if (check.length != 1 || check.single.values.single != 'ok') {
        throw LocalBackupException('备份完整性校验失败');
      }
    } finally {
      await db.close();
    }
  }

  /// 最新的在前。[verify] 为 true 时重新计算哈希。
  Future<List<LocalBackupEntry>> list(
    LocalBackupTarget target, {
    bool verify = false,
  }) async {
    final tree = (await LocalBackupSettings.load(target)).directoryUri;
    if (tree != null) return _listExternal(target, tree, verify: verify);
    final dir = Directory(await directory(target));
    if (!await dir.exists()) return const [];
    final entries = <LocalBackupEntry>[];
    final metadataFiles = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.meta.json')) {
        metadataFiles.add(entity);
      } else if (entity is Directory &&
          isBackupFileName('${p.basename(entity.path)}.sqlite', target.name)) {
        final meta = File(
          p.join(entity.path, '${p.basename(entity.path)}.sqlite.meta.json'),
        );
        if (await meta.exists()) metadataFiles.add(meta);
      }
    }
    for (final f in metadataFiles) {
      final file = f.path.substring(0, f.path.length - '.meta.json'.length);
      if (!isBackupFileName(p.basename(file), target.name)) continue;
      try {
        final meta = jsonDecode(await f.readAsString()) as Map;
        final data = File(file);
        var ok =
            await data.exists() &&
            (target != LocalBackupTarget.replica ||
                await File('$file.manifest.json').exists());
        if (ok && verify) {
          ok =
              sha256.convert(await data.readAsBytes()).toString() ==
              meta['sha256'];
        } else if (ok) {
          ok = await data.length() == meta['size_bytes'];
        }
        entries.add(
          LocalBackupEntry(
            path: file,
            target: target,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              meta['created_at'] as int,
            ),
            sizeBytes: meta['size_bytes'] as int,
            sha256: meta['sha256'] as String,
            auto: meta['auto'] == true,
            verified: ok,
          ),
        );
      } catch (_) {
        // 损坏的记录不显示，也不影响其他备份。
      }
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  Future<List<LocalBackupEntry>> _listExternal(
    LocalBackupTarget target,
    String tree, {
    required bool verify,
  }) async {
    final result = await BackupDirectory.invoke<Object?>('list', {
      'tree': tree,
      'target': target.name,
    });
    if (result is! List) throw LocalBackupException('备份列表返回无效，请重新选择文件夹');
    final entries = <LocalBackupEntry>[];
    for (final row in result) {
      if (row is! Map || row['name'] is! String || row['metadata'] is! String) {
        continue;
      }
      final name = row['name'] as String;
      if (!isBackupFileName(name, target.name)) {
        continue;
      }
      Object? meta;
      try {
        meta = jsonDecode(row['metadata'] as String);
      } on FormatException {
        continue;
      }
      if (meta is! Map ||
          meta['target'] != target.name ||
          meta['created_at'] is! int ||
          meta['size_bytes'] is! int ||
          (meta['size_bytes'] as int) < 0 ||
          meta['sha256'] is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(meta['sha256'] as String) ||
          meta['auto'] is! bool) {
        continue;
      }
      final timestamp = meta['created_at'] as int;
      if (timestamp.abs() > 8640000000000000) continue;
      final uri = row['uri'];
      var ok =
          uri is String &&
          Uri.tryParse(uri)?.scheme == 'content' &&
          row['size'] == meta['size_bytes'] &&
          (target != LocalBackupTarget.replica || row['manifest'] == true);
      var entry = LocalBackupEntry(
        path: uri is String ? uri : name,
        target: target,
        createdAt: DateTime.fromMillisecondsSinceEpoch(timestamp),
        sizeBytes: meta['size_bytes'] as int,
        sha256: meta['sha256'] as String,
        auto: meta['auto'] as bool,
        verified: ok,
        directoryUri: tree,
        documentName: name,
        grouped: row['grouped'] == true,
      );
      if (ok && verify) {
        ok = await _withLocalEntry(
          entry,
          (local) async =>
              sha256.convert(await File(local.path).readAsBytes()).toString() ==
              entry.sha256,
        );
        entry = LocalBackupEntry(
          path: entry.path,
          target: target,
          createdAt: entry.createdAt,
          sizeBytes: entry.sizeBytes,
          sha256: entry.sha256,
          auto: entry.auto,
          verified: ok,
          directoryUri: tree,
          documentName: name,
          grouped: entry.grouped,
        );
      }
      entries.add(entry);
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  Future<T> _withLocalEntry<T>(
    LocalBackupEntry entry,
    Future<T> Function(LocalBackupEntry) action,
  ) async {
    final tree = entry.directoryUri;
    if (tree == null) return action(entry);
    final name = entry.documentName;
    if (name == null) throw LocalBackupException('备份文件名缺失，未还原');
    final stage = await (await _temporaryDirectory()).createTemp(
      'backup_transfer_',
    );
    try {
      await BackupDirectory.invoke<void>('download', {
        'tree': tree,
        'target': entry.target.name,
        'name': name,
        'directory': stage.path,
        'grouped': entry.grouped,
      });
      return await action(
        LocalBackupEntry(
          path: p.join(stage.path, name),
          target: entry.target,
          createdAt: entry.createdAt,
          sizeBytes: entry.sizeBytes,
          sha256: entry.sha256,
          auto: entry.auto,
          verified: entry.verified,
        ),
      );
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> delete(LocalBackupEntry entry) async {
    if (entry.directoryUri != null) {
      await BackupDirectory.invoke<void>('delete', {
        'tree': entry.directoryUri,
        'target': entry.target.name,
        'name': entry.documentName,
        'grouped': entry.grouped,
      });
      return;
    }
    for (final suffix in ['.meta.json', '', '.manifest.json']) {
      final f = File('${entry.path}$suffix');
      if (await f.exists()) await f.delete();
    }
    final parent = Directory(p.dirname(entry.path));
    if (p.basename(parent.path) == p.basenameWithoutExtension(entry.path) &&
        await parent.exists() &&
        await parent.list().isEmpty) {
      await parent.delete();
    }
  }

  /// 只保留最近 [keep] 份。
  Future<int> prune(LocalBackupTarget target, int keep) async {
    final all = await list(target);
    var removed = 0;
    for (final entry in all.skip(keep)) {
      await delete(entry);
      removed++;
    }
    return removed;
  }

  /// 还原前检查；返回 null 表示允许，否则为不能还原的原因。
  Future<String?> restoreBlocker(LocalBackupTarget target) async {
    if (_running) return '已有备份或还原正在执行，请稍候';
    if (target == LocalBackupTarget.standalone) return null;
    final session = _session();
    if (session == null) return 'MySQL 本地副本未打开，请先登录';
    final pending = (await session.repairScope()).length;
    final conflicts = session.openConflicts;
    final parts = [
      if (pending > 0) '$pending 条待上传的修改',
      if (conflicts > 0) '$conflicts 条冲突未处理',
      if (session.repairPending) '未完成的恢复',
    ];
    if (parts.isNotEmpty) {
      return '本机还有${parts.join('、')}。请先到「同步与本地副本」完成同步或处理冲突。';
    }
    if (!session.authenticatedForMaintenance) return '请先以原账号登录后再还原';
    return null;
  }

  /// 还原：先备份当前文件，再替换。返回提示文字。
  /// [closeStandalone] 在替换独立 SQLite 前关闭正在使用的连接。
  Future<String> restore(
    LocalBackupEntry entry, {
    Future<void> Function()? closeStandalone,
  }) async {
    final blocker = await restoreBlocker(entry.target);
    if (blocker != null) throw LocalBackupException(blocker);
    return _exclusive(
      () => _withLocalEntry(entry, (entry) async {
        final bytes = await File(entry.path).readAsBytes();
        if (sha256.convert(bytes).toString() != entry.sha256) {
          throw LocalBackupException('备份文件已损坏或被修改，未还原');
        }
        if (entry.target == LocalBackupTarget.replica) {
          // ReplicaBackupService.restore 会再次检查身份与待处理任务，并自动保存还原前备份。
          await ReplicaBackupService().restore(
            _session()!,
            entry.path,
            confirmed: true,
          );
          return '本地副本已还原，请重启应用并登录，之后会自动增量同步';
        }
        final target = await sourcePath(LocalBackupTarget.standalone);
        if (target == null) {
          throw LocalBackupException('独立 SQLite 尚未配置或文件不存在');
        }
        final probe = await openDatabase(
          entry.path,
          readOnly: true,
          singleInstance: false,
        );
        try {
          await _ensureStandalone(probe);
        } finally {
          await probe.close();
        }
        await _integrity(entry.path);
        await _backup(entry.target, auto: false);
        final stage = File('$target.restore_${_now().microsecondsSinceEpoch}');
        await stage.writeAsBytes(bytes, flush: true);
        await closeStandalone?.call();
        for (final suffix in ['-wal', '-shm', '-journal']) {
          final side = File('$target$suffix');
          if (await side.exists()) await side.delete();
        }
        await stage.rename(target);
        return '独立 SQLite 已还原，请重启应用使数据生效';
      }),
    );
  }

  /// 应用启动或回到前台时调用：到期的对象在后台备份，失败只返回原因。
  Future<Map<LocalBackupTarget, String>> runAutoBackupIfDue() async {
    final results = <LocalBackupTarget, String>{};
    for (final target in LocalBackupTarget.values) {
      final settings = await LocalBackupSettings.load(target);
      if (settings.interval == AutoBackupInterval.off) continue;
      final last = settings.lastBackupAt;
      if (last != null &&
          _now().difference(last) < Duration(days: settings.interval.days)) {
        continue;
      }
      if (_running || await sourcePath(target) == null) continue;
      try {
        final entry = await backup(target, auto: true);
        results[target] = '自动备份完成 ${formatBackupSize(entry.sizeBytes)}';
      } catch (e) {
        results[target] = '自动备份失败：$e';
      }
    }
    return results;
  }
}

String formatBackupSize(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
