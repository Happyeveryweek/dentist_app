import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/settings/widgets/data_settings_widgets.dart';
import '../../providers/settings_provider.dart';
import '../../theme/theme_context_extensions.dart';
import '../../utils/app_paths.dart';
import '../../widgets/brand/brand_tooth_mark.dart';
import '../../widgets/success_toast.dart';
import 'sync_configuration.dart';
import 'sync_protocol.dart';
import 'sync_session_factory.dart';

enum _FirstRunStep { welcome, sqlite, mysql, ready }

/// Fresh-install gate: choose standalone SQLite (default) or MySQL primary.
/// Not used when a profile exists but is broken — that stays on diagnostics.
class FirstRunDatasourcePage extends StatefulWidget {
  const FirstRunDatasourcePage({super.key});

  @override
  State<FirstRunDatasourcePage> createState() => _FirstRunDatasourcePageState();
}

class _FirstRunDatasourcePageState extends State<FirstRunDatasourcePage> {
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
  String _savedMode = 'sqlite';

  late final SyncConfigurationService _service;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    final defaultPath = AppPaths.defaultStandaloneSqlitePath;
    final existing = settings.sqliteDbPath.trim();
    _sqlitePath = TextEditingController(
      text: existing.isNotEmpty ? existing : defaultPath,
    );
    _usingExisting = existing.isNotEmpty && File(existing).existsSync();
    _mysql = [
      TextEditingController(text: settings.mysqlHost.isNotEmpty ? settings.mysqlHost : '127.0.0.1'),
      TextEditingController(text: settings.mysqlPort.isNotEmpty ? settings.mysqlPort : '3306'),
      TextEditingController(text: settings.mysqlDatabase.isNotEmpty ? settings.mysqlDatabase : 'dentist'),
      TextEditingController(text: settings.mysqlUsername.isNotEmpty ? settings.mysqlUsername : 'root'),
      TextEditingController(text: settings.mysqlPassword),
    ];
    _service = SyncConfigurationService(
      store: SyncConfigurationStore(AppPaths.configDirectory),
      readCredential: (_) async =>
          (await SharedPreferences.getInstance()).getString('mysqlPassword') ?? '',
      writeCredential: (_, password) async {
        if (!await (await SharedPreferences.getInstance())
            .setString('mysqlPassword', password)) {
          throw StateError('密码保存失败');
        }
      },
    );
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
    final result = await FilePicker.platform.pickFiles(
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
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final target = _sqlitePath.text.trim();
      final settings = context.read<SettingsProvider>();
      await _service.selectStandaloneAllowCreate(target);
      try {
        await settings.setSqliteDbPath(target);
      } catch (_) {
        // Profile already saved; settings mirror is best-effort before restart.
      }
      if (!mounted) return;
      setState(() {
        _savedMode = 'sqlite';
        _readyTitle = '本机独立 SQLite 已就绪';
        _readyDesc = '下次启动将直接使用该文件，无需再次配置。';
        _readyMeta = [
          '模式 · 本机独立 SQLite',
          '文件 · ${path.basename(target)}',
          '路径 · $target',
        ];
        _step = _FirstRunStep.ready;
      });
      AppToastManager.showSuccess(context, message: '配置已保存，请完整重启应用后生效');
    } catch (error) {
      final reason = error is SyncProtocolException ? error.message : '$error';
      if (mounted) {
        AppToastManager.showError(context, message: '保存失败：$reason');
      }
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
    return SyncMysqlTarget(
      host: host,
      port: port,
      database: database,
      user: user,
      password: _mysql[4].text,
    );
  }

