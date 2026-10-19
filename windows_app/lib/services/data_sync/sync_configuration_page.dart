import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'database_targets.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';

class SyncConfigurationPage extends StatefulWidget {
  const SyncConfigurationPage(
      {super.key,
      required this.service,
      required this.dataDirectory,
      required this.standalonePath,
      this.initialMysql,
      this.loginUsername = '',
      this.onSaved, this.onOpenBackup, this.backupSummary = '尚未确认备份对象'});
  final SyncConfigurationService service;
  final String dataDirectory;
  final String standalonePath;
  final SyncMysqlTarget? initialMysql;
  final String loginUsername;
  final Future<void> Function()? onSaved;
  final VoidCallback? onOpenBackup;
  final String backupSummary;
  @override
  State<SyncConfigurationPage> createState() => _SyncConfigurationPageState();
}

class _SyncConfigurationPageState extends State<SyncConfigurationPage> {
  final _controllers = List.generate(7, (_) => TextEditingController());
  String _source = 'mysql_primary';
  int _seconds = defaultReconnectIntervalSeconds;
  bool _showPassword = false;
  String _effective = '正在读取已保存配置';
  String _replicaPath = '尚未创建';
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
      widget.standalonePath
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
          for (final entry in <int, String>{
            0: 'host',
            1: 'port',
            2: 'database',
            3: 'user'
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
      _effective = _source == 'mysql_primary'
          ? 'MySQL 主库：${_controllers[0].text}:${_controllers[1].text}/${_controllers[2].text}'
          : '独立 SQLite：${_controllers[6].text}';
      final replica = await DatabaseTargets.resolve(BackupTarget.mysqlReplica);
      _replicaPath = replica.location.isEmpty ? '尚未创建专属副本' : replica.location;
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
      _message = error is SyncProtocolException
          ? error.message
          : '操作失败，原配置及缓存保留，请检查目标连接和结构';
    }
    if (mounted) setState(() => _busy = false);
  }

