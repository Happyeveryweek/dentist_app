import 'package:flutter/material.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';

import '../../../models/database_models.dart';
import '../../../widgets/toast_manager.dart';
import '../services/patient_image_repository.dart';
import 'patient_image_sources.dart';

const _quickDescriptions = ['术前', '术后', '复查', '全景片', '口内照', 'CT'];

/// 导入页：预览/移除/继续添加 → 选择新建分组或已有分组 → 说明（新建必填）→ 导入（进度）。
/// 成功时 pop(true)。
class PatientImageImportPage extends StatefulWidget {
  const PatientImageImportPage({
    super.key,
    required this.patient,
    required this.initialFiles,
    this.groups = const [],
    this.initialGroupId,
    this.repository,
  });

  final Patient patient;
  final List<PendingPatientImage> initialFiles;
  final List<PatientImageGroup> groups;
  final int? initialGroupId;
  final PatientImageRepository? repository;

  @override
  State<PatientImageImportPage> createState() => _PatientImageImportPageState();
}

class _PatientImageImportPageState extends State<PatientImageImportPage> {
  final _description = TextEditingController();
  late final List<PendingPatientImage> _files = [...widget.initialFiles];
  late int? _group =
      widget.groups.any((g) => g.id == widget.initialGroupId)
          ? widget.initialGroupId
          : null;
  bool _busy = false;
  int _done = 0;
  String? _descriptionError;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _addMore() async {
    final source = await showPatientImageSourceSheet(context);
    if (source == null || !mounted) return;
    try {
      final picked = await pickPatientImages(source);
      if (picked == null || !mounted) return;
      setState(() => _files.addAll(picked.files));
      if (picked.rejected.isNotEmpty) {
        SuccessToastManager.showError(
          context,
          message:
              '${picked.rejected.length} 张未添加：${picked.rejected.values.first}',
        );
      }
    } catch (e) {
      if (mounted) SuccessToastManager.showError(context, message: '选择图片失败：$e');
    }
  }

  Future<void> _submit() async {
    if (!allowWriteEntry(context)) return;
    if (_busy) return;
    if (_files.isEmpty) {
      SuccessToastManager.showError(context, message: '请先选择图片');
      return;
    }
    if (_group == null && _description.text.trim().isEmpty) {
      setState(() => _descriptionError = '请填写说明');
      return;
    }
    final patientId = widget.patient.id;
    if (patientId == null) return;
    setState(() {
      _busy = true;
      _done = 0;
    });
    try {
      final repo =
          widget.repository ?? await resolvePatientImageRepository(context);
      final result = await repo.importImages(
        patientId: patientId,
        files: _files,
        description: _description.text,
        groupId: _group,
        onProgress: (i, _, _) {
          if (mounted) setState(() => _done = i);
        },
      );
      if (!mounted) return;
      if (result.saved == 0) {
        setState(() => _busy = false);
        SuccessToastManager.showError(
          context,
          message: '导入失败：${result.failures.values.firstOrNull ?? '未知错误'}',
        );
        return;
      }
      final notes = [
        if (result.failures.isNotEmpty) '${result.failures.length} 张失败',
        if (result.firstFrameOnly > 0) '${result.firstFrameOnly} 张动图仅保留首帧',
      ];
      final message =
          '已导入 ${result.saved} 张${notes.isEmpty ? '' : '，${notes.join('，')}'}';
      if (result.failures.isEmpty) {
        SuccessToastManager.show(context, message: message);
      } else {
        SuccessToastManager.showError(context, message: message);
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      SuccessToastManager.showError(context, message: '导入失败：$e');
    }
  }

  Widget _section(String title, Widget child, {Widget? trailing}) => Container(
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: kImgText,
                ),
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );

  Widget _previewGrid() {
    final tiles = <Widget>[
      for (var i = 0; i < _files.length; i++)
        Stack(
          key: ValueKey('pending_$i'),
          fit: StackFit.expand,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                _files[i].bytes,
                fit: BoxFit.cover,
                cacheWidth: 240,
                gaplessPlayback: true,
                errorBuilder:
                    (_, _, _) => Container(
                      color: kImgBg,
                      child: const Icon(Icons.broken_image, color: kImgHint),
                    ),
              ),
            ),
            if (!_busy)
              Positioned(
                top: 2,
                right: 2,
                child: GestureDetector(
                  key: ValueKey('remove_pending_$i'),
                  onTap: () => setState(() => _files.removeAt(i)),
                  child: const CircleAvatar(
                    radius: 11,
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.close, size: 14, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      if (!_busy)
        InkWell(
          key: const ValueKey('add_more_images'),
          onTap: _addMore,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            decoration: BoxDecoration(
              color: kImgBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDADCE0)),
            ),
            child: const Icon(Icons.add, color: kImgPrimary),
          ),
        ),
    ];
    return GridView.count(
      crossAxisCount: 4,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: tiles,
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _files.length;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: kImgBg,
        appBar: AppBar(
          title: Text('导入图片 · ${widget.patient.name}'),
          backgroundColor: Colors.white,
          foregroundColor: kImgText,
          elevation: 0,
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _section(
              '已选 $total 张',
              total == 0
                  ? Column(
                    children: [
                      const Text('还没有图片', style: TextStyle(color: kImgHint)),
                      TextButton.icon(
                        onPressed: _busy ? null : _addMore,
                        icon: const Icon(Icons.add),
                        label: const Text('添加图片'),
                      ),
                    ],
                  )
                  : _previewGrid(),
            ),
            if (widget.groups.isNotEmpty)
              _section(
                '保存到',
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('group_new'),
                      label: const Text('新建分组'),
                      selected: _group == null,
                      onSelected:
                          _busy ? null : (_) => setState(() => _group = null),
                    ),
                    for (final g in widget.groups)
                      ChoiceChip(
                        key: ValueKey('group_${g.id}'),
                        label: Text(
                          '${g.description}（${g.images.length}）',
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: _group == g.id,
                        onSelected:
                            _busy
                                ? null
                                : (_) => setState(() {
                                  _group = g.id;
                                  _descriptionError = null;
                                }),
                      ),
                  ],
                ),
              ),
            if (_group == null)
              _section(
                '说明 *',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const ValueKey('import_description'),
                      controller: _description,
                      enabled: !_busy,
                      maxLength: 50,
                      onChanged: (_) {
                        if (_descriptionError != null) {
                          setState(() => _descriptionError = null);
                        }
                      },
                      decoration: InputDecoration(
                        hintText: '如：术前全景片',
                        errorText: _descriptionError,
                        filled: true,
                        fillColor: kImgBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final q in _quickDescriptions)
                          ActionChip(
                            label: Text(q),
                            onPressed:
                                _busy
                                    ? null
                                    : () => setState(() {
                                      _description.text = q;
                                      _descriptionError = null;
                                    }),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                '图片会压缩到长边 2048 像素；单张不超过 20MB；GIF 仅保留首帧。',
                style: TextStyle(fontSize: 12, color: kImgHint),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_busy) ...[
                  LinearProgressIndicator(
                    value: total == 0 ? null : _done / total,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _done >= total ? '正在保存…' : '正在处理 ${_done + 1}/$total',
                    style: const TextStyle(fontSize: 12, color: kImgSub),
                  ),
                  const SizedBox(height: 6),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    key: const ValueKey('import_submit'),
                    onPressed: _busy || total == 0 ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: kImgPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(_busy ? '导入中…' : '导入 $total 张'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