  Future<void> _testMysql() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _testFeedback = '正在测试…';
      _testOk = false;
    });
    try {
      final result = await _service.testMysqlConnection(_mysqlTarget());
      if (!mounted) return;
      setState(() {
        _testFeedback = result;
        _testOk = true;
      });
      AppToastManager.showSuccess(context, message: '连接成功');
    } catch (error) {
      final reason = error is SyncProtocolException ? error.message : '$error';
      if (!mounted) return;
      setState(() {
        _testFeedback = reason;
        _testOk = false;
      });
      AppToastManager.showError(context, message: '连接失败：$reason');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveMysql() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final target = _mysqlTarget();
      final standalone = _sqlitePath.text.trim().isNotEmpty
          ? _sqlitePath.text.trim()
          : AppPaths.defaultStandaloneSqlitePath;
      await _service.selectMysql(
        target: target,
        dataDirectory: AppPaths.dataDirectory,
        standalonePath: standalone,
      );
      if (!mounted) return;
      setState(() {
        _savedMode = 'mysql';
        _readyTitle = 'MySQL 主库配置已保存';
        _readyDesc = '重启后将连接主库，并维护本机专属副本。';
        _readyMeta = [
          '模式 · MySQL 主库',
          '连接 · ${target.host}:${target.port}/${target.database}',
          '账号 · ${target.user}',
        ];
        _step = _FirstRunStep.ready;
      });
      AppToastManager.showSuccess(context, message: '配置已保存，请完整重启应用后生效');
    } catch (error) {
      final reason = error is SyncProtocolException ? error.message : '$error';
      if (mounted) {
        AppToastManager.showError(context, message: '保存失败：$reason');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      backgroundColor: tokens.pageBackground,
      body: Stack(
        children: [
          Row(
            children: [
              _Aside(
                step: _step,
              ),
              Expanded(
                child: ColoredBox(
                  color: tokens.pageBackground,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(36, 40, 36, 48),
                        child: switch (_step) {
                          _FirstRunStep.welcome => _WelcomeStep(
                              choice: _pathChoice,
                              onChanged: (v) => setState(() => _pathChoice = v),
                              onContinue: () => setState(() {
                                _step = _pathChoice == 'mysql'
                                    ? _FirstRunStep.mysql
                                    : _FirstRunStep.sqlite;
                              }),
                            ),
                          _FirstRunStep.sqlite => _SqliteStep(
                              pathController: _sqlitePath,
                              usingExisting: _usingExisting,
                              busy: _busy,
                              onPick: _pickSqlite,
                              onResetDefault: () => setState(() {
                                _sqlitePath.text =
                                    AppPaths.defaultStandaloneSqlitePath;
                                _usingExisting = false;
                              }),
                              onBack: () => setState(
                                  () => _step = _FirstRunStep.welcome),
                              onSave: _saveSqlite,
                            ),
                          _FirstRunStep.mysql => _MysqlStep(
                              controllers: _mysql,
                              showPassword: _showPassword,
                              busy: _busy,
                              feedback: _testFeedback,
                              feedbackOk: _testOk,
                              onTogglePassword: () => setState(
                                  () => _showPassword = !_showPassword),
                              onTest: _testMysql,
                              onBack: () => setState(
                                  () => _step = _FirstRunStep.welcome),
                              onSave: _saveMysql,
                            ),
                          _FirstRunStep.ready => _ReadyStep(
                              title: _readyTitle,
                              description: _readyDesc,
                              meta: _readyMeta,
                              onReselect: () => setState(() {
                                _step = _FirstRunStep.welcome;
                              }),
                              onAck: () {
                                AppToastManager.showSuccess(
                                  context,
                                  message: _savedMode == 'mysql'
                                      ? '请完整关闭后重启以连接主库'
                                      : '请完整关闭后重启以使用独立库',
                                );
                              },
                            ),
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_busy)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ],
      ),
    );
  }
}

class _Aside extends StatelessWidget {
  const _Aside({required this.step});
  final _FirstRunStep step;

  int get _activeIndex => switch (step) {
        _FirstRunStep.welcome => 0,
        _FirstRunStep.sqlite || _FirstRunStep.mysql => 1,
        _FirstRunStep.ready => 2,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    const steps = [
      ('选择数据路径', '单机或联网诊所'),
      ('确认连接信息', '文件位置或主库账号'),
      ('完成并进入', '保存后重启生效'),
    ];
    return Container(
      width: 300,
      padding: const EdgeInsets.fromLTRB(28, 36, 24, 28),
      decoration: BoxDecoration(
        color: tokens.elevatedCardBackground,
        border: Border(right: BorderSide(color: tokens.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandToothMark(size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('欢迎使用',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(
                      '首次启动需确认数据存放方式。可先以本机独立库快速开始，之后仍可在设置中改为 MySQL。',
                      style: TextStyle(
                          fontSize: 12, height: 1.55, color: tokens.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 36),
          for (var i = 0; i < steps.length; i++) ...[
            _StepRow(
              index: i + 1,
              title: steps[i].$1,
              subtitle: steps[i].$2,
              active: i == _activeIndex,
              done: i < _activeIndex,
            ),
            if (i < steps.length - 1) const SizedBox(height: 14),
          ],
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.mutedBackground,
              borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
              border: Border.all(color: tokens.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined,
                    size: 18, color: tokens.primaryAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '不会自动连接旧库或覆盖已有文件。诊断页仅在配置损坏或结构异常时出现，不作为首次引导。',
                    style: TextStyle(
                        fontSize: 11, height: 1.55, color: tokens.textMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.done,
  });
  final int index;
  final String title;
  final String subtitle;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = active || done ? tokens.primaryAccent : tokens.textMuted;
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? tokens.primaryAccent
                : done
                    ? tokens.successContainer
                    : tokens.mutedBackground,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: active || done ? tokens.primaryAccent : tokens.border),
          ),
          child: done && !active
              ? Icon(Icons.check, size: 14, color: tokens.success)
              : Text('$index',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: active ? Colors.white : color)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? tokens.primaryAccent : null)),
              Text(subtitle,
                  style: TextStyle(fontSize: 11, color: tokens.textMuted)),
            ],
          ),
        ),
      ],
    );
  }
}

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({
    required this.choice,
    required this.onChanged,
    required this.onContinue,
  });
  final String choice;
  final ValueChanged<String> onChanged;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('FIRST RUN',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
                color: tokens.primaryAccent)),
        const SizedBox(height: 10),
        const Text('选择数据存放方式',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('大多数单台电脑诊所可直接使用本机独立 SQLite，无需安装或配置 MySQL。',
            style:
                TextStyle(fontSize: 14, height: 1.5, color: tokens.textMuted)),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PathCard(
                selected: choice == 'sqlite',
                icon: Icons.computer_outlined,
                badge: '推荐 · 单机',
                badgeTone: _BadgeTone.recommend,
                title: '本机独立 SQLite',
                body: '数据保存在本机文件中，开箱即用。适合单台电脑、不想维护服务器的诊所。',
                onTap: () => onChanged('sqlite'),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _PathCard(
                selected: choice == 'mysql',
                icon: Icons.lan_outlined,
                badge: '多机 / 联网',
                badgeTone: _BadgeTone.neutral,
                title: '连接 MySQL 主库',
                body: '多台电脑共用同一主库，并生成本机离线副本。需已有可用的 MySQL 服务。',
                onTap: () => onChanged('mysql'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Text('可随时在「设置 · 数据源」中更改',
                style: TextStyle(fontSize: 11, color: tokens.textMuted)),
            const Spacer(),
            FilledButton.icon(
              onPressed: onContinue,
              icon: const Icon(Icons.arrow_forward, size: 16),
              iconAlignment: IconAlignment.end,
              label: const Text('下一步'),
            ),
          ],
        ),
      ],
    );
  }
}

