import 'dart:convert';
import '../../../data_sources/medical_record_data_source.dart';
import '../../../models/medical_record_template.dart';
import '../../../models/template_initialization_result.dart';
import 'default_medical_record_templates.dart';

class MedicalRecordTemplateSeeder {
  static Future<TemplateInitializationResult> supplement(
      MedicalRecordDataSource source) async {
    final existing = <MedicalRecordTemplate>[];
    // 停用项也必须参与查重，补充预设不能重新启用已有项。
    for (final category in MedicalRecordTemplateCategory.all) {
      existing.addAll(
          await source.getTemplatesByCategory(category, includeInactive: true));
    }
    String key(MedicalRecordTemplate t) =>
        jsonEncode([t.category, t.parentName, t.name]);
    final keys = existing.map(key).toSet();
    final inactiveParents = {
      for (final template in existing)
        if (template.parentName == null && !template.isActive)
          jsonEncode([template.category, template.name]),
    };
    final defaults = DefaultMedicalRecordTemplates.getAllDefaultTemplates();
    var added = 0;
    var skipped = 0;
    for (final template in defaults) {
      if (keys.contains(key(template)) ||
          (template.parentName != null &&
              inactiveParents.contains(
                  jsonEncode([template.category, template.parentName])))) {
        skipped++;
        continue;
      }
      try {
        final id = await source.createTemplate(template);
        if (id == 0) throw StateError('预设模板未保存');
        keys.add(key(template));
        added++;
      } catch (_) {
        // 中断后保留成功项，下一次按已有内容继续补充，避免扩大失败任务。
        return TemplateInitializationResult(
            added: added,
            skipped: skipped,
            failed: defaults.length - added - skipped,
            error: '补充中断，已保存的模板保留；请检查连接、权限或同步状态后重试');
      }
    }
    return TemplateInitializationResult(
        added: added, skipped: skipped, failed: 0);
  }
}
