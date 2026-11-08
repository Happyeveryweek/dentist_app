import 'dart:typed_data';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';

import 'package:flutter/material.dart';

import '../../../models/database_models.dart';
import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/toast_manager.dart';
import '../services/patient_image_import_service.dart';
import '../services/patient_image_repository.dart';
import 'patient_image_sources.dart';

/// 编辑页里的一个格子：已保存的图片，或尚未保存的新图。
class _Tile {
  _Tile.saved(PatientImageItem this.item) : pending = null;
  _Tile.pending(PendingPatientImage this.pending) : item = null;

  final PatientImageItem? item;
  final PendingPatientImage? pending;
}

/// 全屏「编辑分组」：改说明（必填）、勾选移除图片、向本组添加图片。
/// 所有改动先暂存在内存，点「保存」才写入；「删除整个分组」确认后立即生效。
/// 返回 true 表示数据有变化，调用方需刷新。
class PatientImageGroupEditPage extends StatefulWidget {
  const PatientImageGroupEditPage({
    super.key,
    required this.patient,
    required this.group,
    required this.repository,
    this.pickImages,
    this.prepare,
  });

  final Patient patient;
  final PatientImageGroup group;
  final PatientImageRepository repository;

  /// 测试注入：替代「来源选择 + 选图」。
  final Future<PickedImages?> Function(BuildContext context)? pickImages;

  /// 测试注入：替代后台压缩。
  final Future<PreparedPatientImage> Function(Uint8List bytes)? prepare;

  @override
  State<PatientImageGroupEditPage> createState() =>
      _PatientImageGroupEditPageState();
}

class _PatientImageGroupEditPageState extends State<PatientImageGroupEditPage> {
  late PatientImageGroup _group = widget.group;
  late final TextEditingController _text = TextEditingController(
    text: widget.group.description,
  );

  /// 待删除的已保存图片 ID。
  final Set<int> _removed = {};

  /// 待添加的新图。
  final List<PendingPatientImage> _added = [];

  /// 当前勾选（已保存图片用 ID，新图用对象本身）。
  final Set<Object> _selected = {};

  bool _changed = false;
  bool _busy = false;
  String? _error;

  PatientImageRepository get _repo => widget.repository;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<_Tile> get _tiles => [
    for (final img in _group.images)
      if (!_removed.contains(img.id)) _Tile.saved(img),
    for (final p in _added) _Tile.pending(p),
  ];

  Object _keyOf(_Tile t) => t.item?.id ?? t.pending!;

  bool get _dirty =>
      _text.text.trim() != _group.description ||
      _removed.isNotEmpty ||
      _added.isNotEmpty;

  String _date(String raw) => raw.length >= 10 ? raw.substring(0, 10) : raw;

  Future<void> _reloadGroup() async {
    final id = widget.patient.id;
    if (id == null) return;
    final groups = await _repo.loadGroups(id);
    if (!mounted) return;
    final match = groups.where((g) => g.id == _group.id);
    setState(() {
      if (match.isNotEmpty) _group = match.first;
      _removed.removeWhere((i) => !_group.images.any((img) => img.id == i));
      _selected.removeWhere(
        (k) => k is int && !_group.images.any((img) => img.id == k),
      );
    });
  }

  Future<PickedImages?> _pick() async {
    final custom = widget.pickImages;
    if (custom != null) return custom(context);
    final source = await showPatientImageSourceSheet(context);
    if (source == null || !mounted) return null;
    return pickPatientImages(source);
  }

