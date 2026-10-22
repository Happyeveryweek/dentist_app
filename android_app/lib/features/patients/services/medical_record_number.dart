import 'package:sqflite/sqflite.dart';

/// 新患者病历号：必须大于当前最大病历号；否则改为 max+1。
/// 手动新增患者与 AI 录入共用这一条规则。
int resolveNewMedicalRecordNumber({required int? candidate, required int max}) {
  if (candidate != null && candidate > max) return candidate;
  return max + 1;
}

/// 库里当前最大病历号（没有记录为 0）。
Future<int> maxMedicalRecordNumber(DatabaseExecutor db) async {
  final rows = await db.rawQuery(
    'SELECT MAX(CAST(medical_record_number AS INTEGER)) AS max_no FROM patients',
  );
  final raw = rows.isEmpty ? null : rows.first['max_no'];
  return raw is int ? raw : int.tryParse('${raw ?? ''}') ?? 0;
}

/// 保存前查重并分配：沿用 [candidate]（仍未被占用时），否则取最新 max+1。
Future<int> allocateMedicalRecordNumber(
  DatabaseExecutor db, {
  int? candidate,
}) async => resolveNewMedicalRecordNumber(
  candidate: candidate,
  max: await maxMedicalRecordNumber(db),
);
