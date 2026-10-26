import 'package:flutter/material.dart';
import 'original_image_hint.dart';
import 'package:provider/provider.dart';
import '../../../models/patient.dart';
import '../../../models/material_image.dart';
import '../../../providers/patient_provider.dart';
import '../../../providers/user_provider.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/success_toast.dart';
import 'single_material_editor.dart';
import 'material_detail_card.dart';
import 'material_empty_state.dart';
import '../../../utils/log_manager.dart';
import 'package:dentist_app_windows/utils/refresh_with_sync.dart';

/// 详情页材料管理器
/// 在患者详情页的材料标签页中使用
class MaterialDetailManager extends StatefulWidget {
  final Patient patient;
  final VoidCallback? onMaterialsChanged;

  const MaterialDetailManager({
    Key? key,
    required this.patient,
    this.onMaterialsChanged,
  }) : super(key: key);

  @override
  State<MaterialDetailManager> createState() => _MaterialDetailManagerState();
}

class _MaterialDetailManagerState extends State<MaterialDetailManager> {
  List<PatientMaterialWithImages> _materials = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadMaterials();
  }

  /// 检查当前用户是否可以编辑该患者的材料
  bool _canEditPatientMaterials() {
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final currentUser = userProvider.currentUser;

      if (currentUser == null) {
        return false;
      }

      // 管理员拥有所有权限
      if (currentUser.isAdmin) {
        return true;
      }

      // 普通医生只能编辑自己的患者的材料
      // 如果患者没有指定医生，或者当前用户的医生与患者的医生匹配，则允许编辑
      if (widget.patient.doctor?.isNotEmpty != true) {
        // 如果患者没有指定医生，所有用户都可以编辑
        return true;
      }

      // 检查当前用户的医生是否与患者的医生匹配
      final currentUserDoctor = currentUser.doctor;
      final currentDoctorName = currentUserDoctor?.isNotEmpty == true
          ? currentUserDoctor
          : currentUser.username;

      return widget.patient.doctor == currentDoctorName;
    } catch (e) {
      LogManager.e('MaterialDetailManager', '检查患者材料编辑权限时出错', error: e);
      return false;
    }
  }

  /// 检查当前用户是否可以删除该患者的材料
  bool _canDeletePatientMaterials() {
    // 删除权限与编辑权限相同
    return _canEditPatientMaterials();
  }

  Future<void> _loadMaterials({bool showSuccessMessage = false}) async {
    if (!mounted) return;

    final patientId = widget.patient.id;
    if (patientId == null) {
      LogManager.w('MaterialDetailManager', '加载材料时患者ID为空');
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);

      // 使用缩略图模式加载，提升性能
      final materials =
          await patientProvider.getPatientMaterialsWithThumbnails(patientId);

      if (mounted) {
        setState(() {
          _materials = materials;
          _isLoading = false;
        });

        // 如果是手动刷新，显示成功提示
        if (showSuccessMessage) {
          AppToastManager.showSuccess(
            context,
            message: '材料数据已刷新',
            duration: const Duration(seconds: 2),
          );
        }
      }
    } catch (e) {
      LogManager.e('MaterialDetailManager', '加载患者材料信息失败', error: e);
      if (mounted) {
        setState(() {
          _materials = [];
          _isLoading = false;
        });

        AppToastManager.showError(
          context,
          message: '加载材料信息失败: $e',
        );
      }
    }
  }

  void _addMaterial() {
    // 检查权限
    if (!_canEditPatientMaterials()) {
      AppToastManager.showError(
        context,
        message: '您只能为自己医生的患者添加材料',
      );
      return;
    }

    final patientId = widget.patient.id;
    if (patientId == null) {
      AppToastManager.showError(
        context,
        message: '患者ID为空，无法添加材料',
      );
      return;
    }

    final onMaterialsChanged = widget.onMaterialsChanged;
    final patientProvider = context.read<PatientProvider>();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => ChangeNotifierProvider<PatientProvider>.value(
        value: patientProvider,
        child: SingleMaterialEditor(
          patientId: patientId,
          onSave: (material) {
            // 添加成功后刷新列表
            _loadMaterials();
            onMaterialsChanged?.call();
          },
        ),
      ),
    );
  }

  void _editMaterial(PatientMaterialWithImages material) {
    // 检查权限
    if (!_canEditPatientMaterials()) {
      AppToastManager.showError(
        context,
        message: '您只能编辑自己医生的患者的材料',
      );
      return;
    }

    final patientId = widget.patient.id;
    if (patientId == null) {
      AppToastManager.showError(
        context,
        message: '患者ID为空，无法编辑材料',
      );
      return;
    }

    final onMaterialsChanged = widget.onMaterialsChanged;
    final patientProvider = context.read<PatientProvider>();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => ChangeNotifierProvider<PatientProvider>.value(
        value: patientProvider,
        child: SingleMaterialEditor(
          material: material,
          patientId: patientId,
          onSave: (updatedMaterial) {
            // 编辑成功后刷新列表
            _loadMaterials();
            onMaterialsChanged?.call();
          },
        ),
      ),
    );
  }

  Future<void> _deleteMaterial(PatientMaterialWithImages material) async {
    // 检查权限
    if (!_canDeletePatientMaterials()) {
      AppToastManager.showError(
        context,
        message: '您只能删除自己医生的患者的材料',
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认删除'),
        content: Text(
            '确定要删除材料"${material.material.description}"吗？\n此操作将同时删除该材料的所有图片，且无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.tokens.error,
              foregroundColor: context.colors.onPrimary,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    final materialId = material.material.id;
    if (confirmed == true && materialId != null) {
      try {
        if (!mounted) return;
        final patientProvider =
            Provider.of<PatientProvider>(context, listen: false);
        final onMaterialsChanged = widget.onMaterialsChanged;

        // 删除材料（会级联删除相关图片）
        final success = await patientProvider.deletePatientMaterial(materialId);

        if (success) {
          // 删除成功后刷新列表
          await _loadMaterials();
          onMaterialsChanged?.call();

          if (mounted) {
            AppToastManager.showDelete(context, message: '材料已删除');
          }
        } else {
          throw Exception('删除操作失败');
        }
      } catch (e) {
        if (mounted) {
          AppToastManager.showError(
            context,
            message: '删除失败: $e',
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final imageCount =
        _materials.fold<int>(0, (sum, m) => sum + m.images.length);
    final sub = _materials.isEmpty
        ? '共 0 项材料'
        : '共 ${_materials.length} 项材料 · $imageCount 张相关图片';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.elevatedCardBackground,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [tokens.primaryAccent, tokens.secondaryAccent],
                    ),
                  ),
                  child: const Icon(
                    Icons.photo_library_outlined,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '患者材料',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.colors.onSurface,
                            ),
                          ),
                          if (!_canEditPatientMaterials()) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: tokens.warning.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: tokens.warning.withValues(alpha: 0.28),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.visibility_outlined,
                                    size: 12,
                                    color: tokens.warning,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '只读',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: tokens.warning,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        sub,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: '刷新数据',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => refreshWithSync(
                        context,
                        () => _loadMaterials(showSuccessMessage: true),
                      ),
                      borderRadius: BorderRadius.circular(10),
                      mouseCursor: SystemMouseCursors.click,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: tokens.info.withValues(alpha: 0.10),
                          border: Border.all(
                            color: tokens.info.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Icon(
                          Icons.refresh_rounded,
                          size: 16,
                          color: tokens.info,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _buildAddToolbarButton(context),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _materials.isEmpty
                    ? _buildEmptyState()
                    : _buildMaterialsList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAddToolbarButton(BuildContext context) {
    final tokens = context.tokens;
    if (!_canEditPatientMaterials()) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => AppToastManager.showError(
            context,
            message: '您只能为自己医生的患者添加材料',
          ),
          borderRadius: BorderRadius.circular(10),
          mouseCursor: SystemMouseCursors.click,
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: tokens.divider,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 15, color: tokens.textMuted),
                const SizedBox(width: 6),
                Text(
                  '权限不足',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _addMaterial,
        borderRadius: BorderRadius.circular(10),
        mouseCursor: SystemMouseCursors.click,
        child: Ink(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: tokens.primaryHeaderGradient,
            boxShadow: [
              BoxShadow(
                color: tokens.primaryAccent.withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add, size: 15, color: Colors.white),
              SizedBox(width: 6),
              Text(
                '添加材料',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return MaterialEmptyState(
      canEdit: _canEditPatientMaterials(),
      onAddMaterial: _addMaterial,
    );
  }

  Widget _buildMaterialsList() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCol = constraints.maxWidth >= 900;

        Widget cardFor(int index) {
          final material = _materials[index];
          return MaterialDetailCard(
            material: material,
            canEdit: _canEditPatientMaterials(),
            canDelete: _canDeletePatientMaterials(),
            onEdit: () => _editMaterial(material),
            onDelete: () => _deleteMaterial(material),
            onImageTap: (image) => _showImageDetail(image),
          );
        }

        if (!twoCol) {
          return ListView.separated(
            itemCount: _materials.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) => cardFor(index),
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < _materials.length; i += 2) {
          rows.add(
            Padding(
              padding: EdgeInsets.only(
                bottom: i + 2 < _materials.length ? 12 : 0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cardFor(i)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: i + 1 < _materials.length
                        ? cardFor(i + 1)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }

        return ListView(children: rows);
      },
    );
  }

  void _showImageDetail(MaterialImage image) async {
    // 如果图片ID存在，重新从数据库加载完整的原图数据
    MaterialImage fullImage = image;
    final imageId = image.id;

    if (imageId != null) {
      try {
        final patientProvider =
            Provider.of<PatientProvider>(context, listen: false);

        // 重新加载完整的图片数据（包含原图）
        final fullImageData = await patientProvider.getMaterialImage(imageId);
        if (fullImageData != null) {
          fullImage = fullImageData;
        } else {
          LogManager.e('MaterialDetailManager', '无法加载原图数据，使用缓存的图片');
        }
      } catch (e) {
        LogManager.e('MaterialDetailManager', '加载原图数据失败，使用缓存的图片', error: e);
      }
    }

    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: 1600,
            maxHeight: 1200,
          ),
          decoration: BoxDecoration(
            color: context.tokens.cardBackground,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: context.colors.onSurface.withValues(alpha: 0.25),
                blurRadius: 15,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 标题栏 - 使用蓝色横条
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  gradient: context.tokens.primaryHeaderGradient,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(12),
                    topRight: Radius.circular(12),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.photo,
                      color: context.colors.onPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        fullImage.originalName ?? '图片详情',
                        style: TextStyle(
                          color: context.colors.onPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close,
                          color: context.colors.onPrimary, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: '关闭',
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                  ],
                ),
              ),

              // 图片内容 - 直接显示原图数据
              Expanded(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 4.0,
                  child: fullImage.imageData.isNotEmpty
                      ? Image.memory(
                          fullImage.imageData,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) {
                            LogManager.e('MaterialDetailManager', '原图显示失败',
                                error: error);
                            return Container(
                              width: 400,
                              height: 300,
                              color: context.tokens.pageBackground,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.broken_image,
                                    color: context.tokens.iconMuted,
                                    size: 64,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    '图片加载失败',
                                    style: TextStyle(
                                      color: context.tokens.textMuted,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )
                      : (fullImage.thumbnailData?.isNotEmpty ?? false)
                          ? ThumbnailWithOriginalHint(
                              thumbnail: fullImage.thumbnailData!)
                          : Container(
                              width: 400,
                              height: 300,
                              color: context.tokens.pageBackground,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.image_not_supported,
                                    color: context.tokens.iconMuted,
                                    size: 64,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    '图片数据不可用',
                                    style: TextStyle(
                                      color: context.tokens.textMuted,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                ),
              ),

              // 底部信息栏
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: context.tokens.pageBackground,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(12),
                    bottomRight: Radius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: context.tokens.iconMuted,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '文件大小: ${(fullImage.fileSize / 1024).toStringAsFixed(1)} KB',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.tokens.textMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: context.tokens.primaryAccent
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        fullImage.imageType.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          color: context.tokens.primaryAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
