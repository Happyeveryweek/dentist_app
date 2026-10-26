import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// Windows 任务栏 / 窗口图标（单一应用图标，不再随 BrandSkin 切换）。
Future<void> applyAppWindowIcon() async {
  if (kIsWeb || !Platform.isWindows) return;
  // flutter test 无原生窗口，调用 setIcon 会挂起平台通道。
  if (Platform.environment.containsKey('FLUTTER_TEST')) return;
  try {
    await windowManager.setIcon('assets/images/brand_skin_purple_paper.png');
  } catch (_) {
    // 资源未打包或平台不支持时静默忽略，不影响业务。
  }
}

@Deprecated('Use applyAppWindowIcon')
Future<void> applyBrandSkinWindowIcon(Object? _) => applyAppWindowIcon();