  Future<void> _add() async {
    PickedImages? picked;
    try {
      picked = await _pick();
    } catch (e) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '选择图片失败：$e');
      }
      return;
    }
    if (picked == null || !mounted) return;
    if (picked.files.isNotEmpty) setState(() => _added.addAll(picked!.files));
    if (picked.rejected.isNotEmpty) {
      SuccessToastManager.showError(
        context,
        message:
            '${picked.rejected.length} 张未添加：${picked.rejected.values.first}',
      );
    }
  }

  /// 只在内存里移除，点保存才真正删除。
  void _removeSelected() {
    setState(() {
      for (final k in _selected) {
        if (k is int) {
          _removed.add(k);
        } else {
          _added.remove(k);
        }
      }
      _selected.clear();
    });
  }

  Future<void> _deleteGroup() async {
    final ok = await DeleteConfirmDialogManager.show(
      context,
      title: '删除分组',
      message:
          '将删除「${_group.description}」及其中 ${_group.images.length} 张图片，无法恢复。',
    );
    if (!ok || !mounted) return;
    await _removeGroup();
  }

  Future<void> _removeGroup() async {
    if (!allowWriteEntry(context)) return;
    setState(() => _busy = true);
    try {
      await _repo.deleteGroup(_group.id);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        SuccessToastManager.showError(context, message: '删除失败：$e');
      }
      return;
    }
    if (!mounted) return;
    SuccessToastManager.show(context, message: '已删除分组');
    Navigator.of(context).pop(true);
  }

  Future<void> _save() async {
    if (!allowWriteEntry(context)) return;
    final text = _text.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请填写说明');
      return;
    }
    if (!_dirty) {
      Navigator.of(context).pop(_changed);
      return;
    }
    if (_tiles.isEmpty) {
      final ok = await DeleteConfirmDialogManager.show(
        context,
        title: '删除分组',
        message: '本组图片已全部移除，保存后分组「${_group.description}」也将一并删除，无法恢复。',
        confirmText: '删除分组',
      );
      if (!ok || !mounted) return;
      await _removeGroup();
      return;
    }
    final patientId = widget.patient.id;
    if (patientId == null) return;
    setState(() => _busy = true);
    var failures = <String, String>{};
    try {
      // 先加后删：中途失败也不会丢图。每步成功后立即清掉对应暂存。
      if (_added.isNotEmpty) {
        final result = await _repo.importImages(
          patientId: patientId,
          files: List.of(_added),
          groupId: _group.id,
          prepare: widget.prepare,
        );
        failures = result.failures;
        _changed = _changed || result.saved > 0;
        _added.clear();
      }
      for (final id in List.of(_removed)) {
        await _repo.deleteImage(id);
        _changed = true;
        _removed.remove(id);
      }
      if (text != _group.description) {
        await _repo.updateDescription(_group.id, text);
        _changed = true;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _selected.clear();
      await _reloadGroup();
      if (mounted) {
        SuccessToastManager.showError(context, message: '保存失败：$e');
      }
      return;
    }
    if (!mounted) return;
    if (failures.isNotEmpty) {
      SuccessToastManager.showError(
        context,
        message: '${failures.length} 张未添加：${failures.values.first}',
      );
    } else {
      SuccessToastManager.show(context, message: '已保存');
    }
    Navigator.of(context).pop(_changed);
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_dirty) {
      final ok = await DeleteConfirmDialogManager.show(
        context,
        title: '放弃修改',
        message: '有尚未保存的修改，确定放弃吗？',
        confirmText: '放弃',
      );
      if (!ok || !mounted) return;
    }
    Navigator.of(context).pop(_changed);
  }

  Widget _card(Widget child) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0F142850),
          blurRadius: 4,
          offset: Offset(0, 1),
        ),
      ],
    ),
    child: child,
  );

  Widget _broken() => const Icon(Icons.broken_image_outlined, color: kImgHint);

  Widget _thumb(_Tile tile) {
    final key = _keyOf(tile);
    final on = _selected.contains(key);
    final bytes = tile.item?.thumbnail ?? tile.pending?.bytes;
    return GestureDetector(
      key:
          tile.item != null
              ? ValueKey('edit_thumb_${tile.item!.id}')
              : ValueKey('edit_pending_${_added.indexOf(tile.pending!)}'),
      onTap:
          _busy
              ? null
              : () => setState(
                () => on ? _selected.remove(key) : _selected.add(key),
              ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              color: kImgBg,
              child:
                  bytes == null
                      ? const Icon(Icons.image_outlined, color: kImgHint)
                      : Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => _broken(),
                      ),
            ),
          ),
          if (tile.pending != null)
            Positioned(
              left: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: kImgPrimary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  '新增',
                  style: TextStyle(fontSize: 10, color: Colors.white),
                ),
              ),
            ),
          if (on)
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kImgPrimary, width: 3),
              ),
            ),
          Positioned(
            right: 5,
            top: 5,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? kImgPrimary : Colors.black26,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child:
                  on
                      ? const Icon(Icons.check, size: 13, color: Colors.white)
                      : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _addTile() => InkWell(
    key: const ValueKey('edit_add_images'),
    onTap: _busy ? null : _add,
    borderRadius: BorderRadius.circular(10),
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF9FBEF0), width: 1.5),
        color: const Color(0xFFF8FBFF),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add, color: kImgPrimary, size: 24),
          SizedBox(height: 2),
          Text('添加图片', style: TextStyle(fontSize: 11, color: kImgPrimary)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final count = _selected.length;
    final tiles = _tiles;
    final pendingNote = [
      if (_added.isNotEmpty) '新增 ${_added.length}',
      if (_removed.isNotEmpty) '移除 ${_removed.length}',
    ].join('、');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: kImgBg,
        appBar: AppBar(
          backgroundColor: kImgBg,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            key: const ValueKey('edit_group_close'),
            icon: const Icon(Icons.close),
            onPressed: _leave,
          ),
          title: const Text(
            '编辑分组',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                key: const ValueKey('edit_group_save'),
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: kImgPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
        body: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 16),
              children: [
                _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '说明（必填）',
                        style: TextStyle(fontSize: 12, color: kImgSub),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('edit_group_description'),
                        controller: _text,
                        maxLength: 50,
                        enabled: !_busy,
                        onChanged: (_) => setState(() => _error = null),
                        decoration: InputDecoration(
                          hintText: '如：术前全景片',
                          errorText: _error,
                          counterText: '',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '导入日期 ${_date(_group.createdAt)} · 共 ${tiles.length} 张',
                        style: const TextStyle(fontSize: 12, color: kImgSub),
                      ),
                    ],
                  ),
                ),
                _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '图片',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: kImgText,
                              ),
                            ),
                          ),
                          Text(
                            count == 0 ? '点图片可多选' : '已选 $count 张',
                            style: const TextStyle(
                              fontSize: 12,
                              color: kImgSub,
                            ),
                          ),
                        ],
                      ),
                      if (pendingNote.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '待保存：$pendingNote',
                            key: const ValueKey('edit_pending_note'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: kImgPrimary,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      GridView.count(
                        crossAxisCount: 4,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          for (final t in tiles) _thumb(t),
                          _addTile(),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: Color(0xFFF1F3F4)),
                      Center(
                        child: TextButton(
                          key: const ValueKey('edit_group_delete'),
                          onPressed: _busy ? null : _deleteGroup,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFD93025),
                          ),
                          child: const Text(
                            '删除整个分组',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_busy)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x33FFFFFF),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: SizedBox(
              height: 46,
              child: FilledButton(
                key: const ValueKey('edit_group_delete_selected'),
                onPressed: count == 0 || _busy ? null : _removeSelected,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFCE8E6),
                  foregroundColor: const Color(0xFFD93025),
                  disabledBackgroundColor: const Color(0xFFF1F3F4),
                  disabledForegroundColor: kImgHint,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  '删除所选 ($count)',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
