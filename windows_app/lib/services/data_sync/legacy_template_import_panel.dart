import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'legacy_template_import.dart';
import 'patient_sync_session.dart';

class LegacyTemplateImportPanel extends StatefulWidget {
  const LegacyTemplateImportPanel({super.key, required this.session});
  final PatientSyncSession session;
  @override
  State<LegacyTemplateImportPanel> createState() =>
      _LegacyTemplateImportPanelState();
}

class _LegacyTemplateImportPanelState extends State<LegacyTemplateImportPanel> {
  final _sources = <String, File>{};
  LegacyTemplatePreview? _preview;
  bool _busy = false;
  String _report = '旧 JSON 导入只处理治疗方案与注意事项文本，不改写源文件。先预览，再明确确认。';
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _report = '未完成导入：$error';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _choose(String type) => _run(() async {
        final result = await FilePicker.platform
            .pickFiles(type: FileType.custom, allowedExtensions: ['json']);
        final filePath = result?.files.single.path;
        if (filePath == null) return;
        _sources[type] = File(filePath);
        _preview = null;
        _report = '已选择 ${_sources.keys.join('、')}，请生成严格预览';
      });
  Future<void> _import() => _run(() async {
        final preview = _preview;
        if (preview == null || !mounted) return;
        final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
                    title: const Text('确认导入已预览的文本模板'),
                    content: Text(
                        '新增 ${preview.additions} 条，完全相同 ${preview.existingCount} 条。目标库 ${preview.databaseUuid}。源文件不变，同来源不同内容将停止。'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('确认此批次'))
                    ]));
        if (confirmed != true) return;
        await LegacyTemplateImporter.execute(widget.session, preview, _sources,
            confirmed: true);
        _report = '导入已完成并逐字段核对。重复执行同一预览沿用原操作号。';
      });
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Divider(),
        const Text('旧文本模板 JSON 导入'),
        Wrap(spacing: 8, children: [
          TextButton(
              onPressed: _busy ? null : () => _choose('treatment'),
              child: const Text('选择治疗方案 JSON')),
          TextButton(
              onPressed: _busy ? null : () => _choose('notes'),
              child: const Text('选择注意事项 JSON')),
          TextButton(
              onPressed: _busy || _sources.isEmpty
                  ? null
                  : () => _run(() async {
                        _preview = null;
                        final preview = await LegacyTemplateImporter.preview(
                            widget.session, _sources);
                        _preview = preview;
                        _report = const JsonEncoder.withIndent('  ')
                            .convert(preview.toReport());
                      }),
              child: const Text('严格预览与差异报告')),
          FilledButton(
              onPressed: _busy || _preview == null ? null : _import,
              child: const Text('确认并导入')),
        ]),
        if (_busy) const LinearProgressIndicator(),
        SelectableText(_report),
      ]);
}
