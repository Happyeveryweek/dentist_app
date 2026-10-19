import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'sync_maintenance_page.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';

class SyncConfigurationPage extends StatefulWidget {
  const SyncConfigurationPage({
    super.key,
    required this.service,
    required this.dataDirectory,
    required this.standalonePath,
    this.initialMysql,
    this.loginUsername = '',
    this.onSaved,
  });
  final SyncConfigurationService service;
  final String dataDirectory;
  final String standalonePath;
  final SyncMysqlTarget? initialMysql;
  final String loginUsername;
  final Future<void> Function()? onSaved;
  @override
  State<SyncConfigurationPage> createState() => _SyncConfigurationPageState();
}

class _SyncConfigurationPageState extends State<SyncConfigurationPage> {
  final _controllers = List.generate(7, (_) => TextEditingController());
  String _source = 'mysql_primary';
  int _seconds = defaultReconnectIntervalSeconds;
  bool _busy = false;
  bool _restart = false;
  String? _message;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final target = widget.initialMysql;
    final values = [
      target?.host ?? '',
      '${target?.port ?? 3306}',
      target?.database ?? '',
      target?.user ?? '',
      target?.password ?? '',
      widget.loginUsername,
      widget.standalonePath,
    ];
    for (var i = 0; i < values.length; i++) {
      _controllers[i].text = values[i];
    }
    try {
      final raw = await widget.service.store.read();
      if (raw != null) {
        _source = raw['selected_source'] as String;
        final period = raw['mysql_reconnect_interval_seconds'];
        if (period is int && reconnectIntervalSeconds.contains(period)) {
          _seconds = period;
        }
        final mysql = raw['mysql'];
        if (mysql is Map) {
          for (final entry
              in <int, String>{
                0: 'host',
                1: 'port',
                2: 'database',
                3: 'user',
              }.entries) {
            final value = mysql[entry.value];
            if (value != null) _controllers[entry.key].text = value.toString();
          }
          final ref = mysql['password_ref'];
          if (ref is String) {
            _controllers[4].text = await widget.service.readCredential(ref);
          }
        }
        final standalone = raw['standalone_sqlite_path'];
        if (standalone is String) _controllers[6].text = standalone;
      }
      _message = SyncSessionFactory.configurationWarning;
    } catch (error) {
      _message = '配置读取失败：$error';
    }
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (error) {
      _message =
          error is SyncProtocolException
              ? error.message
              : '操作失败，原配置及缓存保留，请检查目标连接和结构';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _inspectTarget() => _run(() async {
    final List<String> issues;
    if (_source == 'mysql_primary') {
      final port = int.tryParse(_controllers[1].text);
      if (port == null || port < 1 || port > 65535) {
        throw SyncProtocolException('validation', '端口无效');
      }
      issues = await widget.service.inspectMysqlTarget(
        SyncMysqlTarget(
          host: _controllers[0].text.trim(),
          port: port,
          database: _controllers[2].text.trim(),
          user: _controllers[3].text.trim(),
          password: _controllers[4].text,
        ),
      );
      _message = '只读检查目标 MySQL：${_controllers[2].text.trim()}\n';
    } else {
      issues = await widget.service.inspectStandaloneTarget(
        _controllers[6].text,
      );
      _message = '只读检查所选独立 SQLite\n';
    }
    _message =
        '${_message ?? ""}${issues.isEmpty ? "结构匹配，未修改表或业务记录" : issues.join("\n")}';
  });

  Future<void> _save() => _run(() async {
    if (_source == 'mysql_primary') {
      final port = int.tryParse(_controllers[1].text);
      if (port == null || port < 1 || port > 65535) {
        throw SyncProtocolException('validation', '端口无效');
      }
      await widget.service.selectMysql(
        target: SyncMysqlTarget(
          host: _controllers[0].text.trim(),
          port: port,
          database: _controllers[2].text.trim(),
          user: _controllers[3].text.trim(),
          password: _controllers[4].text,
        ),
        loginUsername: _controllers[5].text.trim(),
        dataDirectory: widget.dataDirectory,
        standalonePath: _controllers[6].text,
      );
      await widget.service.setReconnectInterval(_seconds);
    } else {
      await widget.service.selectStandalone(_controllers[6].text);
    }
    await widget.onSaved?.call();
    _restart = true;
    _message = '全局配置已保存。请关闭并重新启动应用后登录；原数据库、JSON 和离线任务均保留。';
  });
  Future<void> _downloadReplica() => _run(() async {
        final session = SyncRuntime.instance.session;
        if (session is! PatientSyncSession) {
          throw SyncProtocolException('not_ready', '请先保存 MySQL 配置，重新启动并登录');
        }
        await session.downloadPrimarySnapshot();
        _message = '已从当前启用的 MySQL 完整下载本地副本，数据和 ID 与主库一致。';
      });

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_restart,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('全局数据源'),
        automaticallyImplyLeading: !_restart,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SelectableText(_message as String),
            ),
          if (!_restart) ...[
            const Text('所有模块统一使用所选数据源。MySQL 不可用时仅回退到该主库的完整本地副本。'),
            DropdownButtonFormField<String>(
              key: ValueKey(_source),
              initialValue: _source,
              items: const [
                DropdownMenuItem(
                  value: 'mysql_primary',
                  child: Text('MySQL 主库（推荐）'),
                ),
                DropdownMenuItem(
                  value: 'sqlite_standalone',
                  child: Text('独立 SQLite（不参与回传）'),
                ),
              ],
              onChanged:
                  _busy
                      ? null
                      : (v) {
                        if (v != null) setState(() => _source = v);
                      },
            ),
            if (_source == 'mysql_primary') ...[
              for (final entry
                  in <int, String>{
                    0: '主机',
                    1: '端口',
                    2: '数据库',
                    3: 'MySQL 用户',
                    4: 'MySQL 密码',
                    5: '应用登录用户名',
                  }.entries)
                TextField(
                  controller: _controllers[entry.key],
                  obscureText: entry.key == 4,
                  enabled: !_busy,
                  decoration: InputDecoration(labelText: entry.value),
                ),
              DropdownButtonFormField<int>(
                key: ValueKey(_seconds),
                initialValue: _seconds,
                decoration: const InputDecoration(labelText: '离线重连周期'),
                items: const [
                  DropdownMenuItem(value: 300, child: Text('5 分钟')),
                  DropdownMenuItem(value: 600, child: Text('10 分钟')),
                  DropdownMenuItem(value: 1800, child: Text('30 分钟')),
                  DropdownMenuItem(value: 3600, child: Text('1 小时')),
                  DropdownMenuItem(value: 21600, child: Text('6 小时')),
                ],
                onChanged:
                    _busy
                        ? null
                        : (v) {
                          if (v != null) setState(() => _seconds = v);
                        },
              ),
              TextButton(
                onPressed:
                    _busy
                        ? null
                        : () => _run(() async {
                          await widget.service.setReconnectInterval(_seconds);
                          _message = '重连周期已保存并立即生效';
                        }),
                child: const Text('仅保存重连周期（离线也可用）'),
              ),
            ],
            TextButton(
              onPressed:
                  _busy
                      ? null
                      : () async {
                        final result = await FilePicker.pickFiles(
                          type: FileType.custom,
                          allowedExtensions: ['db', 'sqlite', 'sqlite3'],
                        );
                        if (result != null && mounted) {
                          final path = result.files.single.path;
                          if (path != null) _controllers[6].text = path;
                        }
                      },
              child: const Text('选择已有独立 SQLite 文件'),
            ),
            if (_source == 'mysql_primary') ...[
              const Text('首次没有本地副本时会自动下载。手动下载使用当前已启用的主库配置；有待回传任务时不会覆盖本地数据。'),
              TextButton(
                onPressed: _busy ? null : _downloadReplica,
                child: const Text('从 MySQL 下载完整本地副本'),
              ),
            ],
            if (SyncRuntime.instance.session is PatientSyncSession)
              TextButton(
                onPressed:
                    _busy
                        ? null
                        : () {
                          final session = SyncRuntime.instance.session;
                          if (session is PatientSyncSession) {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder:
                                    (_) =>
                                        SyncMaintenancePage(session: session),
                              ),
                            );
                          }
                        },
                child: const Text('冲突处理与同步维护'),
              ),
            TextField(
              controller: _controllers[6],
              enabled: !_busy,
              decoration: const InputDecoration(labelText: '独立 SQLite 文件路径'),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _busy ? null : _inspectTarget,
              child: const Text('只读检测所选目标结构'),
            ),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('验证并保存，重启生效'),
            ),
            const Text('目标 MySQL 必须已完成经确认的协议迁移。本页不迁移表或导入原数据。存在待处理任务时禁止换库。'),
          ],
        ],
      ),
    ),
  );
}
