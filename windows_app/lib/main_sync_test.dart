import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'features/appointments/widgets/appointment_form_dialog.dart';
import 'features/patients/widgets/patient_form_dialog.dart';
import 'features/users/services/password_service.dart';
import 'models/appointment.dart';
import 'models/patient.dart';
import 'models/user.dart';
import 'providers/appointment_provider.dart';
import 'providers/patient_provider.dart';
import 'providers/user_provider.dart';
import 'providers/financial_provider.dart';
import 'providers/purchase_provider.dart';
import 'providers/material_provider.dart';
import 'providers/medical_record_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/database_provider.dart';
import 'providers/app_state.dart';
import 'screens/patients_screen.dart';
import 'screens/financial_management_screen.dart';
import 'screens/purchase_records_screen.dart';
import 'screens/materials_screen.dart';
import 'screens/medical_management_screen.dart';
import 'screens/users_screen.dart';
import 'screens/medical_template_management_screen.dart';
import 'services/data_sync/isolated_sync_test_environment.dart';
import 'services/data_sync/patient_sync_session.dart';
import 'services/data_sync/sync_protocol.dart';
import 'services/data_sync/sync_runtime.dart';
import 'theme/app_theme.dart';
import 'utils/app_paths.dart';

/// Run explicitly with flutter run -d windows -t lib/main_sync_test.dart.
/// No normal main, SettingsProvider, SharedPreferences writes or old DB startup.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  runApp(MaterialApp(theme: AppTheme.lightTheme, home: const SyncTestApp()));
}

class SyncTestApp extends StatefulWidget {
  const SyncTestApp(
      {super.key, this.openSession = IsolatedSyncTestEnvironment.open});
  final Future<PatientSyncSession> Function() openSession;
  @override
  State<SyncTestApp> createState() => _TestAppState();
}

