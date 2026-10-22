import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/toast_manager.dart';
import '../services/patient_image_repository.dart';
import 'patient_image_sources.dart';

/// 全屏预览：组内左右滑动；原图按页懒加载（先显示缩略图）。
/// 有权限时可改说明、删除。退出时返回 true 表示数据有变化。
class PatientImageGalleryScreen extends StatefulWidget {
  const PatientImageGalleryScreen({
    super.key,
    required this.group,
    required this.initialIndex,
    required this.repository,
    required this.canManage,
  });

  final PatientImageGroup group;
  final int initialIndex;
  final PatientImageRepository repository;
  final bool canManage;

  @override
  State<PatientImageGalleryScreen> createState() =>
      _PatientImageGalleryScreenState();
}

class _PatientImageGalleryScreenState extends State<PatientImageGalleryScreen> {
  late final List<PatientImageItem> _images = [...widget.group.images];
  late String _description = widget.group.description;
  late int _index = widget.initialIndex.clamp(0, _images.length - 1);
  late final PageController _pages = PageController(initialPage: _index);
  final Map<int, Future<Uint8List?>> _full = {};
  bool _changed = false;
  bool _busy = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<Uint8List?> _load(int id) =>
      _full.putIfAbsent(id, () => widget.repository.loadFullImage(id));

  void _close() => Navigator.of(context).pop(_changed);

  Future<void> _edit() async {
    final text = await showEditImageDescriptionDialog(context, _description);
    if (text == null || text == _description || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.updateDescription(widget.group.id, text);
      if (!mounted) return;
      setState(() {
        _description = text;
        _changed = true;
      });
      SuccessToastManager.show(context, message: '说明已更新');
    } catch (e) {
      if (mounted) SuccessToastManager.showError(context, message: '保存失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final last = _images.length == 1;
    final ok = await DeleteConfirmDialogManager.show(
      context,
      title: last ? '删除图片及分组' : '删除图片',
      message: last ? '这是「$_description」的最后一张，删除后分组也会一并删除。' : '删除后无法恢复。',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final image = _images[_index];
      if (last) {
        await widget.repository.deleteGroup(widget.group.id);
      } else {
        await widget.repository.deleteImage(image.id);
      }
      if (!mounted) return;
      SuccessToastManager.show(context, message: '已删除');
      _changed = true;
      if (last) {
        _close();
        return;
      }
      setState(() {
        _images.removeAt(_index);
        _full.remove(image.id);
        if (_index >= _images.length) _index = _images.length - 1;
      });
    } catch (e) {
      if (mounted) SuccessToastManager.showError(context, message: '删除失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _page(PatientImageItem item) => FutureBuilder<Uint8List?>(
    future: _load(item.id),
    builder: (context, snap) {
      final bytes = snap.data ?? item.thumbnail;
      final loading = snap.connectionState != ConnectionState.done;
      final thumbnailOnly =
          !loading && snap.data == null && item.thumbnail != null;
      return Stack(
        alignment: Alignment.center,
        children: [
          if (bytes != null)
            InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            )
          else if (!loading)
            const Text('图片无法加载', style: TextStyle(color: Colors.white70)),
          if (loading) const CircularProgressIndicator(color: Colors.white70),
          if (thumbnailOnly)
            const Positioned(
              bottom: 24,
              child: DecoratedBox(
                key: ValueKey('original-needs-network'),
                decoration: BoxDecoration(
                  color: Color(0xA6000000),
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_off, size: 16, color: Colors.white),
                      SizedBox(width: 6),
                      Text(
                        '原图需联网查看',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _busy ? null : _close,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _description,
                style: const TextStyle(fontSize: 16),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${_index + 1} / ${_images.length}',
                key: const ValueKey('gallery_counter'),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
          actions:
              widget.canManage
                  ? [
                    IconButton(
                      key: const ValueKey('gallery_edit'),
                      tooltip: '改说明',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: _busy ? null : _edit,
                    ),
                    IconButton(
                      key: const ValueKey('gallery_delete'),
                      tooltip: '删除',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _busy ? null : _delete,
                    ),
                  ]
                  : null,
        ),
        body: PageView.builder(
          controller: _pages,
          itemCount: _images.length,
          onPageChanged: (i) => setState(() => _index = i),
          itemBuilder: (_, i) => _page(_images[i]),
        ),
      ),
    );
  }
}
