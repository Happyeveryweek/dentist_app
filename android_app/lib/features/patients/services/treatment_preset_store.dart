import 'package:shared_preferences/shared_preferences.dart';

/// 选牙面板的快捷治疗项目：内置一组，用户可编辑/增加，保存在本机。
class TreatmentPresetStore {
  static const String prefsKey = 'patient_treatment_presets_v1';

  static const List<String> builtIn = [
    '补牙',
    '根管治疗',
    '拔牙',
    '种植一期',
    '种植二期',
    '洁牙',
    '冠修复',
    '正畸',
  ];

  static Future<List<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(prefsKey);
    return saved == null ? List.of(builtIn) : normalize(saved);
  }

  static Future<void> save(List<String> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(prefsKey, normalize(items));
  }

  static Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsKey);
  }

  /// 去空白、去重，保持顺序。
  static List<String> normalize(Iterable<String> items) {
    final seen = <String>{};
    return [
      for (final raw in items)
        if (raw.trim().isNotEmpty && seen.add(raw.trim())) raw.trim(),
    ];
  }
}
