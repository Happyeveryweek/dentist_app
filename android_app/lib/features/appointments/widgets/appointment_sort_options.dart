import 'package:flutter/material.dart';
import 'package:dentist_app/theme/app_theme.dart';

/// 预约排序：底部弹层（字段 + 升/降序），主色用蓝色区分患者页。
class AppointmentSortOptions {
  AppointmentSortOptions._();

  static const Map<String, String> sortLabels = {
    'time': '预约时间',
    'status': '状态',
    'patient': '患者姓名',
  };

  static String labelFor(String sort) => sortLabels[sort] ?? '预约时间';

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
                                    ? AppTheme.primaryColor
                                    : AppTheme.primaryText,
                          ),
                        ),
                        trailing:
                            draftSort == entry.key
                                ? const Icon(
                                  Icons.check,
                                  size: 20,
                                  color: AppTheme.primaryColor,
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
                              return AppTheme.primaryColor;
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
