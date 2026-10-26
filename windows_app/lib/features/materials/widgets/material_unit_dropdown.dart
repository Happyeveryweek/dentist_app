import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

/// 单位输入 + 常用单位下拉；高度/边框对齐 [MaterialFormField]。
class MaterialUnitDropdown extends StatelessWidget {
  final TextEditingController controller;
  final List<String> options;
  final Function(String) onSelected;

  const MaterialUnitDropdown({
    Key? key,
    required this.controller,
    required this.options,
    required this.onSelected,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: tokens.border),
    );
    final focused = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: tokens.primaryAccent, width: 1.5),
    );

    return TextField(
      controller: controller,
      style: TextStyle(
        fontSize: 13,
        height: 1.25,
        color: context.colors.onSurface,
      ),
      decoration: InputDecoration(
        hintText: '例如: 个',
        hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
        border: border,
        enabledBorder: border,
        focusedBorder: focused,
        disabledBorder: border,
        filled: true,
        fillColor: tokens.inputBackground,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        suffixIcon: PopupMenuButton<String>(
          tooltip: '常用单位',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(maxHeight: 240, minWidth: 180),
          offset: const Offset(0, 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 8,
          onSelected: onSelected,
          icon: Icon(
            Icons.expand_more_rounded,
            size: 20,
            color: tokens.textMuted,
          ),
          itemBuilder: (context) => [
            PopupMenuItem<String>(
              enabled: false,
              height: 40,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      tokens.primaryAccent,
                      tokens.primaryAccent.withValues(alpha: 0.8),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.straighten_rounded,
                        size: 16, color: context.colors.onPrimary),
                    const SizedBox(width: 8),
                    Text(
                      '常用单位',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.colors.onPrimary,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: context.colors.onPrimary.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${options.length}个',
                        style: TextStyle(
                          fontSize: 10,
                          color: context.colors.onPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const PopupMenuDivider(height: 1),
            ...options.map((unit) {
              final isSelected = controller.text == unit;
              return PopupMenuItem<String>(
                value: unit,
                height: 32,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? tokens.primaryAccent.withValues(alpha: 0.1)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: isSelected
                        ? Border.all(color: tokens.primaryAccent, width: 1)
                        : null,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isSelected
                              ? tokens.primaryAccent
                              : Colors.transparent,
                          border: Border.all(
                            color: isSelected
                                ? tokens.primaryAccent
                                : tokens.textMuted,
                            width: 1.5,
                          ),
                        ),
                        child: isSelected
                            ? Icon(Icons.check,
                                size: 10, color: context.colors.onPrimary)
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          unit,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: isSelected
                                ? tokens.primaryAccent
                                : context.colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 36,
        ),
      ),
    );
  }
}
