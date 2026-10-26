import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';

import '../providers/settings_provider.dart';
import '../providers/database_provider.dart';
import '../screens/data_source_screen.dart'; // 数据源配置页面
import '../config/app_defaults.dart';
import '../services/data_sync/database_targets.dart';
import '../services/data_sync/structure_result_page.dart';
import '../services/data_sync/sync_maintenance_page.dart';
import '../services/data_sync/sync_runtime.dart';
import '../services/data_sync/patient_sync_session.dart';

import '../features/settings/widgets/backup_settings_panel.dart';
import '../features/settings/widgets/backup_summary_card.dart';
import '../features/settings/widgets/about_summary_card.dart';
import '../features/settings/widgets/settings_status_chips.dart';
import '../features/settings/widgets/data_settings_widgets.dart';
import '../features/settings/widgets/data_source_selection_dialog.dart';
import '../features/settings/widgets/edit_app_name_dialog.dart';
import '../features/settings/widgets/theme_section.dart';
import '../features/settings/widgets/reset_app_data_dialog.dart';
import '../features/settings/helpers/data_storage_location_helper.dart';
import '../features/settings/services/backup_restore_service.dart';
import '../features/settings/services/database_structure_check_service.dart';
import '../features/settings/services/app_reset_service.dart';
import '../features/settings/widgets/backup_log_dialog.dart';
import '../features/settings/widgets/structure_log_dialog.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isBackingUp = false;
  bool _isCheckingStructure = false;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _backupPathController = TextEditingController();
  final TextEditingController _backupPath2Controller = TextEditingController();

  late BackupRestoreService _backupRestoreService;
  late DatabaseStructureCheckService _databaseStructureCheckService;
  late AppResetService _appResetService;

  @override
  void initState() {
    super.initState();
    // 初始化备份路径显示
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final settingsProvider = Provider.of<SettingsProvider>(
        context,
        listen: false,
      );
      _backupPathController.text = settingsProvider.backupPath;
      _backupPath2Controller.text = settingsProvider.backupPath2;
    });

    // 初始化服务
    final dbProvider = Provider.of<DatabaseProvider>(context, listen: false);
    final settingsProvider =
        Provider.of<SettingsProvider>(context, listen: false);
    _backupRestoreService = BackupRestoreService(
        dbProvider: dbProvider, settingsProvider: settingsProvider);
    _databaseStructureCheckService = DatabaseStructureCheckService();
    _appResetService = AppResetService(
      dbProvider: dbProvider,
      settingsProvider: settingsProvider,
    );
  }

  @override
  void dispose() {
    _backupPathController.dispose();
    _backupPath2Controller.dispose();
    super.dispose();
  }

  // 选择备份目录
  Future<void> _selectBackupDirectory(bool isSecondPath) async {
    try {
      String? selectedDirectory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: '选择备份目录${isSecondPath ? '2' : '1'}',
      );

      if (selectedDirectory == null) {
        return;
      }

      // 验证目录是否存在
      final directory = Directory(selectedDirectory);
      if (!await directory.exists()) {
        try {
          await directory.create(recursive: true);
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法创建目录: $e')),
          );
          return;
        }
      }

      // 更新文本框和设置
      setState(() {
        if (isSecondPath) {
          _backupPath2Controller.text = selectedDirectory;
        } else {
          _backupPathController.text = selectedDirectory;
        }
      });

      // 更新设置
      if (!mounted) return;
      final settingsProvider = Provider.of<SettingsProvider>(
        context,
        listen: false,
      );
      if (isSecondPath) {
        settingsProvider.setBackupPath2(selectedDirectory);
      } else {
        settingsProvider.setBackupPath(selectedDirectory);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('选择目录时出错: $e')),
      );
    }
  }

  // 执行备份操作
  Future<void> _performBackup() async {
    setState(() {
      _isBackingUp = true;
    });

    try {
      final settings = context.read<SettingsProvider>();
      final path1 = settings.backupPath;
      final path2 = settings.backupPath2;

      // 如果两个路径都为空，提示用户至少设置一个
      if (path1.isEmpty && path2.isEmpty) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('未设置备份路径'),
            content: const Text('请至少设置一个备份目录后再执行备份，或在下方输入框手动输入备份路径。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('确定'),
              ),
            ],
          ),
        );
        return;
      }

      final result = await _backupRestoreService.performBackup(
        path1: path1,
        path2: path2,
      );

      if (!mounted) return;

      if (result.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '${result.errorMessage == null ? '备份成功' : '部分成功'}：${result.successPaths.join(", ")}\n${result.errorMessage ?? ''}'),
            backgroundColor: result.errorMessage == null
                ? context.tokens.success
                : context.tokens.warning,
            duration: const Duration(seconds: 4),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('备份失败: ${result.errorMessage}'),
            backgroundColor: context.tokens.error,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('备份失败: $e'),
          backgroundColor: context.tokens.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isBackingUp = false;
        });
      }
    }
  }

  // 打开数据源设置页面
  void _openDataSourceSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DataSourceScreen(onOpenBackup: () {
          Navigator.of(context).pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openBackupDetails();
          });
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: tokens.pageBackground,
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: tokens.primaryHeaderGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.settings_rounded,
                color: tokens.cardBackground,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              '系统设置',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: SettingsStatusChips(),
              ),
            ),
          ],
        ),
        backgroundColor: tokens.cardBackground,
        foregroundColor: context.colors.onSurface,
        elevation: 0,
      ),
      endDrawer: _buildBackupDrawer(),
      body: LayoutBuilder(builder: (context, viewport) {
        final desktop =
            viewport.maxWidth >= DataSettingsMetrics.wideWidth + 2 * _gridGap;
        final fill = desktop && viewport.maxHeight >= _fillMinHeight;
        Widget columns({required bool stretch}) => Row(
              key: const ValueKey('settings-top-panels'),
              crossAxisAlignment: stretch
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildDataManagementSection(stretch: stretch)),
                const SizedBox(width: _gridGap),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildBackupSummary(),
                        const SizedBox(height: _gridGap),
                        if (stretch)
                          Expanded(child: _buildAboutSection())
                        else
                          _buildAboutSection(),
                      ]),
                ),
              ],
            );
        // 与其他页面一致：内容铺满宽度，左侧从标准页边距开始。
        Widget frame(Widget child) => child;

        if (fill) {
          // 桌面窗口足够高时填满内容区，左右两列顶部与底部对齐。
          return Padding(
            padding: _pagePadding,
            child: frame(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ThemeSection(compact: true),
                const SizedBox(height: _gridGap),
                Expanded(child: columns(stretch: true)),
              ],
            )),
          );
        }
        // 小窗口回退为可滚动布局。
        return SingleChildScrollView(
          padding: _pagePadding,
          child: frame(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const ThemeSection(compact: true),
              const SizedBox(height: _gridGap),
              if (desktop)
                columns(stretch: false)
              else ...[
                _buildDataManagementSection(),
                const SizedBox(height: _gridGap),
                _buildBackupSummary(),
                const SizedBox(height: _gridGap),
                _buildAboutSection(),
              ],
            ],
          )),
        );
      }),
    );
  }

  /// 与用户管理等页面相同的水平页边距。
  static const _pagePadding =
      EdgeInsets.symmetric(horizontal: 24, vertical: 12);

  /// 含「首页风格」后，短窗口改滚动；约 body≥780（窗口约≥860）才填满对齐。
  static const _fillMinHeight = 780.0;
  static const _gridGap = 16.0;

  void _openBackupDetails() => _scaffoldKey.currentState?.openEndDrawer();

  Widget _buildBackupSummary() => BackupSummaryCard(
        onBackup: _performBackup,
        onRestore: _openBackupDetails,
        onOpenLogs: _showBackupLogs,
        onOpenDetails: _openBackupDetails,
        isBackingUp: _isBackingUp,
      );

  Widget _buildBackupDrawer() => LayoutBuilder(
        builder: (context, constraints) => Drawer(
          key: const ValueKey('settings-backup-drawer'),
          width: constraints.maxWidth * 0.92 < 820
              ? constraints.maxWidth * 0.92
              : 820,
          backgroundColor: context.tokens.pageBackground,
          child: SafeArea(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 12, 0),
                    child: Row(children: [
                      const Expanded(
                          child: Text('备份与恢复设置',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w600))),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ]),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding:
                          const EdgeInsets.all(DataSettingsMetrics.padding),
                      child: _buildBackupSettings(),
                    ),
                  ),
                ]),
          ),
        ),
      );

  Widget _buildAboutSection() => AboutSummaryCard(
        onEditAppName: () async {
          final result = await EditAppNameDialog.show(context);
          if (result != null && result.isNotEmpty) {
            if (!mounted) return;
            final settingsProvider =
                Provider.of<SettingsProvider>(context, listen: false);
            await settingsProvider.setAppName(result);
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('应用名称已更新为：$result'),
                backgroundColor: context.tokens.success,
              ),
            );
          }
        },
        onOpenDataStorageLocation: () {
          final settingsProvider =
              Provider.of<SettingsProvider>(context, listen: false);
          DataStorageLocationHelper.openDataStorageLocation(
              context, settingsProvider);
        },
        onResetAppData: _resetAppData,
        getDataStorageLocation: (settingsProvider) =>
            DataStorageLocationHelper.getDataStorageLocation(settingsProvider),
      );

  Widget _managementItem({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget trailing,
    bool stretch = false,
  }) {
    final item = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(children: [
        Container(
          padding: EdgeInsets.all(stretch ? 6 : 8),
          decoration: BoxDecoration(
            color: context.tokens.mutedBackground,
            borderRadius:
                BorderRadius.circular(context.tokens.smallBorderRadius),
          ),
          child: Icon(icon,
              size: stretch ? 18 : 20, color: context.tokens.primaryAccent),
        ),
        const SizedBox(width: 12),
        Expanded(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: stretch ? 13 : 14,
                      height: 1.15,
                      fontWeight: FontWeight.w600)),
              SizedBox(height: stretch ? 2 : 4),
              Text(subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: stretch ? 11 : 12,
                      height: 1.15,
                      color: context.tokens.textMuted)),
            ])),
        const SizedBox(width: 12),
        trailing,
      ]),
    );
    // 行距取中：不拉满 Expanded，也不用过大 vertical padding
    return Padding(
      padding: EdgeInsets.symmetric(vertical: stretch ? 5 : 6),
      child: item,
    );
  }

  Widget _buildDataManagementSection({bool stretch = false}) =>
      DataSettingsCard(
        key: const ValueKey('settings-data-card'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DataSettingsHeading(
              title: '数据管理',
              icon: Icons.storage_outlined,
              trailing: SettingsStatusChip(
                  key: const ValueKey('settings-data-source-chip'),
                  context.watch<SettingsProvider>().dataSourceType == 'mysql'
                      ? 'MySQL 主库'
                      : '独立 SQLite',
                  color: context.watch<SettingsProvider>().dataSourceType ==
                          'mysql'
                      ? context.tokens.success
                      : context.tokens.primaryAccent)),
          SizedBox(height: stretch ? 6 : 8),
          _managementItem(
            stretch: stretch,
            icon: Icons.storage,
            title: '数据源配置',
            subtitle: '统一配置业务数据源',
            trailing: OutlinedButton.icon(
              onPressed: _openDataSourceSettings,
              icon: const Icon(Icons.settings_outlined, size: 16),
              label: const Text('配置'),
            ),
          ),
          const Divider(height: 8),
          _managementItem(
            stretch: stretch,
            icon: Icons.sync,
            title: '同步与本地副本',
            subtitle: '查看同步状态与本机离线副本',
            trailing: OutlinedButton.icon(
              icon: const Icon(Icons.sync, size: 16),
              label: const Text('打开'),
              onPressed: () {
                final session = SyncRuntime.instance.session;
                if (session is PatientSyncSession) {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => SyncMaintenancePage(session: session)));
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('请先启用 MySQL 并登录；独立 SQLite 不参与同步。')));
                }
              },
            ),
          ),
          const Divider(height: 8),
          _managementItem(
            stretch: stretch,
            icon: Icons.architecture,
            title: '数据库结构检测',
            subtitle: '只读检测，修复前单独确认',
            trailing: _isCheckingStructure
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : OutlinedButton.icon(
                    onPressed: _checkDatabaseStructure,
                    icon: const Icon(Icons.search, size: 16),
                    label: const Text('检测')),
          ),
          const Divider(height: 8),
          _managementItem(
            stretch: stretch,
            icon: Icons.architecture,
            title: '结构检测日志',
            subtitle: '查看数据库结构检测记录',
            trailing: OutlinedButton.icon(
                onPressed: _showStructureCheckLogs,
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('查看')),
          ),
          if (stretch) const Spacer(),
        ]),
      );

  Widget _buildBackupSettings() => BackupSettingsPanel(
        backupPathController: _backupPathController,
        backupPath2Controller: _backupPath2Controller,
        onSelectDirectory: _selectBackupDirectory,
        onBackup: _performBackup,
        onOpenLogs: _showBackupLogs,
        isBackingUp: _isBackingUp,
      );

  // 显示备份日志对话框
  void _showBackupLogs() async {
    await BackupLogDialog.show(context);
  }

  // 检测数据库结构
  Future<void> _checkDatabaseStructure() async {
    // 显示数据源选择弹窗
    final selectedDataSource = await _showDataSourceSelectionDialog();
    if (selectedDataSource == null) return;

    setState(() {
      _isCheckingStructure = true;
    });

    try {
      final result =
          await _databaseStructureCheckService.checkDatabaseStructure(
        selectedDataSource,
      );

      if (!mounted) return;

      if (result.success) {
        // 显示检测结果
        final report = result.checkResult;
        if (report != null) {
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => StructureResultPage(
                  info: selectedDataSource, result: report)));
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('数据库结构检测失败: ${result.errorMessage}'),
            backgroundColor: context.tokens.error,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('数据库结构检测失败: $e'),
          backgroundColor: context.tokens.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingStructure = false;
        });
      }
    }
  }

  // 显示数据源选择对话框
  Future<DatabaseTargetInfo?> _showDataSourceSelectionDialog() async {
    return showDialog<DatabaseTargetInfo>(
      context: context,
      builder: (_) => DataSourceSelectionDialog(
          standalonePath: context.read<SettingsProvider>().sqliteDbPath),
    );
  }

  // 重置应用数据
  Future<void> _resetAppData() async {
    try {
      final confirmed = await ResetAppDataDialog.show(context);

      if (confirmed == true) {
        if (!mounted) return;
        // 显示进度对话框
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => const AlertDialog(
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 16),
                Text('正在重置应用配置...'),
              ],
            ),
          ),
        );

        try {
          final result = await _appResetService.resetAppData();

          if (!mounted) return;

          // 关闭进度对话框
          Navigator.of(context).pop();

          if (result.success) {
            // 显示成功对话框
            await _showResetSuccessDialog();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('重置失败: ${result.errorMessage}'),
                backgroundColor: context.tokens.error,
              ),
            );
          }
        } catch (e) {
          if (!mounted) return;

          // 关闭进度对话框
          Navigator.of(context).pop();

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('重置失败: $e'),
              backgroundColor: context.tokens.error,
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('重置操作出错: $e'),
          backgroundColor: context.tokens.error,
        ),
      );
    }
  }

  // 显示重置成功对话框
  Future<void> _showResetSuccessDialog() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.check_circle, color: context.tokens.success),
            const SizedBox(width: 12),
            const Text('重置完成'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '应用配置已成功重置到初始状态！',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.tokens.infoContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: context.tokens.info.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.info_outline,
                          color: context.tokens.info, size: 20),
                      const SizedBox(width: 8),
                      const Text(
                        '重置内容：',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '✓ 应用名称：$defaultAppName\n'
                    '✓ 数据源：SQLite（默认）\n'
                    '✓ 备份设置：已清空\n'
                    '✓ MySQL连接：已清空\n'
                    '✓ 主题：浅色模式',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.tokens.info,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.tokens.warningContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: context.tokens.warning.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.restart_alt,
                      color: context.tokens.warning, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '请重启应用以使配置生效',
                      style: TextStyle(
                        fontSize: 13,
                        color: context.tokens.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              // 可以在这里添加退出应用的逻辑
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: context.tokens.primaryAccent,
              foregroundColor: context.tokens.cardBackground,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  // 显示结构检测日志
  void _showStructureCheckLogs() async {
    await StructureLogDialog.show(context);
  }
}
