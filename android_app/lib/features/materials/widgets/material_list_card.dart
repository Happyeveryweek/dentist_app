import 'package:flutter/material.dart';

import 'package:dentist_app/widgets/list_card_icon_action.dart';
import '../../../models/material.dart';

/// \u6750\u6599\u5217\u8868\u8f6f\u5361\u7247 \u00b7 \u9996\u5b57\u8272\u5757 + \u7c7b\u578b chip + \u7f16\u8f91/\u5220\u9664\u6587\u5b57\u94ae
class MaterialListCard extends StatelessWidget {
  const MaterialListCard({
    super.key,
    required this.material,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final DentalMaterial material;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  static const _palette = <Color>[
    Color(0xFFD97706),
    Color(0xFF1A73E8),
    Color(0xFF16A34A),
    Color(0xFF7C3AED),
    Color(0xFFDC2626),
    Color(0xFF0891B2),
  ];

  Color _avatarColor() {
    final name = material.materialName;
    final code = name.isEmpty ? 0 : name.codeUnitAt(0);
    return _palette[code % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final accent = _avatarColor();
    final soft = accent.withValues(alpha: 0.12);
    final trimmed = material.materialName.trim();
    final initial =
        trimmed.isEmpty ? '\u6750' : String.fromCharCode(trimmed.runes.first);
    final unit =
        (material.unit == null || material.unit!.trim().isEmpty)
            ? '\u672a\u8bbe\u7f6e'
            : material.unit!.trim();
    final price = material.defaultPrice;
    final priceText =
        price == price.roundToDouble()
            ? price.toStringAsFixed(0)
            : price.toStringAsFixed(1);

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8ECF2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0E142850),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        material.materialName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF111827),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              material.materialType,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          Text(
                            '\u5355\u4f4d \u00b7 $unit',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '\u00a5$priceText',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ListCardActionGroup(onEdit: onEdit, onDelete: onDelete),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
