import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/database_models.dart';
import '../../../providers/patient_image_provider.dart';
import '../../../utils/permission_utils.dart';
import '../../../widgets/management_ui.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/toast_manager.dart';
import '../services/patient_image_repository.dart';
import 'patient_image_gallery_screen.dart';
import 'patient_image_group_edit_page.dart';
import 'patient_image_import_page.dart';
import 'patient_image_sources.dart';

/// 患者详情页「患者图片」卡片：标题栏导入按钮；加载/失败/空/列表四种状态；
/// 网格只用缩略图，点开后全屏组内滑动预览。
/// 直接按（解析后的）患者 ID 读库，不再依赖 Provider 缓存键。
class PatientImagesCard extends StatefulWidget {
  const PatientImagesCard({
    super.key,
    required this.patient,
    this.repository,
    this.canManageOverride,
    this.refreshToken = 0,
  });

  final Patient patient;

  /// 测试注入。
  final PatientImageRepository? repository;
  final bool? canManageOverride;

  /// 变化时静默重新读库（患者详情下拉刷新用）。
  final int refreshToken;

  @override
  State<PatientImagesCard> createState() => _PatientImagesCardState();
}

class _PatientImagesCardState extends State<PatientImagesCard> {
  List<PatientImageGroup>? _groups;
  Object? _error;
  bool _canManage = false;
  int _token = 0;
  PatientImageProvider? _provider;

  @override
  void initState() {
    super.initState();
    _reload();
    _checkPermission();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    PatientImageProvider? next;
    try {
      next = Provider.of<PatientImageProvider>(context, listen: false);
    } catch (_) {
      next = null;
    }
    if (!identical(next, _provider)) {
      _provider?.removeListener(_onExternalChange);
      _provider = next?..addListener(_onExternalChange);
    }
  }

  @override
  void didUpdateWidget(PatientImagesCard old) {
    super.didUpdateWidget(old);
    if (old.patient.id != widget.patient.id ||
        old.patient.doctor != widget.patient.doctor) {
      _reload();
      _checkPermission();
    } else if (old.refreshToken != widget.refreshToken) {
      _reload(silent: true);
    }
  }

  @override
  void dispose() {
    _provider?.removeListener(_onExternalChange);
    super.dispose();
  }

  void _onExternalChange() {
    if (mounted) _reload(silent: true);
  }

  Future<void> _checkPermission() async {
    final override = widget.canManageOverride;
    if (override != null) {
      setState(() => _canManage = override);
      return;
    }
    final module = await PermissionUtils.canEdit(context, 'patients');
    if (!mounted) return;
    final doctor = await PermissionUtils.canEditDoctor(
      context,
      widget.patient.doctor,
    );
    if (mounted) setState(() => _canManage = module && doctor);
  }

  Future<PatientImageRepository> _repo() async =>
      widget.repository ?? await resolvePatientImageRepository(context);

  Future<void> _reload({bool silent = false}) async {
    final token = ++_token;
    final id = widget.patient.id;
    if (!silent) {
      setState(() {
        _groups = null;
        _error = null;
      });
    }
    try {
      if (id == null) throw StateError('患者尚未保存');
      final groups = await (await _repo()).loadGroups(id);
      if (!mounted || token != _token) return;
      setState(() {
        _groups = groups;
        _error = null;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() => _error = e);
    }
  }

  Future<void> _import() async {
    final source = await showPatientImageSourceSheet(context);
    if (source == null || !mounted) return;
    PickedImages? picked;
    try {
      picked = await pickPatientImages(source);
    } catch (e) {
      if (mounted) {
        SuccessToastManager.showError(context, message: '选择图片失败：$e');
      }
      return;
    }
    if (picked == null || !mounted) return;
    if (picked.rejected.isNotEmpty) {
      SuccessToastManager.showError(
        context,
        message:
            '${picked.rejected.length} 张未添加：${picked.rejected.values.first}',
      );
    }
    if (picked.files.isEmpty) return;
    final repo = await _repo();
    if (!mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder:
            (_) => PatientImageImportPage(
              patient: widget.patient,
              initialFiles: picked!.files,
              repository: repo,
            ),
      ),
    );
    if (saved == true) await _changed();
  }

