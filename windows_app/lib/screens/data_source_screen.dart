import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/settings_provider.dart';
import '../providers/user_provider.dart';
import '../providers/database_provider.dart';
import '../services/data_sync/sync_configuration.dart';
import '../services/data_sync/sync_configuration_page.dart';
import '../services/data_sync/sync_runtime.dart';
import '../services/data_sync/sync_session_factory.dart';
import '../utils/app_paths.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DataSourceScreen extends StatefulWidget {
  const DataSourceScreen({super.key, this.onOpenBackup});
  final VoidCallback? onOpenBackup;
  @override
  State<DataSourceScreen> createState() => _DataSourceScreenState();
}

class _DataSourceScreenState extends State<DataSourceScreen> {
  late final Future<Widget> _page = _create();
  Future<Widget> _create() async {
    final settings = context.read<SettingsProvider>();
    final users = context.read<UserProvider>();
    final database = context.read<DatabaseProvider>();
    final wasV2 = SyncRuntime.instance.session != null;
    final service = SyncConfigurationService(
        store: SyncConfigurationStore(AppPaths.configDirectory),
        readCredential: (_) async =>
            (await SharedPreferences.getInstance())
                .getString('mysqlPassword') ??
            '',
        writeCredential: (_, password) async {
          if (!await (await SharedPreferences.getInstance())
              .setString('mysqlPassword', password)) {
            throw StateError('密码保存失败');
          }
        });
    return SyncConfigurationPage(
        service: service,
        dataDirectory: AppPaths.dataDirectory,
        standalonePath: settings.sqliteDbPath,
        loginUsername: users.currentUser?.username ?? '',
        initialMysql: SyncMysqlTarget(
            host: settings.mysqlHost,
            port: int.tryParse(settings.mysqlPort) ?? 3306,
            database: settings.mysqlDatabase,
            user: settings.mysqlUsername,
            password: settings.mysqlPassword),
        backupSummary: settings.backupTargetV2?.label ?? '尚未确认备份对象',
        onOpenBackup: widget.onOpenBackup,
        onSaved: () async {
          if (!wasV2) await database.closeDatabase();
        });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
      future: _page,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
              appBar: AppBar(title: const Text('全局数据源')),
              body: const Center(child: Text('配置加载失败，原配置未修改')));
        }
        return snapshot.data ??
            const Scaffold(body: Center(child: CircularProgressIndicator()));
      });
}
