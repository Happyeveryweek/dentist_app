import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';

/// 患者排序：底部弹层（字段 + 升/降序），底部弹出，便于单手点击。
class PatientSortOptions {
  PatientSortOptions._();

  static const Map<String, String> sortLabels = {
    'updated': '修改时间',
    'age': '年龄',
    'medical_record': '病历号',
  };

  static String labelFor(String sort) => sortLabels[sort] ?? '修改时间';

  /// 紧凑排序弹层：选择字段与升/降序后立即回调。
  static Future<void> showDialogMenu(
    BuildContext context, {
    required String currentSort,
    required bool ascending,
    required void Function(String field, bool ascending) onApply,
  }) async {
    var draftSort = currentSort;
    var draftAscending = ascending;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            return SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        '排序',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryText,
                        ),
                      ),
                    ),
                    for (final entry in sortLabels.entries)
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        title: Text(
                          entry.value,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight:
                                draftSort == entry.key
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                            color:
                                draftSort == entry.key
                                    ? AppTheme.secondaryColor
                                    : AppTheme.primaryText,
                          ),
                        ),
                        trailing:
                            draftSort == entry.key
                                ? const Icon(
                                  Icons.check,
                                  size: 20,
                                  color: AppTheme.secondaryColor,
                                )
                                : null,
                        onTap: () {
                          setLocal(() => draftSort = entry.key);
                          onApply(draftSort, draftAscending);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment<bool>(value: true, label: Text('升序')),
                          ButtonSegment<bool>(value: false, label: Text('降序')),
                        ],
                        selected: {draftAscending},
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: WidgetStateProperty.resolveWith((
                            states,
                          ) {
                            if (states.contains(WidgetState.selected)) {
                              return Colors.white;
                            }
                            return AppTheme.secondaryText;
                          }),
                          backgroundColor: WidgetStateProperty.resolveWith((
                            states,
                          ) {
                            if (states.contains(WidgetState.selected)) {
                              return AppTheme.secondaryColor;
                            }
                            return Colors.white;
                          }),
                        ),
                        onSelectionChanged: (next) {
                          final value = next.first;
                          setLocal(() => draftAscending = value);
                          onApply(draftSort, draftAscending);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
