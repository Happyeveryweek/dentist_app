import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import 'sync_maintenance_page.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../widgets/confirm_dialogs.dart';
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

const _blue = Color(0xFF1A73E8);
const _muted = Color(0xFF888888);
const _line = Color(0xFFE1E3E8);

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
  bool _editingReconnect = false;
  bool _showPassword = false;
  String? _tested;
  String? _testResult;
  List<String> _testIssues = const [];
  String? _warning;
  Map<String, String> _savedFields = const {};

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

  Future<bool> _confirmDiscard() => DeleteConfirmDialogManager.show(
    context,
    title: '放弃修改？',
    message: '连接配置还没有保存，放弃后恢复为已保存的内容。',
    confirmText: '放弃',
    cancelText: '继续编辑',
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

  Future<void> _saveReconnect() => _run(() async {
    await widget.service.setReconnectInterval(_seconds);
    _savedSeconds = _seconds;
    _editingReconnect = false;
    return '重连周期已保存并立即生效';
  });

  Future<void> _downloadReplica() => _run(() async {
    final session = SyncRuntime.instance.session;
    if (session is! PatientSyncSession) {
      throw SyncProtocolException('not_ready', '请先保存 MySQL 配置，重新启动并登录');
    }
    final downloaded = await confirmAndDownloadReplica(context, session);
    return downloaded ? '已从当前主库完整下载本地副本' : null;
  });

  @override
  void dispose() {
    for (final c in [_host, _port, _database, _user, _password, _sqlite]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          setState(() => _editing = false);
          Navigator.of(context).maybePop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        body:
            _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  children: [
                    if (_busy) const LinearProgressIndicator(minHeight: 2),
                    _statusCard(),
                    _connectionCard(),
                    if (_savedSource == 'mysql_primary') ...[
                      _reconnectCard(),
                      _replicaCard(),
                    ],
                  ],
                ),
      ),
    );
  }

  Widget _card({required Widget child, Color? color}) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: color ?? Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0F000000),
          blurRadius: 3,
          offset: Offset(0, 1),
        ),
      ],
    ),
    child: child,
  );

  Widget _chip(String text, {Color fg = const Color(0xFF2E8B57), Color? bg}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: bg ?? fg.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, color: fg)),
      );

  static const _amber = Color(0xFFC76B00);

  Widget _title(String text, {String? sub, List<Widget> trailing = const []}) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      sub,
                      style: const TextStyle(fontSize: 10.5, color: _muted),
                    ),
                  ),
              ],
            ),
          ),
          ...trailing,
        ],
      );

  Widget _restartCard() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF7EC),
      borderRadius: BorderRadius.circular(10),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '配置已保存，需要完整重启后生效',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        SizedBox(height: 6),
        Text(
          '1. 返回桌面，在最近任务里把本应用划掉（完全关闭）\n'
          '2. 重新打开应用\n'
          '3. 用原账号登录；原数据库、配置和离线任务都保留',
          style: TextStyle(fontSize: 11.5, height: 1.7),
        ),
      ],
    ),
  );

  Widget _statusCard() {
    final session = SyncRuntime.instance.session;
    final mysql = _savedSource == 'mysql_primary';
    final (label, color) =
        _restart
            ? ('待重启生效', _amber)
            : !_hasSaved
            ? ('未配置', _amber)
            : !mysql
            ? ('独立 SQLite', const Color(0xFF2E8B57))
            : session is PatientSyncSession
            ? (session.offline
                ? ('使用离线副本', _amber)
                : ('已连接', const Color(0xFF2E8B57)))
            : ('未连接', _amber);
    final detail =
        mysql
            ? 'MySQL 主库 · ${_savedFields['host']}:${_savedFields['port']}/${_savedFields['database']}'
            : '独立 SQLite · ${_savedFields['sqlite']}';
    return _card(
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(
              label == '已连接' ? Icons.check : Icons.info_outline,
              size: 16,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '当前连接',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _chip(label, fg: color),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _hasSaved ? detail : '还没有保存数据源',
                  style: const TextStyle(fontSize: 10.5, color: _muted),
                ),
                if (_warning != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _warning!,
                      style: const TextStyle(fontSize: 10.5, color: _amber),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _connectionCard() {
    final locked = !_editing || _busy || _restart;
    final mysql = _source == 'mysql_primary';
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(
            '连接配置',
            sub: _editing ? '修改后需完整重启应用生效' : '所有业务模块共用此数据源',
            trailing: [
              if (!_editing) ...[
                TextButton.icon(
                  onPressed:
                      _busy || _restart
                          ? null
                          : () => setState(() => _editing = true),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('编辑'),
                ),
              ] else
                _chip(_dirty ? '有未保存修改' : '编辑中', fg: _amber),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _radio('mysql_primary', 'MySQL 主库', '支持离线副本', locked),
              const SizedBox(width: 8),
              _radio('sqlite_standalone', '独立 SQLite', '本地文件 · 不参与回传', locked),
            ],
          ),
          const SizedBox(height: 4),
          if (mysql) ...[
            if (locked) ...[
              _kv('主机 : 端口', '${_host.text} : ${_port.text}'),
              _kv('数据库', _database.text),
              _kv('账号', _user.text),
              _kv('密码', _savedPassword.isEmpty ? '未保存' : '已保存 ••••••'),
            ] else ...[
              Row(
                children: [
                  Expanded(flex: 22, child: _input(_host, '主机地址')),
                  const SizedBox(width: 8),
                  Expanded(flex: 10, child: _input(_port, '端口', number: true)),
                ],
              ),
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
                      () => setState(() => _showPassword = !_showPassword),
                ),
              ),
            ],
          ] else ...[
            if (locked)
              _kv('文件', _sqlite.text.isEmpty ? '未选择' : _sqlite.text)
            else ...[
              _input(_sqlite, '独立 SQLite 文件路径'),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _pickSqlite,
                  icon: const Icon(Icons.folder_open, size: 16),
                  label: const Text('选择已有文件'),
                ),
              ),
            ],
          ],
          if (_testIssues.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                key: const ValueKey('connection-test-details'),
                title: Text('连接检查详情（${_testIssues.length} 项）'),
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
          if (_restart) ...[const SizedBox(height: 8), _restartCard()],
          if (_editing && !_restart) ...[
            if (_testedNow && _testResult != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '✓ $_testResult',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF2E8B57),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _busy ? null : _test,
                child: Text(_testedNow ? '已测试 ✓' : '测试连接'),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (_hasSaved)
                  Expanded(
                    child: TextButton(
                      onPressed: _busy ? null : _cancel,
                      child: const Text('取消修改'),
                    ),
                  ),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy || !_testedNow ? null : _save,
                    child: const Text('保存并重启生效'),
                  ),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'ⓘ 必须用当前填写的内容测试成功才能保存；有待回传任务时不能换库。'
                '目标 MySQL 需已完成协议迁移，本页不迁移表或导入数据。',
                style: TextStyle(fontSize: 10, height: 1.6, color: _muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _radio(String value, String title, String sub, bool locked) {
    final on = _source == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: locked ? null : () => setState(() => _source = value),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFEEF4FE) : Colors.white,
            border: Border.all(color: on ? _blue : _line),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 12.5)),
                    Text(
                      sub,
                      style: const TextStyle(fontSize: 9.5, color: _muted),
                    ),
                  ],
                ),
              ),
              Icon(
                on ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 16,
                color: on ? _blue : _muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(vertical: 7),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Color(0xFFF0F0F2))),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 76,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '未填写' : value,
            style: const TextStyle(fontSize: 12),
          ),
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
  }) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextField(
      controller: controller,
      obscureText: obscure,
      readOnly: _busy,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        border: const OutlineInputBorder(),
        suffixIcon: suffix,
      ),
    ),
  );

  Widget _reconnectCard() => _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(
          '断线重连',
          sub: '离线后自动检测主库是否恢复，保存后立即生效',
          trailing: [
            if (!_editingReconnect)
              TextButton.icon(
                onPressed:
                    _busy || !_hasSaved || _restart
                        ? null
                        : () => setState(() => _editingReconnect = true),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: const Text('编辑'),
              )
            else
              _chip('编辑中', fg: _amber),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.selected)
                        ? _blue.withValues(alpha: 0.12)
                        : Colors.transparent,
              ),
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.selected) ? _blue : _muted,
              ),
              side: WidgetStateProperty.resolveWith(
                (states) => BorderSide(
                  color: states.contains(WidgetState.selected) ? _blue : _line,
                ),
              ),
            ),
            segments: [
              for (final s in const [15, 30, 60])
                ButtonSegment(value: s, label: Text(s == 60 ? '1 分钟' : '$s 秒')),
            ],
            selected: {_seconds},
            showSelectedIcon: false,
            onSelectionChanged:
                _editingReconnect && !_busy
                    ? (v) => setState(() => _seconds = v.single)
                    : null,
          ),
        ),
        if (_editingReconnect)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed:
                    _busy
                        ? null
                        : () => setState(() {
                          _seconds = _savedSeconds;
                          _editingReconnect = false;
                        }),
                child: const Text('取消'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : _saveReconnect,
                child: const Text('单独保存'),
              ),
            ],
          ),
      ],
    ),
  );

  Widget _replicaCard() {
    final session = SyncRuntime.instance.session;
    final ready =
        session is PatientSyncSession && session.authenticatedForMaintenance;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(
            '本机专属副本',
            sub: '断网时读取副本，录入在联网后自动回传。首次没有副本时会自动下载。',
            trailing: [
              _chip(
                ready ? '已启用' : '未启用',
                fg: ready ? const Color(0xFF2E8B57) : _amber,
              ),
            ],
          ),
          _link(
            '同步与本地副本',
            !ready || _busy || _restart
                ? null
                : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SyncMaintenancePage(session: session),
                  ),
                ),
            icon: Icons.sync_rounded,
            description: '查看同步状态、待回传任务与本地空间',
          ),
          const SizedBox(height: 10),
          _link(
            '从主库重新下载完整副本',
            _busy ||
                    !ready ||
                    _restart ||
                    session.offline ||
                    session.repairPending ||
                    session.blockedMessage != null
                ? null
                : _downloadReplica,
            icon: Icons.cloud_download_outlined,
            description: '重新获取主库完整数据，下载前需确认',
          ),
          if (ready)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                '有待回传任务时，重新下载不会覆盖本地数据。',
                style: TextStyle(fontSize: 10, color: _muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _link(
    String text,
    VoidCallback? onTap, {
    required IconData icon,
    required String description,
  }) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: _line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(icon, size: 24, color: onTap == null ? _muted : _blue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color:
                          onTap == null
                              ? _muted
                              : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: _muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 16, color: _muted),
          ],
        ),
      ),
    ),
  );
}