  SyncMysqlTarget _target() {
    final port = int.tryParse(_controllers[1].text);
    if (port == null || port < 1 || port > 65535) throw SyncProtocolException('validation', '端口无效');
    return SyncMysqlTarget(host: _controllers[0].text.trim(), port: port,
        database: _controllers[2].text.trim(), user: _controllers[3].text.trim(),
        password: _controllers[4].text);
  }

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
                  password: _controllers[4].text),
              loginUsername: _controllers[5].text.trim(),
              dataDirectory: widget.dataDirectory,
              standalonePath: _controllers[6].text);
          await widget.service.setReconnectInterval(_seconds);
        } else {
          await widget.service.selectStandalone(_controllers[6].text);
        }
        await widget.onSaved?.call();
        _restart = true;
        _message = '全局配置已保存。请关闭并重新启动应用后登录；原数据库、JSON 和离线任务均保留。';
      });
  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _card(String title, List<Widget> children) => Card(
      margin: const EdgeInsets.only(bottom: 20),
      child: Padding(padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16), ...children])));

  @override
  Widget build(BuildContext context) {
    final session = SyncRuntime.instance.session;
    final status = session is PatientSyncSession
        ? session.offline ? '正在使用离线专属副本' : '主库会话已连接'
        : '请以当前启动状态为准';
    return PopScope(canPop: !_restart, child: Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !_restart, title: const Text('数据源配置')),
      body: Align(alignment: Alignment.topCenter, child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          if (_busy) const LinearProgressIndicator(),
          _card('当前已生效', [SelectableText(_effective), Text(status),
            if (_restart) const Text('新配置已保存，完整关闭并重新启动后生效。请勿仅热加载。')]),
          if (_message != null) Padding(padding: const EdgeInsets.only(bottom: 20),
              child: SelectableText(_message ?? '')),
          if (!_restart) _card('编辑配置', [
            const Text('所有模块统一使用同一数据源。以下未保存的输入不会改变当前连接。'),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(key: ValueKey(_source), initialValue: _source,
              decoration: const InputDecoration(labelText: '业务数据源'),
              items: const [
                DropdownMenuItem(value: 'mysql_primary', child: Text('MySQL 主库')),
                DropdownMenuItem(value: 'sqlite_standalone', child: Text('独立 SQLite'))],
              onChanged: _busy ? null : (value) { if (value != null) setState(() => _source = value); }),
            const SizedBox(height: 20),
            if (_source == 'mysql_primary') ...[
              for (final entry in <int, String>{0:'主机地址',1:'端口',2:'数据库名',3:'MySQL 连接账号',4:'MySQL 连接密码',5:'应用登录用户名'}.entries)
                Padding(padding: const EdgeInsets.only(bottom: 16), child: TextField(
                  controller: _controllers[entry.key], enabled: !_busy,
                  obscureText: entry.key == 4 && !_showPassword,
                  decoration: InputDecoration(labelText: entry.value,
                    suffixIcon: entry.key == 4 ? IconButton(
                      tooltip: _showPassword ? '隐藏密码' : '显示密码',
                      onPressed: () => setState(() => _showPassword = !_showPassword),
                      icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility)) : null))),
              const Text('MySQL 连接账号用于连接数据库；应用登录用户名是您在诊所软件中的账号。'),
              Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
                icon: const Icon(Icons.wifi_find), label: const Text('测试连接'),
                onPressed: _busy ? null : () => _run(() async {
                  _message = await widget.service.testMysqlConnection(_target(), _controllers[5].text.trim());
                }))),
              const Divider(height: 32),
              DropdownButtonFormField<int>(key: ValueKey(_seconds), initialValue: _seconds,
                decoration: const InputDecoration(labelText: '离线后检测 MySQL 恢复的间隔'),
                items: const [DropdownMenuItem(value:15,child:Text('15 秒')),
                  DropdownMenuItem(value:30,child:Text('30 秒（默认）')),
                  DropdownMenuItem(value:60,child:Text('1 分钟'))],
                onChanged: _busy ? null : (value) { if (value != null) setState(() => _seconds = value); }),
              Align(alignment: Alignment.centerLeft, child: TextButton(
                onPressed: _busy ? null : () => _run(() async {
                  await widget.service.setReconnectInterval(_seconds);
                  _message = '重连周期已保存并立即生效，其他编辑内容未保存。';
                }), child: const Text('仅保存重连周期'))),
              const SizedBox(height: 16),
              Text('本机专属副本', style: Theme.of(context).textTheme.titleMedium),
              SelectableText(_replicaPath),
              const Text('断网时使用此副本，尽量避免离线录入；必要录入会持久保存，主库恢复后自动回传。由系统管理，无需选择文件。'),
            ] else ...[
              TextField(controller: _controllers[6], enabled: !_busy,
                  decoration: const InputDecoration(labelText: '独立 SQLite 文件路径')),
              Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
                icon: const Icon(Icons.folder_open), label: const Text('选择已有独立 SQLite 文件'),
                onPressed: _busy ? null : () async {
                  final result = await FilePicker.platform.pickFiles(type: FileType.custom,
                    allowedExtensions: ['db','sqlite','sqlite3']);
                  final file = result?.files.single.path;
                  if (file != null && mounted) setState(() => _controllers[6].text = file);
                })),
              const Text('此文件完全独立使用，不参与 MySQL 同步，也不是断网时使用的专属副本。不会自动新建不存在的文件。'),
            ],
            const SizedBox(height: 24),
            Wrap(spacing: 12, runSpacing: 12, children: [
              TextButton(onPressed: _busy ? null : () => _run(_load), child: const Text('取消修改')),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('保存配置'))]),
            const SizedBox(height: 12),
            const Text('连接变更保存后需完整重启。存在未回传任务或恢复草稿时禁止换库。此页不会迁移表或导入旧数据。'),
          ]),
          _card('备份设置', [Text('当前备份对象：${widget.backupSummary}'), const Text('备份对象单独设置，修改它不会切换日常业务数据源。'),
            if (widget.onOpenBackup != null) Align(alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _restart ? null : widget.onOpenBackup, child: const Text('前往备份设置')))]),
        ])))));
  }
}
