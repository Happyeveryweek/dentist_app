import '../models/database_models.dart' show Patient;
import 'pinyin_util.dart';

/// 读取时补算姓名索引，旧索引缺失或过期不影响搜索，也不写回历史记录。
class PatientSearch {
  static String _normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  static bool needsNameFallback(String query) =>
      RegExp('[a-zA-Z]').hasMatch(query);

  static bool matchesName(
    String name,
    String query, {
    String? pinyin,
    String? initials,
  }) {
    final needle = _normalize(query);
    if (needle.isEmpty) return true;
    bool contains(String? value) =>
        value != null && _normalize(value).contains(needle);
    if (contains(name) || contains(pinyin) || contains(initials)) return true;
    if (!needsNameFallback(query) || name.isEmpty) return false;
    final generated = PinyinUtil.toPinyin(name);
    final letters =
        generated
            .split(RegExp(r'\s+'))
            .where((word) => word.isNotEmpty)
            .map((word) => word[0])
            .join();
    return contains(generated) ||
        contains(letters) ||
        contains(PinyinUtil.getInitials(name));
  }

  static bool matchesPatient(Patient patient, String query) {
    final needle = _normalize(query);
    bool contains(String? value) =>
        value != null && _normalize(value).contains(needle);
    return matchesName(
          patient.name,
          query,
          pinyin: patient.namePinyin,
          initials: patient.nameInitials,
        ) ||
        contains(patient.phone) ||
        contains(patient.address) ||
        contains(patient.addressPinyin) ||
        contains(patient.identificationNumber) ||
        contains(patient.medicalRecordNumber?.toString());
  }
}
