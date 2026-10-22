import 'dart:convert';
import 'dart:io';
import 'package:dentist_app_windows/models/medical_template.dart';
import 'package:dentist_app_windows/services/medical_template_service.dart';
import 'package:dentist_app_windows/utils/app_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('text-template-seed-');
    await File('${root.path}/.dental_sync_test')
        .writeAsString('dental_clinic_test');
    await AppPaths.initializeIsolatedSyncTest(root.path);
  });
  tearDown(() async {
    // 日志异步落盘时 Windows 会短暂占用本次测试的临时文件。
    for (var attempt = 0;; attempt++) {
      try {
        await root.delete(recursive: true);
        break;
      } on FileSystemException {
        if (attempt == 9) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  test('文本模板补充保留自定义、已编辑预设，重复执行不再写文件', () async {
    final custom = MedicalTemplate(
        id: 'custom',
        title: '我的方案',
        content: '自定义内容',
        type: MedicalTemplateType.treatment);
    final edited = MedicalTemplate(
        id: 'treatment_001',
        title: '修改后的洁牙',
        content: '修改后的内容',
        type: MedicalTemplateType.treatment);
    final file = File('${AppPaths.dataDirectory}/treatment_templates.json');
    await file.writeAsString(jsonEncode([custom.toMap(), edited.toMap()]));
    final first = await MedicalTemplateService.initializeDefaultTemplates();
    expect(first.success, isTrue);
    expect(first.added, greaterThan(0));
    final templates = await MedicalTemplateService.getTreatmentTemplates();
    expect(templates.singleWhere((t) => t.id == edited.id).content,
        edited.content);
    expect(templates.singleWhere((t) => t.id == custom.id).content,
        custom.content);
    final bytes = await file.readAsBytes();
    final second = await MedicalTemplateService.initializeDefaultTemplates();
    expect(second.added, 0);
    expect(second.failed, 0);
    expect(await file.readAsBytes(), bytes);
  });

  test('损坏的旧模板不被当作空文件覆盖', () async {
    final file = File('${AppPaths.dataDirectory}/treatment_templates.json');
    await file.writeAsString('{broken');
    final original = await file.readAsBytes();
    await expectLater(MedicalTemplateService.initializeDefaultTemplates(),
        throwsA(isA<FormatException>()));
    expect(await file.readAsBytes(), original);
  });
}