class _TestAppState extends State<SyncTestApp> with WidgetsBindingObserver {
  final _password = TextEditingController();
  final _users = UserProvider();
  late final PatientProvider _patients = PatientProvider()
    ..setUserProvider(_users);
  late final AppointmentProvider _appointments =
      AppointmentProvider(patientProvider: _patients, userProvider: _users);
  late final FinancialProvider _financial = FinancialProvider()
    ..setPatientProvider(_patients)
    ..setUserProvider(_users);
  late final PurchaseProvider _purchases = PurchaseProvider()
    ..setUserProvider(_users);
  final _materials = MaterialProvider();
  late final MedicalRecordProvider _medical =
      MedicalRecordProvider(userProvider: _users);
  // Read-only presentation dependencies: never initialize the legacy databases
  // or load/save the normal settings from this isolated entry point.
  final _settings = SettingsProvider();
  final _database = DatabaseProvider();
  final _appState = AppState();
  PatientSyncSession? _session;
  bool _busy = true;
  bool _loggedIn = false;
  bool _firstPassword = false;
  String _message = '正在打开独立测试环境';
  List<Patient> _patientRows = [];
  List<Appointment> _appointmentRows = [];
  int _pending = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _loggedIn) _session?.probe();
  }

  Future<void> _open() async {
    try {
      final session = await widget.openSession();
      _session = session;
      final blocked = await session.cache
          .query('app_local_outbox', where: "status = 'blocked'", limit: 1);
      if (!session.offline &&
          (await session.pendingTasks()).isEmpty &&
          blocked.isEmpty) {
        await SyncRuntime.instance.enqueue(session.converge);
      }
      final user = await _cachedUser(session);
      if (!mounted) {
        await SyncRuntime.instance.releaseSession();
        return;
      }
      _session = session;
      _firstPassword =
          user.password == IsolatedSyncTestEnvironment.bootstrapMarker;
      _message = _firstPassword ? '首次使用：设置独立测试账号密码（至少 8 位）' : '使用独立测试账号登录';
    } catch (error) {
      _message = _safeMessage(error);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<User> _cachedUser(PatientSyncSession session) async {
    final rows = await session.cache.query('users',
        where: 'id = ? AND username = ? AND role = ?',
        whereArgs: [
          session.actorUserId,
          IsolatedSyncTestEnvironment.username,
          'admin'
        ]);
    if (rows.length != 1) throw StateError('测试缓存缺少指定账号，已拒绝登录');
    return User.fromMap(rows.single);
  }

  String _safeMessage(Object error) => error is SyncProtocolException
      ? error.message
      : '操作失败，测试数据已保留；请检查测试库连接、结构及账号。';

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (error) {
      _message = _safeMessage(error);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _login() => _run(() async {
        final session = _session;
        if (session == null) return;
        final password = _password.text;
        final user = await _cachedUser(session);
        if (_firstPassword) {
          if (password.length < 8 || session.offline) {
            _message = '首次设置要求在线且密码至少 8 位';
            return;
          }
          // One-time bootstrap is confined to the synthetic account and test UUID.
          // Execute through the same versioned protocol so every cache sees the hash.
          await SyncRuntime.instance.enqueue(() async {
            final baseline = await session.cache.query('app_local_row_state',
                where: 'table_name = ? AND record_id = ?',
                whereArgs: ['users', session.actorUserId]);
            if (baseline.length != 1) throw StateError('测试账号缺少版本基准');
            final root = 'server:users:${session.actorUserId}';
            final fresh = await session.store.readCommitted(
                (tx) => tx.readRow('users', session.actorUserId));
            if (fresh?['username'] != IsolatedSyncTestEnvironment.username ||
                fresh?['password'] !=
                    IsolatedSyncTestEnvironment.bootstrapMarker) {
              throw StateError('测试账号已设置密码，请重新启动后登录');
            }
            await session.executor.execute(SyncCommand(
              protocolVersion: protocolVersion,
              databaseUuid: session.databaseUuid,
              deviceId: session.deviceId,
              operationId: newSyncHexId(),
              actorUserId: session.actorUserId,
              commandType: CommandType.userSave,
              payload: SyncPayload(
                  schemaVersion: schemaVersion,
                  rootRef: root,
                  mutationKind: MutationKind.update,
                  fields: {
                    'password': PasswordService().hashPassword(password)
                  },
                  children: const {},
                  expectedRows: {
                    root: ExpectedVersion.server(
                        baseline.single['revision'] as int)
                  },
                  expectedMembers: const [],
                  blobRefs: const [],
                  dependencies: const []),
            ));
            await session.converge();
          });
          _firstPassword = false;
        } else if (!PasswordService()
            .verifyPassword(password, user.password)
            .isValid) {
          _message = '测试账号密码错误';
          return;
        }
        final authenticated = await _cachedUser(session);
        _users.setCurrentUser(authenticated);
        _patients.setCurrentUser(authenticated);
        final result =
            await session.recoverAfterAuthentication(session.actorUserId);
        _password.clear();
        _loggedIn = true;
        _message = result.message;
        await _refresh();
        // PatientProvider uses its own callback; observe it without replacing it.
        _patients.addListener(_stateChanged);
      });

  bool _refreshScheduled = false;
  void _stateChanged() {
    if (!mounted || _busy || _refreshScheduled) return;
    _refreshScheduled = true;
    scheduleMicrotask(() async {
      try {
        if (mounted) await _run(_refresh);
      } finally {
        _refreshScheduled = false;
      }
    });
  }

  Future<void> _refresh() async {
    _patientRows = await _patients.getAllPatients();
    _appointmentRows =
        await _appointments.getAllAppointments(forceRefresh: true);
    _pending = (await _session?.pendingTasks())?.length ?? 0;
    if (mounted) setState(() {});
  }

  Future<void> _editPatient([Patient? patient]) async {
    await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _providers(PatientFormDialog(patient: patient, onSave: (_) {})));
    await _run(_refresh);
  }

  Future<void> _editAppointment([Appointment? appointment]) async {
    final result = await showDialog<Appointment>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _providers(AppointmentFormDialog(
            initialDate: DateTime.now(),
            appointment: appointment,
            onSave: (value) async {
              if (appointment == null) {
                await _appointments.addAppointment(value);
              } else {
                await _appointments.updateAppointment(value);
              }
              _message = appointment == null ? '预约已添加' : '预约已更新';
            })));
    if (result == null) return;
    await _run(_refresh);
  }

  Future<void> _confirmDelete(
      String label, Future<void> Function() remove) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('删除测试$label？'),
              content: const Text('仅影响 dental_clinic_test 及其缓存。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('取消')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('删除'))
              ],
            ));
    if (confirmed == true) {
      await _run(() async {
        await remove();
        await _refresh();
      });
    }
  }

  Widget _providers(Widget child) => MultiProvider(providers: [
        ChangeNotifierProvider<UserProvider>.value(value: _users),
        ChangeNotifierProvider<PatientProvider>.value(value: _patients),
        ChangeNotifierProvider<AppointmentProvider>.value(value: _appointments),
        ChangeNotifierProvider<FinancialProvider>.value(value: _financial),
        ChangeNotifierProvider<PurchaseProvider>.value(value: _purchases),
        ChangeNotifierProvider<MaterialProvider>.value(value: _materials),
        ChangeNotifierProvider<MedicalRecordProvider>.value(value: _medical),
        ChangeNotifierProvider<SettingsProvider>.value(value: _settings),
        ChangeNotifierProvider<DatabaseProvider>.value(value: _database),
        ChangeNotifierProvider<AppState>.value(value: _appState),
      ], child: child);

  Future<void> _openModule(String title, Widget screen) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (routeContext) => _providers(Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                        title: Text('$title · dental_clinic_test'),
                        leading: BackButton(
                            onPressed: () => Navigator.of(routeContext).pop())),
                    body: Column(children: [
                      AnimatedBuilder(
                          animation: _patients,
                          builder: (context, _) {
                            final session = _session;
                            final notice = session?.blockedMessage ??
                                session?.degradedNotice;
                            if (notice == null) return const SizedBox.shrink();
                            return Material(
                                color: Theme.of(context)
                                    .colorScheme
                                    .errorContainer,
                                child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(notice)));
                          }),
                      Expanded(child: screen),
                    ]),
                  ),
                )))));
    await _run(_refresh);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _patients.removeListener(_stateChanged);
    _password.dispose();
    unawaited(SyncRuntime.instance.releaseSession());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final notice = session?.blockedMessage ?? session?.degradedNotice;
    return Scaffold(
      appBar: AppBar(title: const Text('全业务同步测试 · dental_clinic_test')),
      body: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        Padding(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
                '${notice ?? _message}\n${session == null ? '' : '当前：${session.offline ? '专属 SQLite 副本（离线修改自动排队）' : 'MySQL 主库'}；待回传：$_pending；自动重连：${session.reconnectSeconds} 秒'}')),
        if (!_loggedIn)
          Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Text('账号：sync-test-admin；此入口不使用日常登录配置'),
                TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: '独立测试密码')),
                ElevatedButton(
                    onPressed: _busy || session == null ? null : _login,
                    child: Text(_firstPassword ? '设置测试密码并登录' : '登录测试环境')),
              ]))
        else ...[
          Wrap(spacing: 12, children: [
            for (final module in <(String, Widget)>[
              ('患者详情与图片病历', const PatientsScreen()),
              ('财务', const FinancialManagementScreen()),
              ('采购', const PurchaseRecordsScreen()),
              ('材料', const MaterialsScreen()),
              ('病历模板', const MedicalManagementScreen()),
              ('治疗方案与医嘱', const MedicalTemplateManagementScreen()),
              ('用户', const UsersScreen()),
            ])
              OutlinedButton(
                  onPressed:
                      _busy ? null : () => _openModule(module.$1, module.$2),
                  child: Text(module.$1)),
            ElevatedButton(
                onPressed: _busy ? null : () => _editPatient(),
                child: const Text('添加患者（可同时预约）')),
            ElevatedButton(
                onPressed: _busy ? null : () => _editAppointment(),
                child: const Text('添加预约')),
            OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                          final result = await session?.synchronize();
                          _message = result?.message ?? '会话未绑定';
                          await _refresh();
                        }),
                child: const Text('立即重连并同步')),
            OutlinedButton(
                onPressed: _busy ? null : () => _run(_refresh),
                child: const Text('刷新缓存列表')),
          ]),
          Padding(
              padding: const EdgeInsets.all(8),
              child: SelectableText(
                  '隔离数据目录：${AppPaths.dataDirectory}\n负 ID 为待回传；同步后患者、预约及外键改为 MySQL 正式 ID。')),
          Expanded(
              child: Row(children: [
            Expanded(
                child: ListView(children: [
              const ListTile(title: Text('患者')),
              for (final patient in _patientRows)
                ListTile(
                    title: Text('${patient.name} · ID ${patient.id}'),
                    subtitle: Text('病历号：${patient.medicalRecordNumber ?? ''}'),
                    onTap: _busy ? null : () => _editPatient(patient),
                    trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _busy
                            ? null
                            : () => _confirmDelete('患者及关联预约', () async {
                                  final id = patient.id;
                                  if (id != null) {
                                    await _patients.deletePatient(id);
                                  }
                                }))),
            ])),
            Expanded(
                child: ListView(children: [
              const ListTile(title: Text('预约')),
              for (final appointment in _appointmentRows)
                ListTile(
                    title: Text(
                        'ID ${appointment.id} → 患者 ${appointment.patientId}'),
                    subtitle: Text(
                        '${appointment.appointmentDate} · ${appointment.status}'),
                    onTap: _busy ? null : () => _editAppointment(appointment),
                    trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _busy
                            ? null
                            : () => _confirmDelete('预约', () async {
                                  final id = appointment.id;
                                  if (id != null) {
                                    await _appointments.deleteAppointment(id);
                                  }
                                }))),
            ])),
          ])),
        ],
      ]),
    );
  }
}
