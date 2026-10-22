import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import '../../../providers/settings_provider.dart';
import '../../../widgets/dental_icons.dart';
import '../widgets/settings_section_header.dart';
import '../widgets/setting_item.dart';
import '../../../screens/app_info_screen.dart';
import 'data_settings_widgets.dart';

class AboutSection extends StatelessWidget {
  final VoidCallback onEditAppName;
  final VoidCallback onOpenDataStorageLocation;
  final VoidCallback onResetAppData;
  final String Function(SettingsProvider) getDataStorageLocation;

  const AboutSection({
    Key? key,
    required this.onEditAppName,
    required this.onOpenDataStorageLocation,
    required this.onResetAppData,
    required this.getDataStorageLocation,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final settingsProvider = Provider.of<SettingsProvider>(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(
          title: '关于',
          icon: Icons.info_outline,
          color: context.tokens.secondaryAccent,
        ),
        DataSettingsCard(
          key: const ValueKey('settings-about-card'),
          child: LayoutBuilder(builder: (context, constraints) {
            final items = <Widget>[
              // 应用名称配置
              SettingItem(
                icon: Icons.edit,
                title: '应用名称',
                subtitle: settingsProvider.appName,
                trailing: DentalGradientButton(
                  text: '修改',
                  icon: Icons.edit,
                  onPressed: onEditAppName,
                  isOutlined: true,
                ),
              ),
              SettingItem(
                icon: Icons.info_outline,
                title: '应用版本',
                subtitle: 'v1.0.0',
                trailing: DentalGradientButton(
                  text: '详细信息',
                  icon: Icons.info,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const AppInfoScreen(),
                      ),
                    );
                  },
                  isOutlined: true,
                ),
              ),
              const SettingItem(
                icon: Icons.code,
                title: '开发者',
                subtitle: 'Dr. Dentist Software 牙医软件团队',
              ),
              SettingItem(
                icon: Icons.copyright,
                title: '版权信息',
                subtitle:
                    '© ${DateTime.now().year} ${settingsProvider.appName} 版权所有',
              ),
              SettingItem(
                icon: Icons.folder_open,
                title: '数据存储位置',
                subtitle: getDataStorageLocation(settingsProvider),
                trailing: DentalGradientButton(
                  text: '打开',
                  icon: Icons.folder_open,
                  onPressed: onOpenDataStorageLocation,
                  isOutlined: true,
                ),
              ),
              SettingItem(
                icon: Icons.refresh,
                title: '重置应用配置',
                subtitle: '将所有配置恢复到初始状态（不删除数据）',
                trailing: DentalGradientButton(
                  text: '重置',
                  icon: Icons.refresh,
                  onPressed: onResetAppData,
                  isOutlined: true,
                ),
              ),
            ];
            final columns = constraints.maxWidth >= 760 ? 2 : 1;
            return Column(
              children: [
                for (var index = 0; index < items.length; index += columns) ...[
                  if (index != 0) const Divider(height: 20),
                  if (columns == 1)
                    items[index]
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: items[index]),
                        const SizedBox(width: 24),
                        Expanded(child: items[index + 1]),
                      ],
                    ),
                ],
              ],
            );
          }),
        ),
      ],
    );
  }
}
