import 'dart:async';

import 'command_applier.dart';
import 'data_source_coordinator.dart';
import 'mysql_command_executor.dart';
import 'patient_sync_session.dart';
import 'primary_store.dart';
import 'sync_protocol.dart';
import 'sync_table_registry.dart';

class SyncRunResult {
  SyncRunResult({required this.ok, required this.message, this.pulled = 0});

  final bool ok;
  final String message;
  final int pulled;
}

/// 两端设置按钮和业务写入共用的运行时入口。
class SyncRuntime {
  SyncRuntime._();

  static final instance = SyncRuntime._();

  final DataSourceCoordinator coordinator = DataSourceCoordinator();
  SyncSession? session;
  final _listeners = <void Function()>{};
  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);
  void _notify() {
    for (final listener in _listeners.toList()) {
      listener();
    }
  }

  void notifyStatusChanged() => _notify();

  bool requiresConfiguredSession = false;
  bool configurationRequiresRestart = false;

  /// 无会话可能只是正在初始化或等待首次配置，只有已确认失败才展示故障。
  String? sessionInitializationError;

  void beginSessionInitialization() {
    sessionInitializationError = null;
    _notify();
  }

  void failSessionInitialization() {
    sessionInitializationError = '所选数据源初始化失败，请检查连接或数据源配置。';
    _notify();
  }

  String lastMessage = '同步协议尚未绑定数据库会话';
  Future<void> _queue = Future<void>.value();

  /// 手动同步、定时探测、前台恢复和业务写入共用这一条队列。
  Future<T> enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> onForeground() {
    session?.probe();
    return _queue;
  }

  /// 在线时的自动增量同步周期（含删除）。
  static const autoSyncInterval = Duration(seconds: 60);
  Timer? _autoSyncTimer;
  bool get autoSyncRunning => _autoSyncTimer != null;

  /// 由应用入口启动；离线时交给重连探测（尊重用户选的重连周期），
  /// probe 自带在途保护并走同一条队列，不会与手动同步、业务写入并发。
  void startAutoSync([Duration interval = autoSyncInterval]) {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(interval, (_) => autoSyncTick());
  }

  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  void autoSyncTick() {
    final current = session;
    if (current == null) return;
    if (current is PatientSyncSession && current.offline) return;
    current.probe();
  }

  bool get ownsWrites => coordinator.ownsBusinessWrites && session != null;

  void attachSession(SyncSession value) {
    session = value;
    coordinator.activateForIsolatedTest(databaseUuid: value.databaseUuid);
    coordinator.reconnectProbe = value.probe;
  }

  void detach() {
    session = null;
    coordinator.protocolActivated = false;
    coordinator.confirmSwitch = false;
    coordinator.state = SyncRuntimeState.needsConfiguration;
  }

  /// 绑定正式会话。不激活全局切换，其他模块仍走原路径。
  void bindSession(SyncSession value) {
    session = value;
    sessionInitializationError = null;
    coordinator.reconnectProbe = value.probe;
    lastMessage = '同步会话已绑定';
    _notify();
  }

  Future<void> releaseSession() async {
    final current = session;
    session = null;
    coordinator.stopReconnect();
    lastMessage = '同步会话已释放';
    _notify();
    if (current != null) await enqueue(current.close);
  }

  Future<SyncRunResult> synchronize() async {
    final current = session;
    if (current == null) {
      lastMessage = '同步协议尚未绑定数据库会话，已拒绝整表覆盖';
      return SyncRunResult(ok: false, message: lastMessage);
    }
    try {
      final result = await current.synchronize();
      lastMessage = result.message;
      return result;
    } on SyncProtocolException catch (error) {
      lastMessage = error.message;
      return SyncRunResult(ok: false, message: error.message);
    }
  }
}

abstract class SyncSession {
  String get databaseUuid;

  Future<SyncRunResult> synchronize();

  Future<int> savePatient(Map<String, Object?> fields);

  void probe();

  Future<void> close() async {}
}

class ExecutorSyncSession implements SyncSession {
  ExecutorSyncSession({
    required this.store,
    required this.databaseUuid,
    this.deviceId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    this.actorUserId = 1,
  }) : executor = MysqlCommandExecutor(
         store: store,
         applier: CommandApplier(SyncTableRegistry.instance),
         databaseUuid: databaseUuid,
       );

  final PrimaryStore store;
  @override
  final String databaseUuid;
  final String deviceId;
  final int actorUserId;
  final MysqlCommandExecutor executor;
  int _sequence = 0;

  @override
  Future<int> savePatient(Map<String, Object?> fields) async {
    final operationId = _operationId();
    final rootRef = 'local:$deviceId:patients:-${_sequence + 1}';
    final command = SyncCommand(
      protocolVersion: 1,
      databaseUuid: databaseUuid,
      deviceId: deviceId,
      operationId: operationId,
      actorUserId: actorUserId,
      commandType: CommandType.patientSave,
      payload: SyncPayload(
        schemaVersion: 1,
        rootRef: rootRef,
        mutationKind: MutationKind.create,
        fields: fields,
        children: const {},
        expectedRows: const {},
        expectedMembers: const [],
        blobRefs: const [],
        dependencies: const [],
      ),
    );
    final receipt = await executor.execute(command);
    if (receipt.outcome != 'committed' || receipt.changedRows.isEmpty) {
      throw SyncProtocolException('protocol_error', '患者没有提交成功');
    }
    return receipt.changedRows.first.recordId;
  }

  @override
  Future<SyncRunResult> synchronize() async {
    return SyncRunResult(ok: false, message: '会话已绑定，但当前没有可用的主库增量拉取连接');
  }

  @override
  void probe() {}

  @override
  Future<void> close() async {}

  String _operationId() {
    _sequence += 1;
    final suffix = _sequence.toRadixString(16).padLeft(8, '0');
    return '${'c' * 24}$suffix';
  }
}
