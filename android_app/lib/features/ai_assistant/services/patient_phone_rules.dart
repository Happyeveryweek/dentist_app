import 'dart:convert';

final RegExp patientMobilePattern = RegExp(r'^1[3-9]\d{9}$');

/// 与患者表单相同的电话校验。空串通过；格式不对时返回原提示。
String? invalidPatientPhoneMessage(String phoneData) {
  if (phoneData.isEmpty) return null;
  final List<String> phones;
  try {
    if (phoneData.startsWith('[')) {
      final decoded = jsonDecode(phoneData);
      if (decoded is! List) {
        return '电话号码格式不正确，请输入正确的11位手机号码';
      }
      phones = [for (final item in decoded) item.toString()];
    } else {
      phones = [phoneData];
    }
  } on FormatException {
    return '电话号码格式不正确，请输入正确的11位手机号码';
  }
  for (final phone in phones) {
    if (phone.isNotEmpty && !patientMobilePattern.hasMatch(phone)) {
      return '电话号码格式不正确，请输入正确的11位手机号码';
    }
  }
  return null;
}

List<String> patientPhoneValues(String? phoneData) {
  if (phoneData == null || phoneData.trim().isEmpty) return const [];
  try {
    if (phoneData.trim().startsWith('[')) {
      final decoded = jsonDecode(phoneData);
      if (decoded is List) {
        return [
          for (final item in decoded)
            if (item.toString().trim().isNotEmpty) item.toString().trim(),
        ];
      }
    }
  } on FormatException {
    return const [];
  }
  final plain = phoneData.trim();
  return plain.isEmpty ? const [] : [plain];
}

/// 展示库中的单个电话或 JSON 电话列表，不把存储格式显示给用户。
String patientPhoneDisplay(String? phoneData, {String empty = '未填写'}) {
  final phones = patientPhoneValues(phoneData);
  return phones.isEmpty ? empty : phones.join('、');
}
