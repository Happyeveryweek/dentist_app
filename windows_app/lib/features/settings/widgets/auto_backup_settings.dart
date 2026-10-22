import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../theme/theme_context_extensions.dart';
import '../../../providers/settings_provider.dart';
import '../../../widgets/compact_dropdown_form_field.dart';
import '../../../widgets/success_toast.dart';
import 'data_settings_widgets.dart';

class AutoBackupSettings extends StatelessWidget {
  const AutoBackupSettings({super.key, this.enabled = true});
  final bool enabled;
  static const _intervals = [1, 3, 5, 7, 14, 30];

  Future<void> _update(
      BuildContext context, Future<void> Function() save) async {
    try {
      await save();
    } catch (_) {
      if (context.mounted) {
        AppToastManager.showError(context, message: '自动备份设置未保存，请重试。');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final confirmed = settings.backupTargetV2 != null;
    return DataSettingsCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DataSettingsHeading(
          title: '自动备份',
          subtitle: '按设定周期，自动备份当前对象。',
          icon: Icons.schedule,
          trailing: Switch(
            mouseCursor: SystemMouseCursors.click,
            value: settings.autoBackup,
            onChanged: enabled && (confirmed || settings.autoBackup)
                ? (value) =>
                    _update(context, () => settings.setAutoBackup(value))
                : null,
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
            spacing: 14,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('备份频率',
                  style:
                      TextStyle(fontSize: 13, color: context.tokens.textMuted)),
              SizedBox(
                  width: 140,
                  child: CompactDropdownFormField<int>(
                    value: settings.backupInterval,
                    enabled: enabled && confirmed && settings.autoBackup,
                    decoration: const InputDecoration(
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                    items: [
                      for (final days in _intervals)
                        CompactDropdownItem(
                            value: days,
                            child: Text(days == 1 ? '每天' : '每 $days 天'))
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        _update(
                            context, () => settings.setBackupInterval(value));
                      }
                    },
                  )),
              DataSettingsBadge(settings.autoBackup ? '已开启' : '已关闭'),
            ]),
        const SizedBox(height: 18),
        const DataSettingsNote('仅在应用运行且已登录时执行，错过的任务下次运行补做。'),
      ]),
    );
  }
}
