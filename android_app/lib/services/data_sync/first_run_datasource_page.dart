import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;

import '../../models/database_config.dart';
import '../../utils/app_paths.dart';
import '../../utils/toast_util.dart';
import 'sync_configuration.dart';
import 'sync_credentials.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';

enum _FirstRunStep { welcome, sqlite, mysql, ready }

/// Fresh-install gate: choose standalone SQLite (default) or MySQL primary.
/// Broken profiles stay on [DatabaseDiagnosticsPage].
class FirstRunDatasourcePage extends StatefulWidget {
  const FirstRunDatasourcePage({super.key});

  @override
  State<FirstRunDatasourcePage> createState() => _FirstRunDatasourcePageState();
}

class _FirstRunDatasourcePageState extends State<FirstRunDatasourcePage> {
  static const _page = Color(0xFFF3EFF5);
  static const _card = Color(0xFFFEFDFE);
  static const _muted = Color(0xFFF6F0F6);
  static const _border = Color(0xFFE9DFEA);
  static const _primary = Color(0xFF9A78A8);
  static const _primaryStrong = Color(0xFF795587);
  static const _text = Color(0xFF302A35);
  static const _textMuted = Color(0xFF7D7185);
  static const _success = Color(0xFF258260);
  static const _successBg = Color(0xFFEAF7F1);
  static const _warning = Color(0xFF8F6215);
  static const _warningBg = Color(0xFFFFF4E0);
  static const _choiceBg = Color(0xFFF8F3FA);
  static const _footerBg = Color(0xFFFCFAFC);

  _FirstRunStep _step = _FirstRunStep.welcome;
  String _pathChoice = 'sqlite';
  late final TextEditingController _sqlitePath;
  late final List<TextEditingController> _mysql;
  bool _showPassword = false;
  bool _busy = false;
  bool _usingExisting = false;
  String? _testFeedback;
  bool _testOk = false;
  String _readyTitle = '';
  String _readyDesc = '';
  List<String> _readyMeta = const [];
  String _defaultSqlitePath = '';
  SyncConfigurationService? _service;
  bool _readyInit = false;

  @override
  void initState() {
    super.initState();
    _sqlitePath = TextEditingController();
    _mysql = List.generate(5, (_) => TextEditingController());
    _mysql[1].text = '3306';
    _mysql[2].text = 'dentist';
    _mysql[3].text = 'root';
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final configDir = await AppPaths.configDirectory;
    final defaultPath = await AppPaths.defaultStandaloneSqlitePath;
    final legacy = await DatabaseConfig.loadConfig();
    final existing = legacy.sqlite.path.trim();
    _service = SyncConfigurationService(
      store: SyncConfigurationStore(configDir),
      readCredential: readMysqlSyncCredential,
      writeCredential: (reference, password) async {
        const storage = FlutterSecureStorage();
        await storage.write(key: reference, value: password);
      },
    );
    if (!mounted) return;
    setState(() {
      _defaultSqlitePath = defaultPath;
      _sqlitePath.text =
          existing.isNotEmpty ? existing : defaultPath;
      _usingExisting = existing.isNotEmpty && File(existing).existsSync();
      if (legacy.mysql.host.trim().isNotEmpty) {
        _mysql[0].text = legacy.mysql.host.trim();
      }
      if (legacy.mysql.port.trim().isNotEmpty) {
        _mysql[1].text = legacy.mysql.port.trim();
      }
      if (legacy.mysql.database.trim().isNotEmpty) {
        _mysql[2].text = legacy.mysql.database.trim();
      }
      if (legacy.mysql.username.trim().isNotEmpty) {
        _mysql[3].text = legacy.mysql.username.trim();
      }
      _readyInit = true;
    });
  }

