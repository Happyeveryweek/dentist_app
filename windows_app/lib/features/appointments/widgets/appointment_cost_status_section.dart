import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'package:dentist_app_windows/widgets/compact_dropdown_form_field.dart';
import '../../../models/appointment_status.dart';
import '../../../widgets/themed_dialog_shell.dart';

class AppointmentCostStatusSection extends StatelessWidget {
  final TextEditingController costController;
  final String status;
  final ValueChanged<String?> onStatusChanged;

  const AppointmentCostStatusSection({
    Key? key,
    required this.costController,
    required this.status,
    required this.onStatusChanged,
  }) : super(key: key);

  InputDecoration _dec(BuildContext context, String label, {String? hint}) {
    final tokens = context.tokens;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: tokens.border),
      ),
      filled: true,
      fillColor: tokens.inputBackground,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      labelStyle: TextStyle(fontSize: 12, color: tokens.textMuted),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final parsedStatus = AppointmentStatus.tryParse(status);
    final statusItems = [
      if (parsedStatus == null)
        CompactDropdownItem<String>(
          value: status,
          enabled: false,
          child: Text(status),
        ),
      ...AppointmentStatus.values.map(
        (s) => CompactDropdownItem<String>(
          value: s.storageValue,
          child: Text(s.displayName),
        ),
      ),
    ];

    return ThemedDialogSection(
      icon: Icons.payments_rounded,
      iconColor: tokens.success,
      title: '费用与状态',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextFormField(
              controller: costController,
              decoration: _dec(context, '费用估计', hint: '0.00'),
              keyboardType: TextInputType.number,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: CompactDropdownFormField<String>(
              value: status,
              menuMaxHeight: 160,
              decoration: _dec(context, '预约状态'),
              items: statusItems,
              onChanged: onStatusChanged,
            ),
          ),
        ],
      ),
    );
  }
}
