import 'dart:async';

import 'sync_protocol.dart';

typedef SyncCallback = void Function();

class IntervalScheduler {
  void schedule(Duration delay, SyncCallback callback) {}

  void cancel() {}
}

/// 用绝对截止时间推进的时钟。测试通过 elapse 触发回调，而不是只记录间隔。
class DeadlineScheduler extends IntervalScheduler {
  DeadlineScheduler({DateTime? start})
      : now = start ?? DateTime.utc(2026, 1, 1);

  DateTime now;
  DateTime? _deadline;
  SyncCallback? _callback;
  int activeTimers = 0;
  int fired = 0;

  @override
  void schedule(Duration delay, SyncCallback callback) {
    cancel();
    _callback = callback;
    _deadline = now.add(delay);
    activeTimers = 1;
  }

  @override
  void cancel() {
    _callback = null;
    _deadline = null;
    activeTimers = 0;
  }

  void elapse(Duration step) {
    now = now.add(step);
    final deadline = _deadline;
    final callback = _callback;
    if (deadline == null || callback == null || now.isBefore(deadline)) return;
    _deadline = null;
    _callback = null;
    activeTimers = 0;
    fired += 1;
    callback();
  }
}

class RecordingScheduler extends IntervalScheduler {
  Duration? lastDelay;
  int scheduled = 0;
  int cancelled = 0;
  SyncCallback? callback;

  @override
  void schedule(Duration delay, SyncCallback callback) {
    cancel();
    lastDelay = delay;
    scheduled += 1;
    this.callback = callback;
  }

  @override
  void cancel() {
    if (callback != null) cancelled += 1;
    callback = null;
  }
}

class TimerIntervalScheduler extends IntervalScheduler {
  Timer? _timer;

  @override
  void schedule(Duration delay, SyncCallback callback) {
    cancel();
    _timer = Timer(delay, callback);
  }

  @override
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

class DataSourceCoordinator {
  DataSourceCoordinator({IntervalScheduler? scheduler})
      : _scheduler = scheduler ?? TimerIntervalScheduler();

  final IntervalScheduler _scheduler;
  SyncRuntimeState state = SyncRuntimeState.needsConfiguration;
  int generation = 0;
  int reconnectSeconds = defaultReconnectIntervalSeconds;
  bool protocolActivated = false;
  bool confirmSwitch = false;
  String? databaseUuid;
  int reconnectFired = 0;
  void Function()? reconnectProbe;
  final List<String> moduleSources = [];

  bool get ownsBusinessWrites =>
      protocolActivated &&
      state != SyncRuntimeState.sqliteStandalone &&
      state != SyncRuntimeState.needsConfiguration;

  void bindModules(List<String> modules) {
    moduleSources
      ..clear()
      ..addAll(List<String>.filled(modules.length, state.name));
  }

  void publishOnline({required String databaseUuid}) {
    validateHexId(databaseUuid, 'database_uuid');
    if (!protocolActivated || !confirmSwitch) {
      throw SyncProtocolException('not_ready', '未确认前不能切换真实数据源');
    }
    this.databaseUuid = databaseUuid;
    generation += 1;
    state = SyncRuntimeState.mysqlOnline;
    bindModules(const ['patients', 'appointments', 'financial', 'materials']);
    _scheduler.cancel();
  }

  void activateForIsolatedTest({required String databaseUuid}) {
    protocolActivated = true;
    confirmSwitch = true;
    publishOnline(databaseUuid: databaseUuid);
  }

  void degradeToCache() {
    if (!protocolActivated) {
      throw SyncProtocolException('not_ready', '协议未激活');
    }
    state = SyncRuntimeState.sqliteFallback;
    generation += 1;
    _armReconnect();
  }

  void setReconnectInterval(int seconds, {required bool persistedKnown}) {
    if (!persistedKnown) {
      reconnectSeconds = defaultReconnectIntervalSeconds;
      _armReconnect();
      throw SyncProtocolException('validation', '重连间隔配置异常，已临时使用 $defaultReconnectIntervalSeconds 秒');
    }
    if (!reconnectIntervalSeconds.contains(seconds)) {
      throw SyncProtocolException('validation', '重连间隔不在允许集合');
    }
    reconnectSeconds = seconds;
    _armReconnect();
  }

  void enterStandalone() {
    if (protocolActivated && state == SyncRuntimeState.syncBlocked) {
      throw SyncProtocolException('version_conflict', '恢复未完成，不能切换数据源');
    }
    state = SyncRuntimeState.sqliteStandalone;
    generation += 1;
    _scheduler.cancel();
  }

  void markBlocked() {
    state = SyncRuntimeState.syncBlocked;
    _scheduler.cancel();
  }

  void stopReconnect() {
    reconnectProbe = null;
    _scheduler.cancel();
  }

  void _armReconnect() {
    _scheduler.schedule(
      Duration(seconds: reconnectSeconds),
      () {
        reconnectFired += 1;
        reconnectProbe?.call();
      },
    );
  }
}
