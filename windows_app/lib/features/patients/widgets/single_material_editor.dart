import '../../../services/data_sync/replica_form_mixin.dart';
import 'package:flutter/material.dart';
import 'original_image_hint.dart';
import 'package:provider/provider.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as path;
import 'package:file_picker/file_picker.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../models/patient_material.dart';
import '../../../models/material_image.dart';
import '../../../providers/patient_provider.dart';
import '../../../utils/image_compressor.dart';
import '../../../widgets/clickable.dart';
import '../../../widgets/success_toast.dart';
import '../../../utils/log_manager.dart';
import '../../../services/data_sync/replica_data_sources.dart';

/// 单组材料编辑器
/// 用于添加新材料组或编辑现有材料组
class SingleMaterialEditor extends StatefulWidget {
  final PatientMaterialWithImages? material; // null表示添加，非null表示编辑
  final int patientId;
  final Function(PatientMaterialWithImages) onSave;
  final VoidCallback? onCancel;

  const SingleMaterialEditor({
    Key? key,
    this.material,
    required this.patientId,
    required this.onSave,
    this.onCancel,
  }) : super(key: key);

  @override
  State<SingleMaterialEditor> createState() => _SingleMaterialEditorState();
}

class _SingleMaterialEditorState extends State<SingleMaterialEditor>
    with ReplicaFormMixin<SingleMaterialEditor> {
  final TextEditingController _descriptionController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  List<MaterialImage> _images = [];
  bool _isLoading = false;
  bool _isSaving = false;
  int _saveProgressCurrent = 0;
  int _saveProgressTotal = 0;
  String _saveProgressName = '';
  String _saveProgressPhase = '';
  double _saveProgressValue = 0;

  // 记录要删除的图片ID（仅编辑模式）
  final Set<int> _imagesToDelete = {};

  @override
  void initState() {
    super.initState();
    final initialReplicaRow = widget.material?.material;
    initializeReplicaEdit(displayedRows: {
      if (initialReplicaRow != null && initialReplicaRow.id != null)
        'patient_materials:${initialReplicaRow.id}': initialReplicaRow.toMap(),
    });
    _initializeData();
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  void _initializeData() {
    final material = widget.material;
    if (material != null) {
      // 编辑模式：加载现有数据
      _descriptionController.text = material.material.description;
      _images = List.from(material.images);
    }
  }

  Future<void> _pickImages() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'],
      );

      if (result != null) {
        setState(() {
          _isLoading = true;
        });

        for (PlatformFile file in result.files) {
          final filePath = file.path;
          if (filePath != null) {
            // 创建临时的MaterialImage对象，用于预览
            final materialImage = MaterialImage(
              materialId: 0, // 临时ID
              imageData: Uint8List(0), // 临时数据
              imageType:
                  path.extension(filePath).toLowerCase().replaceFirst('.', ''),
              fileSize: file.size,
              originalName: filePath, // 存储文件路径用于后续处理
              hasThumbnail: false,
            );

            _images.add(materialImage);
          }
        }

        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('选择图片失败: $e'),
            backgroundColor: context.tokens.error,
          ),
        );
      }
    }
  }

  bool _isExistingImage(MaterialImage image) {
    final imageId = image.id;
    return imageId != null && imageId != 0;
  }

  bool _isPendingLocalImage(MaterialImage image) {
    if (_isExistingImage(image)) return false;
    final originalName = image.originalName;
    return originalName != null &&
        originalName.isNotEmpty &&
        !originalName.startsWith('http');
  }

  void _showSaveProgress({
    required int current,
    required int total,
    required String fileName,
    required String phase,
    required double value,
  }) {
    if (!mounted) return;
    setState(() {
      _saveProgressCurrent = current;
      _saveProgressTotal = total;
      _saveProgressName = fileName;
      _saveProgressPhase = phase;
      _saveProgressValue = value;
    });
  }

  void _removeImage(int index) {
    final image = _images[index];
    final imageId = image.id;

    setState(() {
      // 如果是现有图片（有ID），记录到删除列表
      if (imageId != null && imageId != 0) {
        _imagesToDelete.add(imageId);
      }

      _images.removeAt(index);
    });
  }

  Future<void> _saveMaterial() => runReplicaEdit(_persistReplicaForm);

  Future<void> _persistReplicaForm() async {
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    if (_images.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('请至少添加一张图片'),
          backgroundColor: context.tokens.warning,
        ),
      );
      return;
    }

    setState(() {
      _isSaving = true;
      _saveProgressCurrent = 0;
      _saveProgressTotal = 0;
      _saveProgressName = '';
      _saveProgressPhase = '';
      _saveProgressValue = 0;
    });

    try {
      final patientProvider =
          Provider.of<PatientProvider>(context, listen: false);

      // 创建或更新材料对象
      final existingMaterial = widget.material;
      PatientMaterial material;
      if (existingMaterial != null) {
        // 编辑模式：更新现有材料
        material = existingMaterial.material.copyWith(
          description: _descriptionController.text.trim(),
        );
      } else {
        // 添加模式：创建新材料
        material = PatientMaterial(
          patientId: widget.patientId,
          description: _descriptionController.text.trim(),
          createdAt: DateTime.now(),
        );
      }

      // 保存材料描述
      final aggregate = boundReplicaSession != null;
      PatientMaterial savedMaterial;
      if (aggregate) {
        savedMaterial = material;
      } else if (material.id == null) {
        savedMaterial = await patientProvider.addPatientMaterial(material);
      } else {
        await patientProvider.updatePatientMaterial(material);
        savedMaterial = material;
      }

      // 处理要删除的图片
      for (int imageId in aggregate ? <int>[] : _imagesToDelete) {
        try {
          await patientProvider.deleteMaterialImage(imageId);
        } catch (e) {
          LogManager.e('SingleMaterialEditor', '删除图片失败: ID=$imageId, 错误=$e');
        }
      }

      // 处理新添加的图片
      List<MaterialImage> finalImages = [];
      final savedMaterialId = savedMaterial.id ?? (aggregate ? 0 : null);
      if (savedMaterialId == null) {
        throw Exception('保存材料后ID为空');
      }

      final pendingImages = <MaterialImage>[];
      for (final image in _images) {
        if (_isExistingImage(image)) {
          finalImages.add(image);
        } else if (_isPendingLocalImage(image)) {
          pendingImages.add(image);
        }
      }

      var failedCount = 0;
      final total = pendingImages.length;
      for (var index = 0; index < pendingImages.length; index++) {
        final image = pendingImages[index];
        final originalName = image.originalName;
        if (originalName == null || originalName.isEmpty) {
          failedCount++;
          continue;
        }
        final displayName = path.basename(originalName);
        try {
          _showSaveProgress(
            current: index + 1,
            total: total,
            fileName: displayName,
            phase: MaterialImageSaveProgress.compressingLabel,
            value: MaterialImageSaveProgress.value(
              finishedImages: index,
              totalImages: total,
              phaseFraction: MaterialImageSaveProgress.compressFraction,
            ),
          );
          final file = File(originalName);
          if (!await file.exists()) {
            failedCount++;
            LogManager.e(
              'SingleMaterialEditor',
              '保存图片失败: $originalName, 错误=文件不存在',
            );
            _showSaveProgress(
              current: index + 1,
              total: total,
              fileName: displayName,
              phase: MaterialImageSaveProgress.compressingLabel,
              value: MaterialImageSaveProgress.value(
                finishedImages: index + 1,
                totalImages: total,
                phaseFraction: MaterialImageSaveProgress.compressFraction,
              ),
            );
            continue;
          }

          final compressedResult =
              await ImageCompressor.compressImageFile(file);
          _showSaveProgress(
            current: index + 1,
            total: total,
            fileName: displayName,
            phase: MaterialImageSaveProgress.thumbnailLabel,
            value: MaterialImageSaveProgress.value(
              finishedImages: index,
              totalImages: total,
              phaseFraction: MaterialImageSaveProgress.thumbnailFraction,
            ),
          );
          final thumbnailBytes = await ImageCompressor.generateThumbnail(
            compressedResult.compressedBytes,
          );

          _showSaveProgress(
            current: index + 1,
            total: total,
            fileName: displayName,
            phase: MaterialImageSaveProgress.writingLabel,
            value: MaterialImageSaveProgress.value(
              finishedImages: index,
              totalImages: total,
              phaseFraction: MaterialImageSaveProgress.writeFraction,
            ),
          );
          final materialImage = MaterialImage(
            materialId: savedMaterialId,
            imageData: compressedResult.compressedBytes,
            imageType: compressedResult.imageType,
            fileSize: compressedResult.compressedSize,
            thumbnailData: thumbnailBytes,
            thumbnailSize: thumbnailBytes.length,
            originalName: displayName,
            hasThumbnail: true,
          );

          final savedImage = aggregate
              ? materialImage
              : await patientProvider.addMaterialImage(materialImage);
          finalImages.add(savedImage);
          _showSaveProgress(
            current: index + 1,
            total: total,
            fileName: displayName,
            phase: MaterialImageSaveProgress.writingLabel,
            value: MaterialImageSaveProgress.value(
              finishedImages: index + 1,
              totalImages: total,
              phaseFraction: MaterialImageSaveProgress.compressFraction,
            ),
          );
        } catch (e) {
          failedCount++;
          LogManager.e(
            'SingleMaterialEditor',
            '保存图片失败: $originalName, 错误=$e',
          );
          _showSaveProgress(
            current: index + 1,
            total: total,
            fileName: displayName,
            phase: MaterialImageSaveProgress.writingLabel,
            value: MaterialImageSaveProgress.value(
              finishedImages: index + 1,
              totalImages: total,
              phaseFraction: MaterialImageSaveProgress.compressFraction,
            ),
          );
        }
      }

      if (aggregate) {
        if (failedCount > 0) {
          throw StateError('有 $failedCount 张图片处理失败，本次材料尚未保存，请重试');
        }
        savedMaterial = await patientProvider.savePatientMaterialAggregate(
            material,
            finalImages.where((image) => image.id == null).toList(),
            _imagesToDelete);
        final id = savedMaterial.id;
        if (id == null) throw StateError('保存材料后 ID 为空');
        finalImages = await patientProvider.getMaterialImages(id);
      }

      if (total > 0 && mounted) {
        await WidgetsBinding.instance.endOfFrame;
      }

      // 创建最终的材料对象
      final finalMaterial = PatientMaterialWithImages(
        material: savedMaterial,
        images: finalImages,
      );

      // 调用回调
      widget.onSave(finalMaterial);

      if (mounted) {
        if (failedCount > 0) {
          AppToastManager.showError(
            context,
            message: '材料已保存，有 $failedCount 张图片未写入',
          );
        } else {
          AppToastManager.showSuccess(
            context,
            message: widget.material != null ? '材料更新成功' : '材料添加成功',
          );
        }
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('保存失败: $e'),
            backgroundColor: context.tokens.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;

    return PopScope(
      canPop: !_isSaving,
      child: Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.8,
          height: MediaQuery.of(context).size.height * 0.8,
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: tokens.shadow.withValues(alpha: 0.1),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            children: [
              // 标题栏
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: tokens.primaryHeaderGradient,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colors.onPrimary.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        widget.material != null
                            ? Icons.edit
                            : Icons.add_photo_alternate,
                        color: colors.onPrimary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.material != null ? '编辑患者材料' : '添加患者材料',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed:
                          _isSaving ? null : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: colors.onPrimary),
                    ),
                  ],
                ),
              ),

              // 内容区域
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 材料描述输入
                        Text(
                          '材料描述',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _descriptionController,
                          decoration: InputDecoration(
                            hintText: '请输入材料描述，如：口腔检查照片、治疗前后对比等',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                  color: tokens.primaryAccent, width: 2),
                            ),
                            filled: true,
                            fillColor: tokens.mutedBackground,
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return '请输入材料描述';
                            }
                            return null;
                          },
                          maxLines: 2,
                        ),

                        const SizedBox(height: 24),

                        // 图片管理区域
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '图片管理',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: (_isLoading || _isSaving)
                                  ? null
                                  : _pickImages,
                              icon: _isLoading
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.add_photo_alternate,
                                      size: 18),
                              label: Text(_isLoading ? '处理中...' : '添加图片'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: tokens.primaryAccent,
                                foregroundColor: colors.onPrimary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 12),

                        // 图片网格
                        Expanded(
                          child: _buildImageGrid(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 底部按钮
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: tokens.mutedBackground,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(20),
                    bottomRight: Radius.circular(20),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isSaving && _saveProgressTotal > 0) ...[
                      MaterialImageSaveProgressBanner(
                        current: _saveProgressCurrent,
                        total: _saveProgressTotal,
                        fileName: _saveProgressName,
                        phase: _saveProgressPhase,
                        value: _saveProgressValue,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: _isSaving
                              ? null
                              : () {
                                  widget.onCancel?.call();
                                  Navigator.of(context).pop();
                                },
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: _isSaving ? null : _saveMaterial,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: tokens.primaryAccent,
                            foregroundColor: colors.onPrimary,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: _isSaving
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.onPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Text('保存中...'),
                                  ],
                                )
                              : Text(widget.material != null ? '更新' : '保存'),
                        ),
                      ],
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

  Widget _buildImageGrid() {
    if (_images.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: context.tokens.mutedBackground,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: context.tokens.divider, style: BorderStyle.solid),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.photo_library_outlined,
                size: 64,
                color: context.tokens.iconMuted,
              ),
              const SizedBox(height: 16),
              Text(
                '暂无图片',
                style: TextStyle(
                  fontSize: 16,
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '点击上方"添加图片"按钮选择图片',
                style: TextStyle(
                  fontSize: 14,
                  color: context.tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 8, // 从4增加到8，与查看页面保持一致
        crossAxisSpacing: 3, // 从12减少到3
        mainAxisSpacing: 3, // 从12减少到3
        childAspectRatio: 1,
      ),
      itemCount: _images.length,
      itemBuilder: (context, index) {
        final image = _images[index];
        return _buildImageCard(image, index);
      },
    );
  }

  Widget _buildImageCard(MaterialImage image, int index) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6), // 从8减少到6
        border: Border.all(color: context.tokens.divider, width: 1),
        boxShadow: [
          BoxShadow(
            color: context.tokens.shadow.withValues(alpha: 0.1),
            blurRadius: 2, // 从4减少到2
            offset: const Offset(0, 1), // 从(0,2)减少到(0,1)
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          children: [
            // 图片显示 - 调整边距，添加点击放大功能
            Positioned(
              left: 2, // 添加小边距
              top: 2,
              right: 2,
              bottom: 2,
              child: Clickable(
                onTap: () => _showImageDetail(image, index),
                child: _buildImageWidget(image),
              ),
            ),

            // 删除按钮 - 调整大小和位置
            Positioned(
              top: 1,
              right: 1,
              child: Clickable(
                onTap: _isSaving ? null : () => _removeImage(index),
                child: Container(
                  width: 16, // 从24减少到16
                  height: 16, // 从24减少到16
                  decoration: BoxDecoration(
                    color: context.tokens.error.withValues(alpha: 0.8),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close,
                    color: context.colors.onPrimary,
                    size: 10, // 从16减少到10
                  ),
                ),
              ),
            ),

            // 图片名称显示
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                decoration: BoxDecoration(
                  color: context.tokens.overlayScrim,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(6),
                    bottomRight: Radius.circular(6),
                  ),
                ),
                child: Text(
                  image.materialId == null
                      ? image.associationLabel
                      : _getImageDisplayName(image, index),
                  style: TextStyle(
                    color: context.colors.onPrimary,
                    fontSize: 8,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageWidget(MaterialImage image) {
    final originalName = image.originalName;
    final thumbnailData = image.thumbnailData;

    // 如果是新选择的图片（有文件路径）
    if (originalName != null &&
        originalName.isNotEmpty &&
        !originalName.startsWith('http') &&
        (image.id == null || image.id == 0)) {
      final file = File(originalName);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: context.tokens.border,
              child: Icon(
                Icons.broken_image,
                color: context.tokens.iconMuted,
                size: 32,
              ),
            );
          },
        );
      }
    }

    // 如果是现有图片（有缩略图数据）
    if (thumbnailData != null && thumbnailData.isNotEmpty) {
      return Image.memory(
        thumbnailData,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: context.tokens.border,
            child: Icon(
              Icons.broken_image,
              color: context.tokens.iconMuted,
              size: 32,
            ),
          );
        },
      );
    }

    // 如果是现有图片（有原图数据）
    if (image.imageData.isNotEmpty) {
      return Image.memory(
        image.imageData,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: context.tokens.border,
            child: Icon(
              Icons.broken_image,
              color: context.tokens.iconMuted,
              size: 32,
            ),
          );
        },
      );
    }

    // 默认占位符
    return Container(
      color: context.tokens.border,
      child: Icon(
        Icons.image,
        color: context.tokens.iconMuted,
        size: 32,
      ),
    );
  }

  // 获取图片显示名称
  String _getImageDisplayName(MaterialImage image, int index) {
    final originalName = image.originalName;
    if (originalName != null && originalName.isNotEmpty) {
      // 如果是文件路径，提取文件名
      if (originalName.contains('/') || originalName.contains('\\')) {
        return path.basename(originalName);
      }
      return originalName;
    }

    return '图片${index + 1}';
  }

  // 显示图片详情
  void _showImageDetail(MaterialImage image, int index) async {
    // 如果是已保存的图片且有ID，重新从数据库加载完整的原图数据
    MaterialImage fullImage = image;
    final imageId = image.id;

    if (imageId != null && imageId > 0) {
      try {
        final patientProvider =
            Provider.of<PatientProvider>(context, listen: false);

        // 重新加载完整的图片数据（包含原图）
        final fullImageData = await patientProvider.getMaterialImage(imageId);
        if (fullImageData != null) {
          fullImage = fullImageData;
        } else {
          LogManager.e('SingleMaterialEditor', '无法加载原图数据，使用缓存的图片');
        }
      } catch (e) {
        LogManager.e('SingleMaterialEditor', '加载原图数据失败，使用缓存的图片', error: e);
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
                color: context.tokens.shadow.withValues(alpha: 0.25),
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
                        fullImage.materialId == null
                            ? '${_getImageDisplayName(fullImage, index)} · ${fullImage.associationLabel}'
                            : _getImageDisplayName(fullImage, index),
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
                  child: _buildFullSizeImage(fullImage),
                ),
              ),

              // 底部信息栏
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: context.tokens.mutedBackground,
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
                          color: context.colors.onSurfaceVariant,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '文件大小: ${(fullImage.fileSize / 1024).toStringAsFixed(1)} KB',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.colors.onSurfaceVariant,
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

  // 构建全尺寸图片
  Widget _buildFullSizeImage(MaterialImage image) {
    final originalName = image.originalName;
    final thumbnailData = image.thumbnailData;

    // 如果是新选择的图片（有文件路径）
    if (originalName != null &&
        originalName.isNotEmpty &&
        !originalName.startsWith('http') &&
        (image.id == null || image.id == 0)) {
      final file = File(originalName);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return _buildErrorWidget();
          },
        );
      }
    }

    // 如果是现有图片（优先使用原图数据）
    if (image.imageData.isNotEmpty) {
      return Image.memory(
        image.imageData,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) {
          return _buildErrorWidget();
        },
      );
    }

    // 如果只有缩略图数据（原图未下载到本机，需联网按需取回）
    if (thumbnailData != null && thumbnailData.isNotEmpty) {
      return ThumbnailWithOriginalHint(thumbnail: thumbnailData);
    }

    return _buildErrorWidget();
  }

  Widget _buildErrorWidget() {
    return Container(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
  }
}

/// 新图片保存进度。单张内压缩、缩略图、写入分别占 60%、20%、20%。
class MaterialImageSaveProgress {
  static const compressFraction = 0.0;
  static const thumbnailFraction = 0.6;
  static const writeFraction = 0.8;

  static const compressingLabel = '压缩中';
  static const thumbnailLabel = '生成缩略图';
  static const writingLabel = '写入中';

  static double value({
    required int finishedImages,
    required int totalImages,
    required double phaseFraction,
  }) {
    if (totalImages <= 0) return 0;
    final raw = (finishedImages + phaseFraction) / totalImages;
    if (raw < 0) return 0;
    if (raw > 1) return 1;
    return raw;
  }
}

class MaterialImageSaveProgressBanner extends StatelessWidget {
  final int current;
  final int total;
  final String fileName;
  final String phase;
  final double value;

  const MaterialImageSaveProgressBanner({
    super.key,
    required this.current,
    required this.total,
    required this.fileName,
    required this.phase,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '正在处理 $current/$total',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$fileName · $phase',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 6,
            backgroundColor: tokens.divider,
            color: tokens.primaryAccent,
          ),
        ),
      ],
    );
  }
}
