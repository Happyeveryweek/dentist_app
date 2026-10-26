import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'log_manager.dart';

typedef _FindWindowWNative = IntPtr Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _FindWindowWDart = int Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _IsWindowNative = Int32 Function(IntPtr);
typedef _IsWindowDart = int Function(int);
typedef _ShowWindowNative = Int32 Function(IntPtr, Int32);
typedef _ShowWindowDart = int Function(int, int);
typedef _SetForegroundNative = Int32 Function(IntPtr);
typedef _SetForegroundDart = int Function(int);
typedef _AllowSetFgNative = Int32 Function(Uint32);
typedef _AllowSetFgDart = int Function(int);
typedef _GetWindowThreadProcessIdNative = Uint32 Function(
    IntPtr, Pointer<Uint32>);
typedef _GetWindowThreadProcessIdDart = int Function(int, Pointer<Uint32>);
typedef _OpenProcessNative = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenProcessDart = int Function(int, int, int);
typedef _GetExitCodeProcessNative = Int32 Function(IntPtr, Pointer<Uint32>);
typedef _GetExitCodeProcessDart = int Function(int, Pointer<Uint32>);
typedef _CloseHandleNative = Int32 Function(IntPtr);
typedef _CloseHandleDart = int Function(int);
typedef _GetCurrentThreadIdNative = Uint32 Function();
typedef _GetCurrentThreadIdDart = int Function();
typedef _AttachThreadInputNative = Int32 Function(Uint32, Uint32, Int32);
typedef _AttachThreadInputDart = int Function(int, int, int);
typedef _GetForegroundWindowNative = IntPtr Function();
typedef _GetForegroundWindowDart = int Function();

/// Windows 前台激活与进程存活检测（user32 / kernel32）。
class WindowsForeground {
  WindowsForeground._();

  static final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _FindWindowWDart _findWindowW = _user32
      .lookupFunction<_FindWindowWNative, _FindWindowWDart>('FindWindowW');
  static final _IsWindowDart _isWindow =
      _user32.lookupFunction<_IsWindowNative, _IsWindowDart>('IsWindow');
  static final _IsWindowDart _isIconic =
      _user32.lookupFunction<_IsWindowNative, _IsWindowDart>('IsIconic');
  static final _ShowWindowDart _showWindow =
      _user32.lookupFunction<_ShowWindowNative, _ShowWindowDart>('ShowWindow');
  static final _SetForegroundDart _setForegroundWindow =
      _user32.lookupFunction<_SetForegroundNative, _SetForegroundDart>(
          'SetForegroundWindow');
  static final _SetForegroundDart _bringWindowToTop =
      _user32.lookupFunction<_SetForegroundNative, _SetForegroundDart>(
          'BringWindowToTop');
  static final _AllowSetFgDart _allowSetForegroundWindow =
      _user32.lookupFunction<_AllowSetFgNative, _AllowSetFgDart>(
          'AllowSetForegroundWindow');
  static final _GetWindowThreadProcessIdDart _getWindowThreadProcessId =
      _user32.lookupFunction<_GetWindowThreadProcessIdNative,
          _GetWindowThreadProcessIdDart>('GetWindowThreadProcessId');
  static final _GetForegroundWindowDart _getForegroundWindow = _user32
      .lookupFunction<_GetForegroundWindowNative, _GetForegroundWindowDart>(
          'GetForegroundWindow');
  static final _AttachThreadInputDart _attachThreadInput =
      _user32.lookupFunction<_AttachThreadInputNative, _AttachThreadInputDart>(
          'AttachThreadInput');
  static final _OpenProcessDart _openProcess = _kernel32
      .lookupFunction<_OpenProcessNative, _OpenProcessDart>('OpenProcess');
  static final _GetExitCodeProcessDart _getExitCodeProcess = _kernel32
      .lookupFunction<_GetExitCodeProcessNative, _GetExitCodeProcessDart>(
          'GetExitCodeProcess');
  static final _CloseHandleDart _closeHandle = _kernel32
      .lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');
  static final _GetCurrentThreadIdDart _getCurrentThreadId = _kernel32
      .lookupFunction<_GetCurrentThreadIdNative, _GetCurrentThreadIdDart>(
          'GetCurrentThreadId');

  static const int _swRestore = 9;
  static const int _swShow = 5;
  static const int _processQueryLimitedInformation = 0x1000;
  static const int _stillActive = 259;
  static const int _asfwAny = 0xFFFFFFFF;

  static int get _selfPid => pid;

