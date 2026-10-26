import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../widgets/themed_dialog_shell.dart';

class AppointmentNotesSection extends StatelessWidget {
  final TextEditingController notesController;

  const AppointmentNotesSection({
    Key? key,
    required this.notesController,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ThemedDialogSection(
      icon: Icons.notes_rounded,
      title: '备注信息',
      child: TextFormField(
        controller: notesController,
        decoration: InputDecoration(
          hintText: '可选备注…',
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: tokens.border),
          ),
          filled: true,
          fillColor: tokens.inputBackground,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          hintStyle: TextStyle(fontSize: 13, color: tokens.textMuted),
        ),
        style: const TextStyle(fontSize: 13),
        maxLines: 3,
      ),
    );
  }
}
