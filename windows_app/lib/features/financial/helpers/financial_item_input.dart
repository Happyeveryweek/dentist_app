/// 三个收费录入入口共用的输入约定，不改变现有财务事务和权限入口。
abstract final class FinancialItemInput {
  static const defaultName = '综合收费';

  static String? validateName(String value) =>
      value.trim().isEmpty ? '请输入收费项目名称' : null;

  /// 沿用既有输入约定：金额未填或仍为小数输入中间态时按 0 读取。
  static double parseAmount(String value) =>
      double.tryParse(value.replaceAll('¥', '').trim()) ?? 0;
}
