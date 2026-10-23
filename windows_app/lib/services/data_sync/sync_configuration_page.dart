import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'database_targets.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import '../../features/settings/widgets/data_settings_widgets.dart';
import '../../theme/theme_context_extensions.dart';
import '../../widgets/success_toast.dart';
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
      this.onSaved,
      this.onOpenBackup,
      this.backupSummary = '尚未确认备份对象'});
  final SyncConfigurationService service;
  final String dataDirectory;
  final String standalonePath;
  final SyncMysqlTarget? initialMysql;
  final Future<void> Function()? onSaved;
  final VoidCallback? onOpenBackup;
  final String backupSummary;
  @override
  State<SyncConfigurationPage> createState() => _SyncConfigurationPageState();
}

class _SyncConfigurationPageState extends State<SyncConfigurationPage> {
  final _controllers = List.generate(6, (_) => TextEditingController());
  String _source = 'mysql_primary';
  int _seconds = defaultReconnectIntervalSeconds;
  bool _showPassword = false;
  String _effective = '正在读取已保存配置';
  String _effectiveSource = 'mysql_primary';
  String _replicaPath = '尚未创建';
  bool _loading = true;
  bool _dirty = false;
  bool _busy = false;
  bool _restart = false;
  bool _editingConnection = false;
  bool _editingReconnect = false;
  int _savedSeconds = defaultReconnectIntervalSeconds;
  String? _message;
  String? _saveError;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _source = 'mysql_primary';
    _seconds = defaultReconnectIntervalSeconds;
    _showPassword = false;
    final target = widget.initialMysql;
    final values = [
      target?.host ?? '',
      '${target?.port ?? 3306}',
      target?.database ?? '',
      target?.user ?? '',
      target?.password ?? '',
      widget.standalonePath
    ];
    for (var i = 0; i < values.length; i++) {
      _controllers[i].text = values[i];
    }
    try {
      final raw = await widget.service.store.read();
      if (raw != null) {
        final source = raw['selected_source'];
        if (source is! String ||
            !const {'mysql_primary', 'sqlite_standalone'}.contains(source)) {
          throw SyncProtocolException('validation', '数据源配置格式无效');
        }
        _source = source;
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
        if (standalone is String) _controllers[5].text = standalone;
      }
      _effectiveSource = _source;
      _effective = _source == 'mysql_primary'
          ? '${_controllers[0].text}:${_controllers[1].text}/${_controllers[2].text}'
          : _controllers[5].text;
      final replica = await DatabaseTargets.resolve(BackupTarget.mysqlReplica);
      _replicaPath = replica.location.isEmpty ? '尚未创建专属副本' : replica.location;
      _message = SyncSessionFactory.configurationWarning;
    } catch (error) {
      _message = '配置读取失败：$error';
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _dirty = false;
        _editingConnection = false;
        _editingReconnect = false;
        _savedSeconds = _seconds;
      });
    }
  }

  Future<void> _run(Future<void> Function() work,
      {bool connectionSave = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      if (connectionSave) _saveError = null;
    });
    try {
      await work();
    } catch (error) {
      _message = error is SyncProtocolException
          ? error.message
          : '操作失败，原配置及缓存保留，请检查目标连接和结构';
      if (connectionSave) {
        _saveError = _message;
        _message = null;
        if (mounted) {
          AppToastManager.showError(context, message: '保存失败：$_saveError');
        }
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  SyncMysqlTarget _target() {
    final port = int.tryParse(_controllers[1].text);
    if (port == null || port < 1 || port > 65535) {
      throw SyncProtocolException('validation', '端口无效');
    }
    return SyncMysqlTarget(
        host: _controllers[0].text.trim(),
        port: port,
        database: _controllers[2].text.trim(),
        user: _controllers[3].text.trim(),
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
              dataDirectory: widget.dataDirectory,
              standalonePath: _controllers[5].text,
              reconnectSeconds: _seconds);
        } else {
          await widget.service.selectStandalone(_controllers[5].text);
        }
        await widget.onSaved?.call();
        _restart = true;
        _editingConnection = false;
        _dirty = false;
        _saveError = null;
        _effectiveSource = _source;
        _effective = _source == 'mysql_primary'
            ? '${_controllers[0].text.trim()}:${_controllers[1].text}/${_controllers[2].text.trim()}'
            : _controllers[5].text;
        _message = '全局配置已保存。请关闭并重新启动应用后登录；原数据库、JSON 和离线任务均保留。';
        if (mounted) {
          AppToastManager.showSuccess(context, message: '配置已保存，请完整重启应用后生效');
        }
      }, connectionSave: true);
  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _editable => !_loading && !_busy && !_restart;
  bool get _connectionEditable => _editable && _editingConnection;
  bool get _reconnectEditable => _editable && _editingReconnect;

  Widget _editButton(String id, VoidCallback onPressed) => TextButton.icon(
      key: ValueKey('edit-$id'),
      onPressed: _editable ? onPressed : null,
      icon: const Icon(Icons.edit_outlined, size: 16),
      label: const Text('编辑'));

  Future<void> _testConnection() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.service.testMysqlConnection(_target());
      if (mounted) {
        AppToastManager.showSuccess(context, message: '连接成功：$result');
      }
    } catch (error) {
      final reason =
          error is SyncProtocolException ? error.message : error.toString();
      if (mounted) {
        AppToastManager.showError(context, message: '连接失败：$reason');
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  void _markDirty(String _) => setState(() => _dirty = true);

  Widget _field(int index, String label) => DataSettingsField(
        key: ValueKey('source-field-$index'),
        label: label,
        controller: _controllers[index],
        enabled: _connectionEditable,
        onChanged: _markDirty,
        keyboardType: index == 1 ? TextInputType.number : null,
        obscureText: index == 4 && !_showPassword,
        suffixIcon: index == 4
            ? IconButton(
                tooltip: _showPassword ? '隐藏密码' : '显示密码',
                onPressed: _connectionEditable
                    ? () => setState(() => _showPassword = !_showPassword)
                    : null,
                icon: Icon(
                    _showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18),
              )
            : null,
      );

  Widget _pair(Widget first, Widget second, {bool narrowSecond = false}) =>
      LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 380) {
          return Column(children: [first, const SizedBox(height: 16), second]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: first),
          const SizedBox(width: 16),
          if (narrowSecond)
            SizedBox(width: 112, child: second)
          else
            Expanded(child: second),
        ]);
      });

  Widget _currentConnection() {
    final session = SyncRuntime.instance.session;
    final blocked =
        session is PatientSyncSession && session.blockedMessage != null;
    final offline = session is PatientSyncSession && session.offline;
    final online =
        session is PatientSyncSession && !offline && !blocked && !_restart;
    final status = _restart
        ? '待重启生效'
        : blocked
            ? '同步受阻'
            : offline
                ? '使用离线副本'
                : online
                    ? '已连接'
                    : '已保存配置';
    final color = blocked
        ? context.tokens.error
        : offline || _restart
            ? context.tokens.warningAccent
            : online
                ? context.tokens.success
                : context.tokens.iconMuted;
    return DataSettingsCard(
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: online
                ? context.tokens.successContainer
                : context.tokens.mutedBackground,
            shape: BoxShape.circle,
          ),
          child: Icon(online ? Icons.check : Icons.storage_outlined,
              color: color, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('当前连接',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                DataSettingsBadge(status,
                    warning: offline || blocked || _restart),
              ]),
          const SizedBox(height: 6),
          Text(
              '${_effectiveSource == 'mysql_primary' ? 'MySQL 主库' : '独立 SQLite'} · $_effective',
              key: const ValueKey('effective-source'),
              style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
        ])),
      ]),
    );
  }

  Widget _modePicker() {
    final choices = [
      for (final mysql in [true, false])
        DataSettingsChoice(
          title: mysql ? 'MySQL 主库' : '独立 SQLite',
          subtitle: mysql ? '主库连接 · 支持离线副本' : '本地文件 · 独立使用',
          icon:
              mysql ? Icons.storage_outlined : Icons.insert_drive_file_outlined,
          selected: _source == (mysql ? 'mysql_primary' : 'sqlite_standalone'),
          onTap: _connectionEditable
              ? () => setState(() {
                    _source = mysql ? 'mysql_primary' : 'sqlite_standalone';
                    _dirty = true;
                  })
              : null,
        ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 440) {
        return Column(
            children: [choices[0], const SizedBox(height: 10), choices[1]]);
      }
      return Row(children: [
        Expanded(child: choices[0]),
        const SizedBox(width: 12),
        Expanded(child: choices[1])
      ]);
    });
  }

  Widget _connectionForm() => DataSettingsCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DataSettingsHeading(
              title: '连接配置',
              subtitle: '所有业务模块共用此数据源。',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                DataSettingsBadge(
                    _restart
                        ? '待重启生效'
                        : _editingConnection
                            ? (_dirty ? '有未保存修改' : '编辑中')
                            : '已保存',
                    warning: _dirty || _restart),
                if (!_editingConnection) ...[
                  const SizedBox(width: 8),
                  _editButton('connection',
                      () => setState(() => _editingConnection = true)),
                ],
              ])),
          const SizedBox(height: 24),
          const Text('业务数据源', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          _modePicker(),
          const SizedBox(height: 24),
          if (_source == 'mysql_primary') ...[
            _pair(_field(0, '主机地址'), _field(1, '端口'), narrowSecond: true),
            const SizedBox(height: 18),
            _pair(_field(2, '数据库名'), _field(3, 'MySQL 连接账号')),
            const SizedBox(height: 18),
            _field(4, 'MySQL 连接密码'),
            const SizedBox(height: 18),
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Text('保存前可先测试连接',
                      style: TextStyle(
                          fontSize: 12, color: context.tokens.textMuted)),
                  OutlinedButton.icon(
                      icon: const Icon(Icons.link, size: 16),
                      label: const Text('测试连接'),
                      onPressed: _editable ? _testConnection : null),
                ]),
          ] else ...[
            _field(5, '独立 SQLite 文件路径'),
            const SizedBox(height: 12),
            Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                    icon: const Icon(Icons.folder_open, size: 16),
                    label: const Text('选择已有文件'),
                    onPressed: _connectionEditable
                        ? () => _run(() async {
                              final result = await FilePicker.platform
                                  .pickFiles(
                                      type: FileType.custom,
                                      allowedExtensions: [
                                    'db',
                                    'sqlite',
                                    'sqlite3'
                                  ]);
                              final file = result?.files.single.path;
                              if (file != null && mounted) {
                                _controllers[5].text = file;
                                _dirty = true;
                              }
                            })
                        : null)),
            const SizedBox(height: 16),
            const DataSettingsNote('此文件独立使用，不参与 MySQL 同步。请选择已有独立库。'),
          ],
          const Divider(height: 36),
          LayoutBuilder(builder: (context, constraints) {
            final actions = Wrap(spacing: 8, children: [
              TextButton(
                  onPressed: _connectionEditable
                      ? () => _run(() async {
                            await _load();
                            _saveError = null;
                          })
                      : null,
                  child: const Text('取消修改')),
              FilledButton(
                  onPressed: _connectionEditable ? _save : null,
                  child: const Text('保存配置')),
            ]);
            const note = DataSettingsNote('连接变更在完整重启后生效');
            if (constraints.maxWidth < 520) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    note,
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerRight, child: actions),
                  ]);
            }
            return Row(children: [
              const Expanded(child: note),
              const SizedBox(width: 12),
              actions
            ]);
          }),
          if (_saveError != null) ...[
            const SizedBox(height: 12),
            DataSettingsNote(_saveError ?? '',
                key: const ValueKey('connection-save-error'), warning: true),
          ],
        ]),
      );

  Widget _reconnectSettings() => DataSettingsCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DataSettingsHeading(
              title: '断线重连',
              icon: Icons.refresh,
              trailing: _editingReconnect
                  ? null
                  : _editButton('reconnect',
                      () => setState(() => _editingReconnect = true))),
          const SizedBox(height: 14),
          Text('离线后，自动检测主库是否恢复。',
              style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
          const SizedBox(height: 16),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final seconds in reconnectIntervalSeconds)
                ButtonSegment(
                    value: seconds,
                    label: Text(seconds == 60 ? '1 分钟' : '$seconds 秒'))
            ],
            selected: {_seconds},
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? context.tokens.selectedBackground
                      : context.tokens.cardBackground),
              foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? context.tokens.primaryAccent
                      : context.tokens.textMuted),
              side: WidgetStateProperty.resolveWith((states) => BorderSide(
                  color: states.contains(WidgetState.selected)
                      ? context.tokens.primaryAccent
                      : context.tokens.border)),
              visualDensity: VisualDensity.compact,
              textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12)),
              padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8)),
            ),
            onSelectionChanged: _reconnectEditable
                ? (value) => setState(() => _seconds = value.single)
                : null,
          ),
          const SizedBox(height: 12),
          if (_editingReconnect)
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              TextButton(
                  onPressed: _reconnectEditable
                      ? () => setState(() {
                            _seconds = _savedSeconds;
                            _editingReconnect = false;
                          })
                      : null,
                  child: const Text('取消')),
              TextButton.icon(
                  icon: const Icon(Icons.arrow_forward, size: 14),
                  iconAlignment: IconAlignment.end,
                  onPressed: _reconnectEditable
                      ? () => _run(() async {
                            await widget.service.setReconnectInterval(_seconds);
                            _savedSeconds = _seconds;
                            _editingReconnect = false;
                            _message = '重连周期已保存并立即生效，其他编辑内容未保存。';
                          })
                      : null,
                  label: const Text('单独保存')),
            ]),
        ]),
      );

  Widget _replicaSummary() => DataSettingsCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DataSettingsHeading(
              title: '本机专属副本', icon: Icons.shield_outlined),
          const SizedBox(height: 18),
          Row(children: [
            Icon(Icons.insert_drive_file_outlined,
                size: 22, color: context.tokens.primaryAccent),
            const SizedBox(width: 10),
            Expanded(
                child: Text(path.basename(_replicaPath),
                    style: const TextStyle(fontSize: 13))),
          ]),
          const SizedBox(height: 12),
          Text('断网时读取副本，必要录入在联网后自动回传。',
              style: TextStyle(
                  fontSize: 12, height: 1.7, color: context.tokens.textMuted)),
          DataSettingsDetails(
              title: '查看文件位置',
              child: SelectableText(_replicaPath,
                  style: const TextStyle(fontSize: 12))),
        ]),
      );

  Widget _backupShortcut() => DataSettingsCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DataSettingsHeading(
              title: '备份与恢复', icon: Icons.cloud_upload_outlined),
          const SizedBox(height: 12),
          Text('当前对象：${widget.backupSummary}',
              style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
          if (widget.onOpenBackup != null) ...[
            const SizedBox(height: 8),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: _restart ? null : widget.onOpenBackup,
                    icon: const Icon(Icons.arrow_forward, size: 15),
                    iconAlignment: IconAlignment.end,
                    label: const Text('前往备份设置'))),
          ],
        ]),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_restart,
        child: Scaffold(
          backgroundColor: context.tokens.pageBackground,
          appBar: AppBar(
              automaticallyImplyLeading: !_restart, title: const Text('数据源配置')),
          body: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                    maxWidth: DataSettingsMetrics.maxWidth),
                child: ListView(
                    padding: const EdgeInsets.all(DataSettingsMetrics.padding),
                    children: [
                      Text('DATA & STORAGE',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 2,
                              color: context.tokens.primaryAccent)),
                      const SizedBox(height: 8),
                      const Text('数据与备份',
                          style: TextStyle(
                              fontSize: 26, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      Text('管理诊所的数据连接与本地备份。',
                          style: TextStyle(
                              fontSize: 13, color: context.tokens.textMuted)),
                      const SizedBox(height: 24),
                      if (_loading || _busy) const LinearProgressIndicator(),
                      const SizedBox(height: 12),
                      _currentConnection(),
                      if (_message != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: DataSettingsNote(_message ?? '',
                                warning: true)),
                      const SizedBox(height: DataSettingsMetrics.gap),
                      LayoutBuilder(builder: (context, constraints) {
                        final aside = Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_source == 'mysql_primary') ...[
                                _reconnectSettings(),
                                const SizedBox(height: 16),
                                _replicaSummary(),
                                const SizedBox(height: 16),
                              ],
                              _backupShortcut(),
                            ]);
                        if (constraints.maxWidth <
                            DataSettingsMetrics.wideWidth) {
                          return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _connectionForm(),
                                const SizedBox(height: DataSettingsMetrics.gap),
                                aside,
                              ]);
                        }
                        return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: _connectionForm()),
                              const SizedBox(width: DataSettingsMetrics.gap),
                              Expanded(flex: 3, child: aside),
                            ]);
                      }),
                    ]),
              )),
        ),
      );
}
