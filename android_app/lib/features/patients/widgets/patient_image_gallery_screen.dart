import 'dart:async';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/confirm_dialogs.dart';
import '../../../widgets/toast_manager.dart';
import '../services/patient_image_repository.dart';
import 'patient_image_sources.dart';

/// 全屏预览：组内左右滑动；原图按页懒加载（先显示缩略图）。
/// 支持双指缩放/拖动；下载写入系统相册（MediaStore），只用数据库原图。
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
  static const _galleryChannel = MethodChannel('dentist_app/gallery_saver');

  late final List<PatientImageItem> _images = [...widget.group.images];
  late String _description = widget.group.description;
  late int _index = widget.initialIndex.clamp(0, _images.length - 1);
  late final PageController _pages = PageController(initialPage: _index);
  final Map<int, Future<Uint8List?>> _full = {};
  final Map<int, TransformationController> _transforms = {};
  bool _changed = false;
  bool _busy = false;
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    for (final t in _transforms.values) {
      t.dispose();
    }
    super.dispose();
  }

  /// 懒加载原图。失败结果不长期缓存，便于联网后重试。
  Future<Uint8List?> _load(int id, {bool force = false}) {
    if (force) {
      _full.remove(id);
    }
    return _full.putIfAbsent(id, () async {
      final bytes = await widget.repository.loadFullImage(id);
      if (bytes == null || bytes.isEmpty) {
        // 去掉失败 Future，下次可再请求
        scheduleMicrotask(() => _full.remove(id));
      }
      return bytes;
    });
  }

  TransformationController _transformFor(int id) =>
      _transforms.putIfAbsent(id, TransformationController.new);

  void _onTransform(int id) {
    final scale = _transformFor(id).value.getMaxScaleOnAxis();
    final zoomed = scale > 1.05;
    if (zoomed != _zoomed && mounted) {
      setState(() => _zoomed = zoomed);
    }
  }

  void _close() => Navigator.of(context).pop(_changed);

  Future<void> _edit() async {
    if (!allowWriteEntry(context)) return;
    final text = await showEditImageDescriptionDialog(context, _description);
    if (text == null || text == _description || !mounted) return;
    if (!allowWriteEntry(context)) return;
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
    if (!allowWriteEntry(context)) return;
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
        _transforms.remove(image.id)?.dispose();
        if (_index >= _images.length) _index = _images.length - 1;
        _zoomed = false;
      });
    } catch (e) {
      if (mounted) SuccessToastManager.showError(context, message: '删除失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _guessExtension(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46) {
      return 'webp';
    }
    return 'jpg';
  }

  String _formatBytes(int n) {
    if (n < 1024) {
      return '$n B';
    }
    if (n < 1024 * 1024) {
      final digits = n < 10 * 1024 ? 1 : 0;
      return '${(n / 1024).toStringAsFixed(digits)} KB';
    }
    return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// 写入系统相册；经临时文件交给原生 MediaStore，避免大图 Binder 限制。
  /// 成功返回 content uri，失败抛出带中文说明的异常。
  Future<String> _saveToAlbum(Uint8List bytes, String fileName) async {
    final temp = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}gallery_dl_$fileName',
    );
    try {
      await temp.writeAsBytes(bytes, flush: true);
      final uri = await _galleryChannel.invokeMethod<String>('saveImage', {
        'filePath': temp.path,
        'fileName': fileName,
      });
      if (uri == null || uri.isEmpty) {
        throw StateError('相册写入失败');
      }
      return uri;
    } on MissingPluginException {
      throw StateError('相册组件未就绪，请完全退出应用后重新打开再试（不要只用热重载）');
    } on PlatformException catch (e) {
      final detail = (e.message ?? '').trim();
      throw StateError(detail.isEmpty ? '相册写入失败' : detail);
    } finally {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
    }
  }

  Future<void> _download() async {
    if (_busy) return;
    final image = _images[_index];
    setState(() => _busy = true);

    final progress = ValueNotifier<String>(
      image.fileSize > 0
          ? '正在获取原图（约 ${_formatBytes(image.fileSize)}）…'
          : '正在获取原图…',
    );

    // 先弹出进度框并等到真正入栈，避免完成后误 pop 掉预览页本身
    final progressDialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            key: const ValueKey('gallery_download_progress'),
            content: ValueListenableBuilder<String>(
              valueListenable: progress,
              builder:
                  (_, label, __) => Row(
                    children: [
                      const SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    ],
                  ),
            ),
          ),
        );
      },
    );
    // showDialog 内部 push 是同步的，入栈后用标志保证只 pop 一次进度框
    var dialogVisible = true;

    void closeProgress() {
      if (!dialogVisible || !mounted) return;
      dialogVisible = false;
      Navigator.of(context, rootNavigator: true).pop();
    }

    try {
      // 强制重新拉取数据库/主库原图，禁止回退缩略图
      final bytes = await _load(image.id, force: true);
      if (bytes == null || bytes.isEmpty) {
        throw StateError('无法获取原图，请确认已联网后重试');
      }

      progress.value = '正在保存到相册（${_formatBytes(bytes.length)}）…';

      final stamp = DateTime.now().millisecondsSinceEpoch;
      final ext = _guessExtension(bytes);
      final fileName = 'patient_${widget.group.id}_${image.id}_$stamp.$ext';

      await _saveToAlbum(bytes, fileName);

      closeProgress();
      await progressDialog;
      if (mounted) {
        SuccessToastManager.show(context, message: '下载成功');
      }
    } catch (e) {
      closeProgress();
      try {
        await progressDialog;
      } catch (_) {}
      if (!mounted) return;
      final msg = e is StateError ? e.message : '$e';
      SuccessToastManager.showError(context, message: '下载失败：$msg');
    } finally {
      progress.dispose();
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
      final transform = _transformFor(item.id);
      return Stack(
        alignment: Alignment.center,
        children: [
          if (bytes != null)
            InteractiveViewer(
              transformationController: transform,
              minScale: 1,
              maxScale: 5,
              clipBehavior: Clip.none,
              onInteractionUpdate: (_) => _onTransform(item.id),
              onInteractionEnd: (_) => _onTransform(item.id),
              child: SizedBox.expand(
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
          actions: [
            IconButton(
              key: const ValueKey('gallery_download'),
              tooltip: '下载原图到相册',
              icon: const Icon(Icons.download_outlined),
              onPressed: _busy ? null : _download,
            ),
            if (widget.canManage) ...[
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
            ],
          ],
        ),
        body: PageView.builder(
          controller: _pages,
          physics:
              _zoomed
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
          itemCount: _images.length,
          onPageChanged: (i) {
            final prev = _images[_index];
            _transformFor(prev.id).value = Matrix4.identity();
            setState(() {
              _index = i;
              _zoomed = false;
            });
          },
          itemBuilder: (_, i) => _page(_images[i]),
        ),
      ),
    );
  }
}
