import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'sync_maintenance_page.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../features/settings/widgets/settings_ui.dart';
import '../../theme/app_theme.dart';
import '../../widgets/toast_manager.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';

/// 端口校验（检测、测试、保存共用）。
int parseSyncPort(String text) {
  final port = int.tryParse(text.trim());
  if (port == null || port < 1 || port > 65535) {
    throw SyncProtocolException('validation', '端口无效（1～65535）');
  }
  return port;
}

/// 全局数据源（安卓）：当前连接 → 连接配置（编辑锁、测试后保存）→ 断线重连 → 本机专属副本。
class SyncConfigurationPage extends StatefulWidget {
  const SyncConfigurationPage({
    super.key,
    required this.service,
    required this.dataDirectory,
    required this.standalonePath,
    this.initialMysql,
    this.onSaved,
  });
  final SyncConfigurationService service;
  final String dataDirectory;
  final String standalonePath;

  /// 旧配置里的主机等（只用于预填；密码不进输入框，只作“留空沿用”）。
  final SyncMysqlTarget? initialMysql;
  final Future<void> Function(SyncMysqlTarget? mysql)? onSaved;
  @override
  State<SyncConfigurationPage> createState() => _SyncConfigurationPageState();
}

class _SyncConfigurationPageState extends State<SyncConfigurationPage> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _database = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _sqlite = TextEditingController();

  String _source = 'mysql_primary';
  String _savedSource = 'mysql_primary';
  bool _hasSaved = false;
  String _savedPassword = '';
  int _seconds = defaultReconnectIntervalSeconds;
  int _savedSeconds = defaultReconnectIntervalSeconds;
  bool _loading = true;
  bool _busy = false;
  bool _restart = false;
  bool _editing = false;
  bool _showPassword = false;
  String? _tested;
  String? _testResult;
  List<String> _testIssues = const [];
  String? _warning;
  Map<String, String> _savedFields = const {};
  Map<String, String>? _activeFields;
  String? _activeSource;

  @override
  void initState() {
    super.initState();
    for (final c in [_host, _port, _database, _user, _password, _sqlite]) {
      c.addListener(_changed);
    }
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final target = widget.initialMysql;
    _host.text = target?.host ?? '';
    _port.text = '${target?.port ?? 3306}';
    _database.text = target?.database ?? '';
    _user.text = target?.user ?? '';
    _savedPassword = target?.password ?? '';
    _sqlite.text = widget.standalonePath;
    try {
      final raw = await widget.service.store.read();
      if (raw != null) {
        _hasSaved = true;
        _source = _savedSource = raw['selected_source'] as String;
        final period = raw['mysql_reconnect_interval_seconds'];
        if (period is int && reconnectIntervalSeconds.contains(period)) {
          _seconds = _savedSeconds = period;
        } else if (period != null) {
          _warning =
              '原重连周期不在可选项中，按 $defaultReconnectIntervalSeconds 秒显示，保存后写入。';
        }
        final mysql = raw['mysql'];
        if (mysql is Map) {
          if (mysql['host'] != null) _host.text = '${mysql['host']}';
          if (mysql['port'] != null) _port.text = '${mysql['port']}';
          if (mysql['database'] != null) {
            _database.text = '${mysql['database']}';
          }
          if (mysql['user'] != null) _user.text = '${mysql['user']}';
          final ref = mysql['password_ref'];
          if (ref is String) {
            _savedPassword = await widget.service.readCredential(ref);
          }
        }
        final standalone = raw['standalone_sqlite_path'];
        if (standalone is String) _sqlite.text = standalone;
      }
      _warning ??= SyncSessionFactory.configurationWarning;
    } catch (error) {
      _warning = '配置读取失败，原配置保留：$error';
    }
    _password.clear();
    _savedFields = _fields();
    _activeFields ??= Map.of(_savedFields);
    _activeSource ??= _savedSource;
    _editing = !_hasSaved;
    _loading = false;
    if (mounted) setState(() {});
  }

  Map<String, String> _fields() => {
    'source': _source,
    'host': _host.text.trim(),
    'port': _port.text.trim(),
    'database': _database.text.trim(),
    'user': _user.text.trim(),
    'password': _password.text,
    'sqlite': _sqlite.text.trim(),
  };

  bool get _dirty =>
      _editing && _fields().toString() != _savedFields.toString();

  String get _effectivePassword =>
      _password.text.isEmpty ? _savedPassword : _password.text;

  String get _signature =>
      _source == 'mysql_primary'
          ? '${_fields()}|${_effectivePassword.hashCode}'
          : 'sqlite|${_sqlite.text.trim()}';

  bool get _testedNow => _tested != null && _tested == _signature;

  SyncMysqlTarget _target() {
    final port = parseSyncPort(_port.text);
    final target = SyncMysqlTarget(
      host: _host.text.trim(),
      port: port,
      database: _database.text.trim(),
      user: _user.text.trim(),
      password: _effectivePassword,
    );
    if (target.host.isEmpty || target.database.isEmpty || target.user.isEmpty) {
      throw SyncProtocolException('validation', '请填写主机、数据库和 MySQL 账号');
    }
    return target;
  }

  Future<void> _run(
    Future<String?> Function() work, {
    String failurePrefix = '',
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final message = await work();
      if (mounted && message != null) {
        SuccessToastManager.show(
          context,
          message: message,
          duration: const Duration(seconds: 4),
        );
      }
    } catch (error) {
      final reason =
          error is SyncProtocolException
              ? error.message
              : '操作失败，原配置及缓存保留：$error';
      if (mounted) {
        SuccessToastManager.showError(
          context,
          message: '$failurePrefix$reason',
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _test() => _run(failurePrefix: '测试失败：', () async {
    _testResult = null;
    _testIssues = const [];
    final signature = _signature;
    String result;
    if (_source == 'mysql_primary') {
      result = await widget.service.testMysqlConnection(_target());
    } else {
      if (_sqlite.text.trim().isEmpty) {
        throw SyncProtocolException('validation', '请先选择独立 SQLite 文件');
      }
      final issues = await widget.service.inspectStandaloneTarget(
        _sqlite.text.trim(),
      );
      if (issues.isNotEmpty) {
        _testIssues = issues;
        throw SyncProtocolException(
          'schema_mismatch',
          '发现 ${issues.length} 项阻断问题，请查看连接检查详情',
        );
      }
      result = '独立 SQLite 文件与库身份检查通过；未执行完整业务结构检测。';
    }
    _tested = signature;
    _testResult = result;
    return '测试成功，可以保存';
  });

  Future<void> _save() => _run(failurePrefix: '保存失败：', () async {
    if (!_testedNow) {
      throw SyncProtocolException('validation', '请先用当前内容测试连接');
    }
    if (_source == 'mysql_primary') {
      final target = _target();
      await widget.service.selectMysql(
        target: target,
        dataDirectory: widget.dataDirectory,
        standalonePath: _sqlite.text.trim(),
        reconnectSeconds: _savedSeconds,
      );
      await widget.onSaved?.call(target);
      _savedPassword = target.password;
    } else {
      await widget.service.selectStandalone(_sqlite.text.trim());
      await widget.onSaved?.call(null);
    }
    _password.clear();
    _savedSource = _source;
    _hasSaved = true;
    _savedFields = _fields();
    _editing = false;
    _restart = true;
    return '配置已保存，请按页面上的步骤重启应用';
  });

  Future<bool> _confirmDiscard() => showSyncMaintenanceSheet(
    context,
    title: '放弃修改？',
    description: '连接配置还没有保存，放弃后恢复为已保存的内容。',
    confirmLabel: '放弃',
    icon: Icons.edit_outlined,
    dangerous: true,
  );

  Future<void> _cancel() async {
    if (_dirty && !await _confirmDiscard()) return;
    setState(() => _busy = true);
    await _load();
    if (mounted) {
      setState(() {
        _busy = false;
        _editing = false;
        _tested = null;
        _testResult = null;
      });
    }
  }

  Future<void> _pickSqlite() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['db', 'sqlite', 'sqlite3'],
    );
    if (!mounted || result == null) return;
    final path = result.files.isEmpty ? null : result.files.single.path;
    if (path == null || path.isEmpty) {
      SuccessToastManager.showError(context, message: '没有拿到文件路径，请重新选择');
      return;
    }
    _sqlite.text = path;
  }

  Future<void> _saveReconnect(int seconds) => _run(() async {
    await widget.service.setReconnectInterval(seconds);
    _seconds = _savedSeconds = seconds;
    return '重连周期已保存并立即生效';
  });

  @override
  void dispose() {
    for (final c in [_host, _port, _database, _user, _password, _sqlite]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (await _confirmDiscard() && context.mounted) {
        setState(() => _editing = false);
        Navigator.of(context).maybePop();
      }
    },
    child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : SettingsPageLayout(
                children: [
                  const SettingsIntro('数据从哪里来', '管理当前连接，以及这台设备使用的数据。'),
                  if (_busy) const LinearProgressIndicator(minHeight: 2),
                  _statusCard(),
                  const SizedBox(height: 16),
                  _connectionCard(),
                  const SizedBox(height: 16),
                  if (_savedSource == 'mysql_primary') ...[
                    _reconnectCard(),
                    const SizedBox(height: 16),
                    const SettingsSectionHeading('这台设备的数据'),
                    _replicaCard(),
                    const SizedBox(height: 8),
                    const SettingsNote('副本下载与初始化统一在同步页面操作。'),
                  ],
                ],
              ),
    ),
  );

  Widget _statusCard() {
    final colors = Theme.of(context).colorScheme;
    final session = SyncRuntime.instance.session;
    final mysql = _activeSource == 'mysql_primary';
    final fields = _activeFields ?? _savedFields;
    final online = session is PatientSyncSession && !session.offline;
    final label =
        _restart
            ? '待重启生效'
            : !_hasSaved
            ? '未配置'
            : !mysql
            ? '本机数据'
            : online
            ? '主库在线'
            : '主库未连接';
    final statusColor =
        _restart || !_hasSaved || (mysql && !online)
            ? AppTheme.warningColor
            : AppTheme.successColor;
    return SyncMaintenancePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: SettingsNote('当前数据源')),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  label,
                  style: TextStyle(fontSize: 11, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            mysql ? 'MySQL 主库' : '独立 SQLite',
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          SettingsNote(mysql ? '在线保存，本机专属副本支持离线查看。' : '数据保存在选定的本地 SQLite 文件中。'),
          const Divider(height: 30),
          if (mysql)
            Wrap(
              spacing: 20,
              runSpacing: 12,
              children: [
                _statusValue('数据库', fields['database'] ?? ''),
                _statusValue(
                  '服务器',
                  '${fields['host'] ?? ''} : ${fields['port'] ?? ''}',
                ),
              ],
            )
          else
            _statusValue('数据库文件', fields['sqlite'] ?? ''),
          if (_warning != null) ...[
            const SizedBox(height: 12),
            SettingsNote(_warning ?? '', color: colors.error),
          ],
          if (_restart) ...[const SizedBox(height: 16), _restartCard()],
        ],
      ),
    );
  }

  Widget _statusValue(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SettingsNote(label),
      const SizedBox(height: 3),
      Text(value.isEmpty ? '未配置' : value, style: const TextStyle(fontSize: 13)),
    ],
  );

  Widget _restartCard() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppTheme.warningColor.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(11),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '配置已保存，需要完整重启后生效',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        SizedBox(height: 6),
        SettingsNote('在最近任务中完全关闭应用，再重新打开并登录。原数据库、配置与离线任务保留；当前会话仍使用原连接。'),
      ],
    ),
  );

  Widget _connectionCard() {
    final colors = Theme.of(context).colorScheme;
    final locked = !_editing || _busy || _restart;
    final mysql = _source == 'mysql_primary';
    return SyncMaintenancePanel(
      title: '连接配置',
      icon: Icons.dns_outlined,
      trailing:
          !_editing
              ? TextButton(
                onPressed:
                    _busy || _restart
                        ? null
                        : () => setState(() => _editing = true),
                child: const Text('编辑'),
              )
              : Text(
                _dirty ? '有未保存修改' : '编辑中',
                style: TextStyle(fontSize: 11, color: colors.primary),
              ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsChoices<String>(
            options: const {
              'mysql_primary': 'MySQL 主库',
              'sqlite_standalone': '独立 SQLite',
            },
            value: _source,
            onChanged:
                locked ? null : (value) => setState(() => _source = value),
          ),
          const SizedBox(height: 10),
          SettingsNote(
            mysql ? '诊所多设备共享数据，设备各自保留专属副本。' : '仅使用选定的 SQLite 文件，不与 MySQL 同步。',
          ),
          const Divider(height: 30),
          if (mysql) ...[
            if (locked) ...[
              _serverFields(locked: true),
              _kv('数据库名', _database.text),
              _kv('MySQL 账号', _user.text),
              _kv('MySQL 密码', _savedPassword.isEmpty ? '未保存' : '已保存 ••••••'),
            ] else ...[
              _serverFields(locked: false),
              _input(_database, '数据库名'),
              _input(_user, 'MySQL 账号'),
              _input(
                _password,
                'MySQL 密码',
                obscure: !_showPassword,
                hint: _savedPassword.isEmpty ? '输入密码' : '已保存，留空沿用',
                suffix: IconButton(
                  tooltip: _showPassword ? '隐藏密码' : '显示密码',
                  icon: Icon(
                    _showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                  onPressed:
                      _busy
                          ? null
                          : () =>
                              setState(() => _showPassword = !_showPassword),
                ),
              ),
            ],
          ] else ...[
            if (locked)
              _kv('独立 SQLite 文件', _sqlite.text)
            else ...[
              _input(_sqlite, '独立 SQLite 文件路径'),
              SyncMaintenanceAction(
                label: '选择已有文件',
                icon: Icons.folder_open_outlined,
                onPressed: _busy ? null : _pickSqlite,
              ),
            ],
          ],
          if (_testIssues.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                key: const ValueKey('connection-test-details'),
                title: Text(
                  '连接检查详情（${_testIssues.length} 项）',
                  style: const TextStyle(fontSize: 13),
                ),
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Text(_testIssues.join('\n')),
                    ),
                  ),
                ],
              ),
            ),
          if (_editing && !_restart) ...[
            const SizedBox(height: 4),
            const SettingsNote('保存后需完整重启应用，新连接才会生效。'),
            if (_testedNow && _testResult != null) ...[
              const SizedBox(height: 10),
              SettingsNote(_testResult ?? '', color: AppTheme.successColor),
            ],
            const SizedBox(height: 16),
            SyncMaintenanceAction(
              label: _testedNow ? '已测试 ✓' : '测试连接',
              onPressed: _busy ? null : _test,
            ),
            const SizedBox(height: 10),
            SettingsActions(
              children: [
                if (_hasSaved)
                  SyncMaintenanceAction(
                    label: '取消',
                    onPressed: _busy ? null : _cancel,
                  ),
                SyncMaintenanceAction(
                  label: '保存配置',
                  primary: true,
                  onPressed: _busy || !_testedNow ? null : _save,
                ),
              ],
            ),
            const SizedBox(height: 10),
            const SettingsNote('须用当前内容测试成功后保存；存在待回传任务时不能换库。本页不迁移表或导入数据。'),
          ],
        ],
      ),
    );
  }

  Widget _serverFields({required bool locked}) => LayoutBuilder(
    builder: (context, constraints) {
      final host = locked ? _kv('主机地址', _host.text) : _input(_host, '主机地址');
      final port =
          locked ? _kv('端口', _port.text) : _input(_port, '端口', number: true);
      if (MediaQuery.textScalerOf(context).scale(14) > 18.9) {
        return Column(children: [host, port]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: host),
          const SizedBox(width: 12),
          Expanded(child: port),
        ],
      );
    },
  );

  Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsNote(label),
        const SizedBox(height: 4),
        SelectableText(
          value.isEmpty ? '未填写' : value,
          style: const TextStyle(fontSize: 14),
        ),
      ],
    ),
  );

  Widget _input(
    TextEditingController controller,
    String label, {
    bool obscure = false,
    bool number = false,
    String? hint,
    Widget? suffix,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsNote(label),
          const SizedBox(height: 5),
          Semantics(
            label: label,
            child: TextField(
              key: ValueKey('sync-field-$label'),
              controller: controller,
              obscureText: obscure,
              readOnly: _busy,
              keyboardType: number ? TextInputType.number : TextInputType.text,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: hint,
                isDense: true,
                filled: true,
                fillColor: colors.surfaceContainerLow,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colors.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .55),
                  ),
                ),
                suffixIcon: suffix,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reconnectCard() => SyncMaintenancePanel(
    title: '断线自动重连',
    icon: Icons.schedule_outlined,
    child: SettingsPreference(
      title: '重试间隔',
      description: '连接中断后自动尝试恢复，保存后立即生效。',
      control: SettingsDropdown<int>(
        key: const ValueKey('reconnect_interval'),
        value: _seconds,
        options: const {15: '15 秒', 30: '30 秒', 60: '1 分钟'},
        onChanged:
            _busy || !_hasSaved || _restart
                ? null
                : (value) {
                  if (value != null) _saveReconnect(value);
                },
      ),
    ),
  );

  Widget _replicaCard() {
    final session = SyncRuntime.instance.session;
    final ready =
        session is PatientSyncSession && session.authenticatedForMaintenance;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SyncMaintenanceListAction(
        title: '同步与本地副本',
        description: ready ? '查看同步状态、下载与维护本机副本' : '请先保存 MySQL 配置，完整重启并登录',
        icon: Icons.sync_rounded,
        onPressed:
            !ready || _busy || _restart
                ? null
                : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SyncMaintenancePage(session: session),
                  ),
                ),
      ),
    );
  }
}
