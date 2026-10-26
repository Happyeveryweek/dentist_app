import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/patient_material_with_images.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/clickable.dart';
import '../../../widgets/success_toast.dart';

/// 材料详情卡片组件
/// 用于在患者详情页显示单个材料及其图片
class MaterialDetailCard extends StatelessWidget {
  final PatientMaterialWithImages material;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final Function(dynamic) onImageTap;

  const MaterialDetailCard({
    Key? key,
    required this.material,
    required this.canEdit,
    required this.canDelete,
    required this.onEdit,
    required this.onDelete,
    required this.onImageTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Container(
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  tokens.primaryAccent.withValues(alpha: 0.10),
                  tokens.cardBackground,
                ],
                stops: const [0.0, 0.7],
              ),
              border: Border(
                bottom: BorderSide(color: tokens.divider),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [tokens.primaryAccent, tokens.secondaryAccent],
                    ),
                  ),
                  child: const Icon(
                    Icons.description_outlined,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        material.material.description,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.colors.onSurface,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 13,
                            color: tokens.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '创建时间: ${DateFormat('yyyy-MM-dd HH:mm').format(material.material.createdAt)}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.textMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                _buildEditButton(context),
                const SizedBox(width: 6),
                _buildDeleteButton(context),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (material.images.isNotEmpty) ...[
                  Text(
                    '相关图片 (${material.images.length}张)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildImageGrid(context),
                ] else ...[
                  _buildEmptyImagesWidget(context),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditButton(BuildContext context) {
    final tokens = context.tokens;
    return canEdit
        ? _IconOpButton(
            icon: Icons.edit_outlined,
            color: tokens.warning,
            tooltip: '编辑材料',
            onTap: onEdit,
          )
        : _IconOpButton(
            icon: Icons.lock_outline,
            color: context.colors.onSurfaceVariant,
            tooltip: '权限不足',
            muted: true,
            onTap: () => AppToastManager.showError(
              context,
              message: '您只能编辑自己医生的患者的材料',
            ),
          );
  }

  Widget _buildDeleteButton(BuildContext context) {
    final tokens = context.tokens;
    return canDelete
        ? _IconOpButton(
            icon: Icons.delete_outline,
            color: tokens.error,
            tooltip: '删除材料',
            onTap: onDelete,
          )
        : _IconOpButton(
            icon: Icons.lock_outline,
            color: context.colors.onSurfaceVariant,
            tooltip: '权限不足',
            muted: true,
            onTap: () => AppToastManager.showError(
              context,
              message: '您只能删除自己医生的患者的材料',
            ),
          );
  }

  Widget _buildImageGrid(BuildContext context) {
    final tokens = context.tokens;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var index = 0; index < material.images.length; index++)
          Clickable(
            onTap: () => onImageTap(material.images[index]),
            child: Container(
              width: 96,
              height: 72,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tokens.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildThumbnail(context, material.images[index]),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 3),
                      color: tokens.overlayScrim.withValues(alpha: 0.45),
                      child: Text(
                        material.images[index].originalName ?? '预览',
                        style: TextStyle(
                          color: context.colors.onPrimary,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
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
          ),
      ],
    );
  }

  Widget _buildThumbnail(BuildContext context, dynamic image) {
    final thumbnailData = image.thumbnailData;
    if (image.hasValidThumbnail &&
        thumbnailData != null &&
        thumbnailData.isNotEmpty) {
      return Image.memory(
        thumbnailData,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return _buildFallbackImage(context, image);
        },
      );
    } else {
      return _buildFallbackImage(context, image);
    }
  }

  Widget _buildFallbackImage(BuildContext context, dynamic image) {
    if (image.imageData.isNotEmpty) {
      return Image.memory(
        image.imageData,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: context.tokens.inputBackground,
            child: Icon(
              Icons.broken_image,
              color: context.tokens.iconMuted,
              size: 20,
            ),
          );
        },
      );
    } else {
      return Container(
        color: context.tokens.inputBackground,
        child: Icon(
          Icons.broken_image,
          color: context.tokens.iconMuted,
          size: 20,
        ),
      );
    }
  }

  Widget _buildEmptyImagesWidget(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: tokens.mutedBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.border,
          style: BorderStyle.solid,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.image_not_supported_outlined,
            color: tokens.iconMuted,
            size: 18,
          ),
          const SizedBox(width: 8),
          Text(
            '暂无相关图片',
            style: TextStyle(
              fontSize: 12,
              color: tokens.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _IconOpButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;
  final bool muted;

  const _IconOpButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          mouseCursor: SystemMouseCursors.click,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              color: muted ? tokens.divider : color.withValues(alpha: 0.10),
              border: Border.all(
                color:
                    muted ? Colors.transparent : color.withValues(alpha: 0.25),
              ),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
        ),
      ),
    );
  }
}
