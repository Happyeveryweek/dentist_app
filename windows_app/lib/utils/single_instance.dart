import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'log_manager.dart';
import 'windows_foreground.dart';

/// 单实例获取结果。
class SingleInstanceResult {
  const SingleInstanceResult._({
    required this.isPrimary,
    this.existingPid,
    this.existingHwnd,
  });

  factory SingleInstanceResult.primary() =>
      const SingleInstanceResult._(isPrimary: true);

  factory SingleInstanceResult.duplicate(
          {int? existingPid, int? existingHwnd}) =>
      SingleInstanceResult._(
        isPrimary: false,
        existingPid: existingPid,
        existingHwnd: existingHwnd,
      );

  final bool isPrimary;
  final int? existingPid;
  final int? existingHwnd;
}

/// 单实例管理器 - 确保应用只能运行一个实例。
class SingleInstance {
  static RandomAccessFile? _lockFile;
  static String? _lockFilePath;

  static const String _lockFileName = 'dentist_app.lock';

  /// 兼容旧调用：true = 唯一实例。
  static Future<bool> checkSingleInstance() async {
    final result = await acquire();
    return result.isPrimary;
  }

  /// 尝试成为主实例；失败时带回已有进程信息便于激活窗口。
  static Future<SingleInstanceResult> acquire() async {
    if (!Platform.isWindows) {
      return SingleInstanceResult.primary();
    }

    try {
      final tempDir = await getTemporaryDirectory();
      _lockFilePath = path.join(tempDir.path, _lockFileName);
      final lockFile = File(_lockFilePath!);

      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final file = await lockFile.open(mode: FileMode.write);
          _lockFile = file;
          await file.lock(FileLock.exclusive);
          await _writeLockPayload(hwnd: 0);
          LogManager.i('SingleInstance', '已获取单实例锁 pid=$pid');
          return SingleInstanceResult.primary();
        } catch (e) {
          await _lockFile?.close();
          _lockFile = null;

          final info = await _readLockInfo();
          final existingPid = info.$1;
          final existingHwnd = info.$2;

          if (existingPid != null &&
              existingPid > 0 &&
              existingPid != pid &&
              !WindowsForeground.isProcessAlive(existingPid)) {
            LogManager.w(
              'SingleInstance',
              '锁文件进程已退出 pid=$existingPid，清理后重试',
            );
            try {
              if (await lockFile.exists()) {
                await lockFile.delete();
              }
            } catch (deleteError) {
              LogManager.w(
                'SingleInstance',
                '清理僵锁失败',
                error: deleteError,
              );
            }
            continue;
          }

          LogManager.w(
            'SingleInstance',
            '无法获取独占锁，应用已在运行 pid=$existingPid hwnd=$existingHwnd',
            error: e,
          );
          return SingleInstanceResult.duplicate(
            existingPid: existingPid,
            existingHwnd: existingHwnd,
          );
        }
      }

      return SingleInstanceResult.duplicate();
    } catch (e, st) {
      LogManager.e('SingleInstance', '单实例检测失败', error: e, stackTrace: st);
      return SingleInstanceResult.primary();
    }
  }

  /// 主窗口就绪后写入真实 HWND，供二次启动激活。
  static Future<void> updateHwnd(int hwnd) async {
    if (!Platform.isWindows || _lockFile == null || hwnd == 0) return;
    try {
      await _writeLockPayload(hwnd: hwnd);
      LogManager.i('SingleInstance', '锁文件已更新 hwnd=$hwnd');
    } catch (e, st) {
      LogManager.w('SingleInstance', '更新 HWND 失败', error: e);
      LogManager.d('SingleInstance', '$st');
    }
  }

  /// 主窗口显示后自动探测并写入 HWND。
  static Future<void> captureAndStoreHwnd({String? windowTitle}) async {
    if (!Platform.isWindows || _lockFile == null) return;
    try {
      // 稍等窗口标题被 window_manager 设置完成
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final hwnd = WindowsForeground.findOwnHwnd(windowTitle: windowTitle);
      if (hwnd != 0) {
        await updateHwnd(hwnd);
      }
    } catch (e) {
      LogManager.w('SingleInstance', '捕获 HWND 失败', error: e);
    }
  }

  static Future<void> _writeLockPayload({required int hwnd}) async {
    final file = _lockFile;
    if (file == null) return;
    await file.setPosition(0);
    await file.truncate(0);
    final payload = StringBuffer()
      ..writeln('pid=$pid')
      ..writeln('hwnd=$hwnd')
      ..writeln('started=${DateTime.now().toIso8601String()}');
    await file.writeString(payload.toString());
    await file.flush();
  }

  /// 返回 (pid, hwnd)。
  static Future<(int?, int?)> _readLockInfo() async {
    final lockPath = _lockFilePath;
    if (lockPath == null) return (null, null);
    try {
      final file = File(lockPath);
      if (!await file.exists()) return (null, null);
      final content = await file.readAsString();
      int? parsedPid;
      int? parsedHwnd;
      for (final raw in content.split(RegExp(r'\r?\n'))) {
        final line = raw.trim();
        if (line.startsWith('pid=')) {
          parsedPid = int.tryParse(line.substring(4).trim());
        } else if (line.startsWith('hwnd=')) {
          parsedHwnd = int.tryParse(line.substring(5).trim());
        } else {
          // 兼容旧格式首行数字
          parsedPid ??= int.tryParse(line);
        }
      }
      return (parsedPid, parsedHwnd);
    } catch (e) {
      LogManager.w('SingleInstance', '读取锁文件失败', error: e);
      return (null, null);
    }
  }
}