  @override
  void dispose() {
    _sqlitePath.dispose();
    for (final c in _mysql) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickSqlite() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: '选择已有独立 SQLite',
      type: FileType.custom,
      allowedExtensions: const ['db', 'sqlite', 'sqlite3'],
    );
    final file = result?.files.single.path;
    if (file == null || file.isEmpty) return;
    setState(() {
      _sqlitePath.text = file;
      _usingExisting = true;
    });
  }

  Future<void> _saveSqlite() async {
    if (_busy || !_readyInit) return;
    setState(() => _busy = true);
    try {
      final target = _sqlitePath.text.trim().isNotEmpty
          ? _sqlitePath.text.trim()
          : _defaultSqlitePath;
      if (_usingExisting) {
        await _service!.selectStandalone(target);
      } else {
        await _service!.selectStandaloneAllowCreate(target);
      }
      if (!mounted) return;
      setState(() {
        _readyTitle = '本机独立 SQLite 已就绪';
        _readyDesc = '下次启动将直接使用该文件，无需再次配置。请完整关闭应用后重新打开。';
        _readyMeta = [
          '模式 · 本机独立 SQLite',
          '方式 · ${_usingExisting ? '选用已有文件' : '应用私有目录创建'}',
          '文件 · ${path.basename(target)}',
        ];
        _step = _FirstRunStep.ready;
      });
      ToastUtil.showSuccess(context, '配置已保存，请完整重启应用后生效');
    } catch (error) {
      final reason = error is SyncProtocolException ? error.message : '$error';
      if (mounted) ToastUtil.showError(context, '保存失败：$reason');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  SyncMysqlTarget _mysqlTarget() {
    final port = int.tryParse(_mysql[1].text.trim());
    if (port == null || port < 1 || port > 65535) {
      throw SyncProtocolException('validation', '端口无效');
    }
    final host = _mysql[0].text.trim();
    final database = _mysql[2].text.trim();
    final user = _mysql[3].text.trim();
    if (host.isEmpty || database.isEmpty || user.isEmpty) {
      throw SyncProtocolException('validation', '请完整填写主库连接信息');
    }
    if (host == 'localhost' || host == '127.0.0.1') {
      throw SyncProtocolException(
        'validation',
        '手机上的 localhost 不会连到诊所电脑，请填写局域网 IP',
      );
    }
    return SyncMysqlTarget(
      host: host,
      port: port,
      database: database,
      user: user,
      password: _mysql[4].text,
    );
  }

  Future<void> _testMysql() async {
    if (_busy || !_readyInit) return;
    setState(() {
      _busy = true;
      _testFeedback = '正在测试…';
      _testOk = false;
    });
    try {
      final result = await _service!.testMysqlConnection(_mysqlTarget());
      if (!mounted) return;
      setState(() {
        _testFeedback = result;
        _testOk = true;
      });
      ToastUtil.showSuccess(context, '连接成功');
    } catch (error) {
      final reason = error is SyncProtocolException ? error.message : '$error';
      if (!mounted) return;
      setState(() {
        _testFeedback = reason;
        _testOk = false;
      });
      ToastUtil.showError(context, '连接失败：$reason');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveMysql() async {
    if (_busy || !_readyInit) return;
    setState(() => _busy = true);
    try {
      final target = _mysqlTarget();
      final standalone = _sqlitePath.text.trim().isNotEmpty
          ? _sqlitePath.text.trim()
          : _defaultSqlitePath;
      await _service!.selectMysql(
        target: target,
        dataDirectory: await AppPaths.appDataPath,
        standalonePath: standalone,
      );
      if (!mounted) return;
      setState(() {
        _readyTitle = 'MySQL 主库配置已保存';
        _readyDesc = '下次启动将连接主库并初始化本机副本。请完整关闭应用后重新打开。';
        _readyMeta = [
          '模式 · MySQL 主库',
          '主机 · ${target.host}:${target.port}',
          '库名 · ${target.database}',
        ];
        _step = _FirstRunStep.ready;
      });
      ToastUtil.showSuccess(context, '配置已保存，请完整重启应用后生效');
    } catch (error) {
      final reason = error is SyncProtocolException ? error.message : '$error';
      if (mounted) ToastUtil.showError(context, '保存失败：$reason');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int get _stepIndex => switch (_step) {
        _FirstRunStep.welcome => 1,
        _FirstRunStep.sqlite || _FirstRunStep.mysql => 2,
        _FirstRunStep.ready => 3,
      };

  String get _stepCaption => switch (_step) {
        _FirstRunStep.welcome => '步骤 1 / 3 · 选择数据路径',
        _FirstRunStep.sqlite => '步骤 2 / 3 · 确认本机独立库',
        _FirstRunStep.mysql => '步骤 2 / 3 · 填写主库连接',
        _FirstRunStep.ready => '步骤 3 / 3 · 完成并重启',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: !_readyInit
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: switch (_step) {
                        _FirstRunStep.welcome => _buildWelcome(),
                        _FirstRunStep.sqlite => _buildSqlite(),
                        _FirstRunStep.mysql => _buildMysql(),
                        _FirstRunStep.ready => _buildReady(),
                      },
                    ),
            ),
            if (_step != _FirstRunStep.ready) _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFEEE6F0), Color(0xFFF9EAFA), Color(0xFFE9F4FF)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.medical_services_outlined,
                    color: _primaryStrong),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '欢迎使用牙科管理系统',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _text,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '首次启动需确认数据存放方式',
                      style: TextStyle(fontSize: 12, color: _textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: List.generate(3, (i) {
              final on = i < _stepIndex;
              return Container(
                margin: EdgeInsets.only(right: i == 2 ? 0 : 6),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: on ? _primary : _border,
                  shape: BoxShape.circle,
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Text(
            _stepCaption,
            style: const TextStyle(fontSize: 12, color: _textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildWelcome() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('FIRST RUN',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
                color: _primary)),
        const SizedBox(height: 6),
        const Text('选择数据存放方式',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: _text)),
        const SizedBox(height: 8),
        const Text(
          '单台手机或平板可直接使用本机独立库，无需 MySQL。多机共用诊所主库时再连接。',
          style: TextStyle(fontSize: 13, height: 1.55, color: _textMuted),
        ),
        const SizedBox(height: 16),
        _pathCard(
          value: 'sqlite',
          icon: Icons.phone_android,
          badge: '推荐 · 单机',
          badgeTone: _BadgeTone.recommend,
          title: '本机独立 SQLite',
          body: '在应用私有目录创建独立库，一键开始。适合单台设备、不想维护服务器。',
        ),
        const SizedBox(height: 10),
        _pathCard(
          value: 'mysql',
          icon: Icons.lan_outlined,
          badge: '多机 / 联网',
          badgeTone: _BadgeTone.neutral,
          title: '连接 MySQL 主库',
          body: '连到诊所 Windows 电脑上的主库，并生成本机离线副本。需同一局域网。',
        ),
      ],
    );
  }

  Widget _pathCard({
    required String value,
    required IconData icon,
    required String badge,
    required _BadgeTone badgeTone,
    required String title,
    required String body,
  }) {
    final selected = _pathChoice == value;
    return Material(
      color: selected ? _choiceBg : _card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _pathChoice = value),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? _primary : _border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? _primary : _border,
                    width: 2,
                  ),
                  color: selected ? _primary : Colors.transparent,
                ),
                child: selected
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: _muted,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(icon, size: 18, color: _primaryStrong),
                        ),
                        const SizedBox(width: 8),
                        _MiniBadge(badge, badgeTone),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(title,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: _text)),
                    const SizedBox(height: 4),
                    Text(body,
                        style: const TextStyle(
                            fontSize: 12, height: 1.5, color: _textMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSqlite() {
    final displayPath =
        _sqlitePath.text.trim().isNotEmpty ? _sqlitePath.text.trim() : _defaultSqlitePath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('STANDALONE SQLITE',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
                color: _primary)),
        const SizedBox(height: 6),
        const Text('本机独立数据文件',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: _text)),
        const SizedBox(height: 8),
        const Text(
          '将在应用私有目录创建独立库并初始化表结构。卸载应用前请自行备份。',
          style: TextStyle(fontSize: 13, height: 1.55, color: _textMuted),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('默认存放位置',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: _text)),
                        SizedBox(height: 2),
                        Text('此文件独立使用，不参与 MySQL 同步。',
                            style:
                                TextStyle(fontSize: 12, color: _textMuted)),
                      ],
                    ),
                  ),
                  _MiniBadge('一键创建', _BadgeTone.success),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _muted,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.insert_drive_file_outlined,
                          size: 18, color: _primaryStrong),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            path.basename(displayPath),
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, color: _text),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            displayPath,
                            style: const TextStyle(
                              fontSize: 11,
                              color: _textMuted,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _quietNote(
                '确认后若文件不存在，将创建空库并写入基础表结构。不会覆盖已有业务库。',
              ),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 4),
                  title: const Text('高级：改用已有文件',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _text)),
                  children: [
                    _borderedField(
                      label: '已有独立库路径',
                      child: TextField(
                        controller: _sqlitePath,
                        readOnly: true,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          hintText: '未选择 · 将使用上方默认路径',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _pickSqlite,
                        icon: const Icon(Icons.folder_open, size: 18),
                        label: const Text('选择已有 .db / .sqlite'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _quietNote(
                      '选用已有文件时不会创建或迁移。文件需可识别为独立业务库（含 users、patients），且不能是 MySQL 副本缓存。',
                      warning: true,
                    ),
                    if (_usingExisting)
                      TextButton(
                        onPressed: () => setState(() {
                          _sqlitePath.text = _defaultSqlitePath;
                          _usingExisting = false;
                        }),
                        child: const Text('恢复默认路径'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMysql() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('MYSQL PRIMARY',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
                color: _primary)),
        const SizedBox(height: 6),
        const Text('连接诊所 MySQL 主库',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: _text)),
        const SizedBox(height: 8),
        const Text(
          '请填写诊所 Windows 电脑的局域网 IP。手机上的 localhost / 127.0.0.1 不会连到那台电脑。',
          style: TextStyle(fontSize: 13, height: 1.55, color: _textMuted),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Column(
            children: [
              _borderedField(
                label: '主机（局域网 IP）',
                child: TextField(
                  controller: _mysql[0],
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    hintText: '例如 192.168.1.20',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _borderedField(
                      label: '端口',
                      child: TextField(
                        controller: _mysql[1],
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _borderedField(
                      label: '库名',
                      child: TextField(
                        controller: _mysql[2],
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _borderedField(
                label: '用户名',
                child: TextField(
                  controller: _mysql[3],
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _borderedField(
                label: '密码',
                child: TextField(
                  controller: _mysql[4],
                  obscureText: !_showPassword,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _quietNote(
                '保存后本机会维护离线副本。连接变更需完整重启后生效。',
              ),
              if (_testFeedback != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _testOk ? _successBg : _warningBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _testFeedback!,
                    style: TextStyle(
                      fontSize: 12,
                      color: _testOk ? _success : _warning,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _busy ? null : _testMysql,
                  child: const Text('测试连接'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReady() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('READY',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
                color: _primary)),
        const SizedBox(height: 6),
        Text(_readyTitle,
            style: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: _text)),
        const SizedBox(height: 8),
        Text(_readyDesc,
            style:
                const TextStyle(fontSize: 13, height: 1.55, color: _textMuted)),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in _readyMeta) ...[
                Text(line,
                    style: const TextStyle(
                        fontSize: 13, height: 1.6, color: _text)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _quietNote('请从最近任务中划掉本应用，再重新打开进入登录。热重载不会重新加载数据源配置。'),
      ],
    );
  }

  Widget _buildFooter() {
    final isWelcome = _step == _FirstRunStep.welcome;
    String primaryLabel;
    VoidCallback? onPrimary;
    if (isWelcome) {
      primaryLabel = '下一步';
      onPrimary = () => setState(() {
            _step = _pathChoice == 'mysql'
                ? _FirstRunStep.mysql
                : _FirstRunStep.sqlite;
          });
    } else if (_step == _FirstRunStep.sqlite) {
      primaryLabel = _usingExisting ? '确认并保存' : '创建并使用';
      onPrimary = _busy ? null : _saveSqlite;
    } else {
      primaryLabel = '保存配置';
      onPrimary = _busy ? null : _saveMysql;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: _footerBg,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isWelcome ? '可随时在「设置 · 数据源」中更改' : '保存后需完整重启',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: _textMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!isWelcome)
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _step = _FirstRunStep.welcome),
                    child: const Text('返回'),
                  ),
                ),
              if (!isWelcome) const SizedBox(width: 10),
              Expanded(
                flex: isWelcome ? 1 : 2,
                child: FilledButton(
                  onPressed: onPrimary,
                  style: FilledButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(primaryLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _borderedField({required String label, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: _textMuted)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFFBF9FC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _border),
          ),
          child: child,
        ),
      ],
    );
  }

  Widget _quietNote(String text, {bool warning = false}) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: warning ? _warningBg : _muted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warning ? Icons.warning_amber_rounded : Icons.info_outline,
            size: 16,
            color: warning ? _warning : _primaryStrong,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: warning ? _warning : _textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _BadgeTone { recommend, neutral, success }

class _MiniBadge extends StatelessWidget {
  const _MiniBadge(this.text, this.tone);
  final String text;
  final _BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      _BadgeTone.recommend => (const Color(0xFFF8F3FA), const Color(0xFF795587)),
      _BadgeTone.neutral => (const Color(0xFFF0E8F1), const Color(0xFF7D7185)),
      _BadgeTone.success => (const Color(0xFFEAF7F1), const Color(0xFF258260)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
    );
  }
}