  /// 进程是否仍在运行。
  static bool isProcessAlive(int processId) {
    if (!Platform.isWindows || processId <= 0) return false;
    final handle = _openProcess(_processQueryLimitedInformation, 0, processId);
    if (handle == 0) return false;
    final code = calloc<Uint32>();
    try {
      final ok = _getExitCodeProcess(handle, code);
      if (ok == 0) return false;
      return code.value == _stillActive;
    } finally {
      calloc.free(code);
      _closeHandle(handle);
    }
  }

  /// 按 HWND / 窗口标题尝试激活已有主窗口（永远跳过本进程窗口）。
  static bool activateExisting({
    int? hwnd,
    int? pid,
    String? windowTitle,
  }) {
    if (!Platform.isWindows) return false;

    try {
      _allowSetForegroundWindow(_asfwAny);
    } catch (_) {}

    final candidates = <int>[];

    void consider(int value) {
      if (value == 0 || candidates.contains(value)) return;
      if (_isWindow(value) == 0) return;
      final ownerPid = _pidOf(value);
      if (ownerPid == _selfPid) return;
      if (pid != null && pid > 0 && ownerPid != pid) return;
      candidates.add(value);
    }

    if (hwnd != null && hwnd != 0) {
      consider(hwnd);
    }
    if (windowTitle != null && windowTitle.isNotEmpty) {
      consider(_findHwndByTitle(windowTitle));
    }

    for (final target in candidates) {
      if (_activateHwnd(target, preferredPid: pid)) {
        LogManager.i('WindowsForeground', '已激活已有窗口 hwnd=$target');
        return true;
      }
    }

    LogManager.w(
      'WindowsForeground',
      '未能激活已有窗口 hwnd=$hwnd pid=$pid title=$windowTitle',
    );
    return false;
  }

  /// 查找当前进程主窗口 HWND（按标题）。
  static int findOwnHwnd({String? windowTitle}) {
    if (!Platform.isWindows) return 0;
    if (windowTitle == null || windowTitle.isEmpty) return 0;
    final hwnd = _findHwndByTitle(windowTitle, allowSelf: true);
    return hwnd;
  }

  static int _pidOf(int hwnd) {
    final pidOut = calloc<Uint32>();
    try {
      _getWindowThreadProcessId(hwnd, pidOut);
      return pidOut.value;
    } finally {
      calloc.free(pidOut);
    }
  }

  static int _findHwndByTitle(String title, {bool allowSelf = false}) {
    final titlePtr = title.toNativeUtf16();
    try {
      final classPtr = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
      try {
        final hwnd = _findWindowW(classPtr, titlePtr);
        if (hwnd != 0) {
          final owner = _pidOf(hwnd);
          if (allowSelf || owner != _selfPid) return hwnd;
        }
      } finally {
        calloc.free(classPtr);
      }
      final hwnd = _findWindowW(Pointer<Utf16>.fromAddress(0), titlePtr);
      if (hwnd != 0) {
        final owner = _pidOf(hwnd);
        if (allowSelf || owner != _selfPid) return hwnd;
      }
      return 0;
    } finally {
      calloc.free(titlePtr);
    }
  }

  static bool _activateHwnd(int hwnd, {int? preferredPid}) {
    if (hwnd == 0 || _isWindow(hwnd) == 0) return false;

    try {
      final targetPid = preferredPid ?? _pidOf(hwnd);
      if (targetPid > 0) {
        _allowSetForegroundWindow(targetPid);
      }
    } catch (_) {}

    if (_isIconic(hwnd) != 0) {
      _showWindow(hwnd, _swRestore);
    } else {
      _showWindow(hwnd, _swShow);
    }

    final foreground = _getForegroundWindow();
    try {
      final targetTid = _getWindowThreadProcessId(
        hwnd,
        Pointer<Uint32>.fromAddress(0),
      );
      final foregroundTid = foreground != 0
          ? _getWindowThreadProcessId(
              foreground,
              Pointer<Uint32>.fromAddress(0),
            )
          : 0;
      final currentTid = _getCurrentThreadId();

      var attachedFg = false;
      var attachedCur = false;
      if (foregroundTid != 0 && foregroundTid != targetTid) {
        attachedFg = _attachThreadInput(foregroundTid, targetTid, 1) != 0;
      }
      if (currentTid != 0 && currentTid != targetTid) {
        attachedCur = _attachThreadInput(currentTid, targetTid, 1) != 0;
      }

      final ok = _setForegroundWindow(hwnd) != 0;
      _bringWindowToTop(hwnd);

      if (attachedCur) {
        _attachThreadInput(currentTid, targetTid, 0);
      }
      if (attachedFg) {
        _attachThreadInput(foregroundTid, targetTid, 0);
      }

      return ok || _getForegroundWindow() == hwnd;
    } catch (e) {
      LogManager.w('WindowsForeground', '激活窗口异常', error: e);
      return _setForegroundWindow(hwnd) != 0;
    }
  }
}
