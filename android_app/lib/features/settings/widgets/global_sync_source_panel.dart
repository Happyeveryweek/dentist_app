import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import '../../../models/database_config.dart';
import '../../../providers/user_provider.dart';
import '../../../providers/database_provider.dart';
import '../../../utils/app_paths.dart';
import '../../../services/data_sync/sync_configuration.dart';
import '../../../services/data_sync/sync_configuration_page.dart';
import '../../../services/data_sync/sync_session_factory.dart';
import '../../../services/data_sync/sync_runtime.dart';
import '../../../services/data_sync/sync_credentials.dart';

class GlobalSyncSourcePanel extends StatefulWidget {
  const GlobalSyncSourcePanel({super.key});
  @override
  State<GlobalSyncSourcePanel> createState() => _GlobalSyncSourcePanelState();
}

class _GlobalSyncSourcePanelState extends State<GlobalSyncSourcePanel> {
  late final Future<Widget> _page = _create();
  Future<Widget> _create() async {
    final username = context.read<UserProvider>().currentUser?.username ?? '';
    final database = context.read<DatabaseProvider>();
    final wasV2 = SyncRuntime.instance.session != null;
    final old = await DatabaseConfig.loadConfig();
    const storage = FlutterSecureStorage();
    return SyncConfigurationPage(
      service: SyncConfigurationService(
        store: SyncConfigurationStore(await AppPaths.configDirectory),
        readCredential: readMysqlSyncCredential,
        writeCredential:
            (reference, password) =>
                storage.write(key: reference, value: password),
      ),
      dataDirectory: await AppPaths.appDataPath,
      standalonePath: old.sqlite.path,
      loginUsername: username,
      initialMysql: SyncMysqlTarget(
        host: old.mysql.host,
        port: int.tryParse(old.mysql.port) ?? 3306,
        database: old.mysql.database,
        user: old.mysql.username,
        password: old.mysql.password,
      ),
      onSaved: () async {
        if (!wasV2) await database.closeDatabase();
      },
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
    future: _page,
    builder:
        (context, snapshot) =>
            snapshot.data ??
            Center(
              child:
                  snapshot.hasError
                      ? const Text('配置加载失败，原配置保留')
                      : const CircularProgressIndicator(),
            ),
  );
}
