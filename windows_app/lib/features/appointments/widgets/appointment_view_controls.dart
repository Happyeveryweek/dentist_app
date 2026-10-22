import 'package:flutter/material.dart';
import '../../../models/appointment_status.dart';
import '../../../theme/theme_context_extensions.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../services/appointment_state_service.dart';

class AppointmentViewControls extends StatelessWidget {
  const AppointmentViewControls({super.key, required this.state});
  final AppointmentStateService state;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: SizedBox(
          width: double.infinity,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final entry in const {
                AppointmentView.pending: '待就诊',
                AppointmentView.history: '历史记录',
                AppointmentView.all: '全部记录',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entry.value),
                    selected: state.view == entry.key && !state.overdueOnly,
                    showCheckmark: false,
                    selectedColor: context.tokens.selectedBackground,
                    backgroundColor: context.tokens.cardBackground,
                    side: BorderSide(color: context.tokens.border),
                    labelStyle: TextStyle(
                        color: state.view == entry.key && !state.overdueOnly
                            ? context.tokens.primaryAccent
                            : context.colors.onSurface),
                    onSelected: (_) => state.selectView(entry.key),
                  ),
                ),
              const SizedBox(width: 8),
              SizedBox(
                width: 145,
                child: CompactPopupMenuButton<String>(
                  value: state.view == AppointmentView.pending
                      ? AppointmentStatus.scheduled.storageValue
                      : state.statusFilter?.storageValue ?? 'all',
                  enabled: state.view != AppointmentView.pending,
                  childBuilder: (context, isOpen) => _buildDropdownChip(
                    context,
                    tooltip: '预约状态',
                    label: state.view == AppointmentView.pending
                        ? AppointmentStatus.scheduled.displayName
                        : state.statusFilter?.displayName ?? '全部状态',
                    enabled: state.view != AppointmentView.pending,
                    isOpen: isOpen,
                  ),
                  items: [
                    const CompactDropdownItem(
                        value: 'all', child: Text('全部状态')),
                    for (final status in AppointmentStatus.values)
                      CompactDropdownItem(
                          value: status.storageValue,
                          child: Text(status.displayName)),
                  ],
                  onSelected: (value) =>
                      state.selectStatus(AppointmentStatus.tryParse(value)),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 145,
                child: CompactPopupMenuButton<bool>(
                  key: const ValueKey('appointment-time-sort'),
                  value: state.sortAscending,
                  childBuilder: (context, isOpen) => _buildDropdownChip(
                    context,
                    tooltip: '预约排序',
                    label: state.sortAscending ? '时间升序' : '时间降序',
                    isOpen: isOpen,
                  ),
                  menuWidth: 230,
                  items: const [
                    CompactDropdownItem(
                        value: true, child: Text('时间升序 · 较早在前')),
                    CompactDropdownItem(
                        value: false, child: Text('时间降序 · 较晚在前')),
                  ],
                  onSelected: (ascending) {
                    if (ascending != null && ascending != state.sortAscending) {
                      state.toggleSort();
                    }
                  },
                ),
              ),
              if (state.overdueCount > 0) ...[
                const SizedBox(width: 8),
                ActionChip(
                  label: Text('逾期未处理（${state.overdueCount}）'),
                  avatar: const Icon(Icons.pending_actions, size: 18),
                  side: BorderSide(color: context.tokens.border),
                  backgroundColor: context.tokens.cardBackground,
                  onPressed: state.showOverdue,
                ),
              ],
            ]),
          ),
        ),
      );

  Widget _buildDropdownChip(
    BuildContext context, {
    required String tooltip,
    required String label,
    required bool isOpen,
    bool enabled = true,
  }) =>
      Tooltip(
        message: tooltip,
        child: Chip(
          backgroundColor: context.tokens.cardBackground,
          side: BorderSide(color: context.tokens.border),
          labelStyle: TextStyle(
            color: enabled
                ? context.colors.onSurface
                : context.tokens.disabledText,
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              Icon(
                isOpen ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                size: 18,
                color: enabled
                    ? context.tokens.iconMuted
                    : context.tokens.disabledText,
              ),
            ],
          ),
        ),
      );
}