enum _BadgeTone { recommend, neutral, success, info }

class _PathCard extends StatelessWidget {
  const _PathCard({
    required this.selected,
    required this.icon,
    required this.badge,
    required this.badgeTone,
    required this.title,
    required this.body,
    required this.onTap,
  });
  final bool selected;
  final IconData icon;
  final String badge;
  final _BadgeTone badgeTone;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Material(
      color: selected ? tokens.selectedBackground : tokens.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.borderRadius),
        side: BorderSide(
            color: selected ? tokens.primaryAccent : tokens.border, width: selected ? 1.6 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.borderRadius),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: tokens.mutedBackground,
                      borderRadius:
                          BorderRadius.circular(tokens.smallBorderRadius),
                    ),
                    child: Icon(icon, color: tokens.primaryAccent, size: 22),
                  ),
                  const Spacer(),
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: selected ? tokens.primaryAccent : tokens.iconMuted,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _MiniBadge(text: badge, tone: badgeTone),
              const SizedBox(height: 10),
              Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(body,
                  style: TextStyle(
                      fontSize: 12, height: 1.55, color: tokens.textMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({required this.text, required this.tone});
  final String text;
  final _BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (Color bg, Color fg) = switch (tone) {
      _BadgeTone.recommend => (tokens.successContainer, tokens.success),
      _BadgeTone.success => (tokens.successContainer, tokens.success),
      _BadgeTone.info => (tokens.selectedBackground, tokens.primaryAccent),
      _BadgeTone.neutral => (tokens.mutedBackground, tokens.textMuted),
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

class _SqliteStep extends StatelessWidget {
  const _SqliteStep({
    required this.pathController,
    required this.usingExisting,
    required this.busy,
    required this.onPick,
    required this.onResetDefault,
    required this.onBack,
    required this.onSave,
  });
  final TextEditingController pathController;
  final bool usingExisting;
  final bool busy;
  final VoidCallback onPick;
  final VoidCallback onResetDefault;
  final VoidCallback onBack;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fileName = path.basename(pathController.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('STANDALONE SQLITE',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
                color: tokens.primaryAccent)),
        const SizedBox(height: 10),
        const Text('本机独立数据文件',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('默认在应用数据目录创建独立库；也可改用已有的 .db / .sqlite 文件。',
            style:
                TextStyle(fontSize: 14, height: 1.5, color: tokens.textMuted)),
        const SizedBox(height: 24),
        DataSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DataSettingsHeading(
                title: '文件位置',
                subtitle: '此文件独立使用，不参与 MySQL 同步。',
                icon: Icons.insert_drive_file_outlined,
                trailing: _MiniBadge(
                  text: usingExisting ? '已有文件' : '推荐默认',
                  tone: usingExisting ? _BadgeTone.info : _BadgeTone.success,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tokens.mutedBackground,
                  borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
                  border: Border.all(color: tokens.border),
                ),
                child: Row(
                  children: [
                    Icon(Icons.description_outlined,
                        color: tokens.primaryAccent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fileName,
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(pathController.text,
                              style: TextStyle(
                                  fontSize: 11, color: tokens.textMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('实际使用路径', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    child: _BorderedField(
                      controller: pathController,
                      readOnly: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: busy ? null : onPick,
                    icon: const Icon(Icons.folder_open, size: 16),
                    label: const Text('选择已有文件'),
                  ),
                ],
              ),
              if (usingExisting) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: busy ? null : onResetDefault,
                    child: const Text('恢复默认路径'),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const DataSettingsNote(
                  '若保持默认路径且文件不存在，确认后将创建空库并初始化表结构。选择已有文件时不会覆盖或迁移内容。'),
              const SizedBox(height: 18),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: tokens.textMuted),
                  const SizedBox(width: 6),
                  Text('保存后需完整关闭并重新启动',
                      style: TextStyle(fontSize: 11, color: tokens.textMuted)),
                  const Spacer(),
                  TextButton(onPressed: busy ? null : onBack, child: const Text('返回')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: busy ? null : onSave,
                    child: const Text('确认并保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MysqlStep extends StatelessWidget {
  const _MysqlStep({
    required this.controllers,
    required this.showPassword,
    required this.busy,
    required this.feedback,
    required this.feedbackOk,
    required this.onTogglePassword,
    required this.onTest,
    required this.onBack,
    required this.onSave,
  });
  final List<TextEditingController> controllers;
  final bool showPassword;
  final bool busy;
  final String? feedback;
  final bool feedbackOk;
  final VoidCallback onTogglePassword;
  final VoidCallback onTest;
  final VoidCallback onBack;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('MYSQL PRIMARY',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
                color: tokens.primaryAccent)),
        const SizedBox(height: 10),
        const Text('连接 MySQL 主库',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('填写主库连接信息。保存成功后会生成本机专属副本，断网时可继续只读与必要录入。',
            style:
                TextStyle(fontSize: 14, height: 1.5, color: tokens.textMuted)),
        const SizedBox(height: 24),
        DataSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DataSettingsHeading(
                title: '主库连接',
                subtitle: '所有业务模块共用此数据源。',
                icon: Icons.storage_outlined,
                trailing: _MiniBadge(text: '未保存', tone: _BadgeTone.neutral),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _LabeledBox(
                      label: '主机地址',
                      child: _BorderedField(
                        controller: controllers[0],
                        hint: '例如 192.168.1.10',
                        enabled: !busy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _LabeledBox(
                      label: '端口',
                      child: _BorderedField(
                        controller: controllers[1],
                        enabled: !busy,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _LabeledBox(
                      label: '数据库名',
                      child: _BorderedField(
                        controller: controllers[2],
                        hint: 'clinic_db',
                        enabled: !busy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _LabeledBox(
                      label: 'MySQL 连接账号',
                      child: _BorderedField(
                        controller: controllers[3],
                        hint: '用户名',
                        enabled: !busy,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _LabeledBox(
                label: 'MySQL 连接密码',
                child: _BorderedField(
                  controller: controllers[4],
                  enabled: !busy,
                  obscureText: !showPassword,
                  hint: '输入连接密码',
                  suffix: IconButton(
                    tooltip: showPassword ? '隐藏密码' : '显示密码',
                    onPressed: busy ? null : onTogglePassword,
                    icon: Icon(
                      showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      feedback ?? '保存前可先测试连接',
                      style: TextStyle(
                        fontSize: 12,
                        color: feedback == null
                            ? tokens.textMuted
                            : feedbackOk
                                ? tokens.success
                                : tokens.error,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : onTest,
                    icon: const Icon(Icons.link, size: 16),
                    label: const Text('测试连接'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const DataSettingsNote(
                  '应用登录账号与数据库连接账号分开管理。首次快照完成前，离线录入会受限。'),
              const SizedBox(height: 18),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: tokens.textMuted),
                  const SizedBox(width: 6),
                  Text('连接变更在完整重启后生效',
                      style: TextStyle(fontSize: 11, color: tokens.textMuted)),
                  const Spacer(),
                  TextButton(onPressed: busy ? null : onBack, child: const Text('返回')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: busy ? null : onSave,
                    child: const Text('保存配置'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReadyStep extends StatelessWidget {
  const _ReadyStep({
    required this.title,
    required this.description,
    required this.meta,
    required this.onReselect,
    required this.onAck,
  });
  final String title;
  final String description;
  final List<String> meta;
  final VoidCallback onReselect;
  final VoidCallback onAck;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('READY',
            style: TextStyle(
                fontSize: 11,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
                color: tokens.primaryAccent)),
        const SizedBox(height: 10),
        const Text('配置已保存',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('请完整关闭应用后重新启动，新的数据源才会生效。',
            style:
                TextStyle(fontSize: 14, height: 1.5, color: tokens.textMuted)),
        const SizedBox(height: 28),
        DataSettingsCard(
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: tokens.successContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check, color: tokens.success, size: 28),
              ),
              const SizedBox(height: 18),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(description,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13, height: 1.5, color: tokens.textMuted)),
              const SizedBox(height: 20),
              for (final line in meta)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(line,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: tokens.textMuted)),
                ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton(
                      onPressed: onReselect, child: const Text('重新选择')),
                  FilledButton(
                      onPressed: onAck, child: const Text('我知道了，去重启')),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LabeledBox extends StatelessWidget {
  const _LabeledBox({required this.label, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 7),
          child,
        ],
      );
}

/// Outer Container owns the border; TextField uses InputBorder.none.
class _BorderedField extends StatelessWidget {
  const _BorderedField({
    required this.controller,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.hint,
    this.suffix,
    this.keyboardType,
    this.inputFormatters,
  });
  final TextEditingController controller;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final String? hint;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(tokens.smallBorderRadius),
        border: Border.all(color: tokens.border),
      ),
      child: TextField(
        controller: controller,
        enabled: enabled,
        readOnly: readOnly,
        obscureText: obscureText,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: TextStyle(color: tokens.textMuted, fontSize: 13),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          suffixIcon: suffix,
          suffixIconConstraints:
              const BoxConstraints(minHeight: 40, minWidth: 40),
        ),
      ),
    );
  }
}