  /// 本卡片改了数据：先自己刷新，再通知 Provider 失效旧缓存。
  Future<void> _changed() async {
    await _reload(silent: true);
    _provider?.clearAllCache();
  }

  Future<void> _open(PatientImageGroup group, int index) async {
    final repo = await _repo();
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder:
            (_) => PatientImageGalleryScreen(
              group: group,
              initialIndex: index,
              repository: repo,
              canManage: _canManage,
            ),
      ),
    );
    if (changed == true) await _changed();
  }

  Future<void> _editGroup(PatientImageGroup group) async {
    final repo = await _repo();
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder:
            (_) => PatientImageGroupEditPage(
              patient: widget.patient,
              group: group,
              repository: repo,
            ),
      ),
    );
    if (changed == true) await _changed();
  }

  String _date(String raw) => raw.length >= 10 ? raw.substring(0, 10) : raw;

  Widget _header(int? count) => Row(
    children: [
      const Icon(
        Icons.photo_library_outlined,
        size: 20,
        color: AppTheme.pagePatient,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          count == null ? '患者图片' : '患者图片 · $count 张',
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: kImgText,
          ),
        ),
      ),
      if (_canManage)
        TextButton.icon(
          key: const ValueKey('patient_images_import'),
          onPressed: _groups == null ? null : () => _import(),
          icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
          label: const Text('导入'),
          style: TextButton.styleFrom(foregroundColor: AppTheme.pagePatient),
        ),
    ],
  );

  Widget _state(IconData icon, String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Center(
      child: Column(
        children: [
          Icon(icon, size: 32, color: kImgHint),
          const SizedBox(height: 8),
          Text(
            text,
            style: const TextStyle(color: kImgSub),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[const SizedBox(height: 8), action],
        ],
      ),
    ),
  );

  Widget _group(PatientImageGroup group) => Padding(
    key: ValueKey('image_group_${group.id}'),
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: group.description,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: kImgText,
                      ),
                    ),
                    TextSpan(
                      text:
                          '  ${_date(group.createdAt)} · ${group.images.length} 张',
                      style: const TextStyle(fontSize: 12, color: kImgHint),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_canManage)
              TextButton(
                key: ValueKey('group_edit_${group.id}'),
                onPressed: () => _editGroup(group),
                style: TextButton.styleFrom(
                  foregroundColor: kImgSub,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('编辑 ›', style: TextStyle(fontSize: 13)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.count(
          crossAxisCount: 4,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < group.images.length; i++)
              GestureDetector(
                key: ValueKey('image_thumb_${group.images[i].id}'),
                onTap: () => _open(group, i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    color: kImgBg,
                    child:
                        group.images[i].thumbnail == null
                            ? const Icon(Icons.image_outlined, color: kImgHint)
                            : Image.memory(
                              group.images[i].thumbnail!,
                              fit: BoxFit.cover,
                              cacheWidth: 240,
                              gaplessPlayback: true,
                              errorBuilder:
                                  (_, _, _) => const Icon(
                                    Icons.broken_image_outlined,
                                    color: kImgHint,
                                  ),
                            ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    Widget body;
    if (_error != null) {
      body = _state(
        Icons.error_outline,
        '图片加载失败\n$_error',
        action: OutlinedButton(onPressed: _reload, child: const Text('重试')),
      );
    } else if (groups == null) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (groups.isEmpty) {
      body = _state(Icons.image_not_supported_outlined, '暂无图片');
    } else {
      body = Column(children: [for (final g in groups) _group(g)]);
    }
    final count = groups?.fold<int>(0, (n, g) => n + g.images.length);
    return ManagementCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_header(_error == null ? count : null), body],
      ),
    );
  }
}
