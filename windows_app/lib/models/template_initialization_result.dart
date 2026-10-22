class TemplateInitializationResult {
  const TemplateInitializationResult(
      {required this.added,
      required this.skipped,
      required this.failed,
      this.error});
  final int added;
  final int skipped;
  final int failed;
  final String? error;
  bool get success => failed == 0;
  String get summary => '新增 $added 项，跳过 $skipped 项，未完成 $failed 项';
}
