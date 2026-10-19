import 'package:dentist_app/models/database_config.dart';
import 'global_sync_source_panel.dart';
import 'package:flutter/material.dart';

/// 移动端数据源配置页。
class DatabaseSourceSection extends StatelessWidget {
  final String selectedDbType;
  final bool showMysqlConfig;
  final bool isEditingMysql;
  final bool isTestingMysql;
  final DatabaseConfig dbConfig;
  final TextEditingController hostController;
  final TextEditingController portController;
  final TextEditingController databaseController;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final VoidCallback onSwitchToSqlite;
  final VoidCallback onSwitchToMysql;
  final VoidCallback onToggleMysqlEdit;
  final VoidCallback onTestConnection;
  final VoidCallback? onSaveMysql;
  final VoidCallback onSelectCustomDbPath;

  const DatabaseSourceSection({
    super.key,
    required this.selectedDbType,
    required this.showMysqlConfig,
    required this.isEditingMysql,
    required this.isTestingMysql,
    required this.dbConfig,
    required this.hostController,
    required this.portController,
    required this.databaseController,
    required this.usernameController,
    required this.passwordController,
    required this.onSwitchToSqlite,
    required this.onSwitchToMysql,
    required this.onToggleMysqlEdit,
    required this.onTestConnection,
    required this.onSaveMysql,
    required this.onSelectCustomDbPath,
  });

  @override
  Widget build(BuildContext context) => const GlobalSyncSourcePanel();
}
