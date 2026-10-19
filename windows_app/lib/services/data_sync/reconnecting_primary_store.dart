import 'dart:async';
import 'dart:io';

import 'package:mysql1/mysql1.dart';

import 'primary_store.dart';
import 'sync_protocol.dart';

typedef PrimaryStoreOpener = Future<PrimaryStore> Function();
typedef PrimaryStoreCloser = Future<void> Function(PrimaryStore store);

/// 仅传输故障允许离线降级；SQL、权限、配置及协议错误必须保留。
bool isSyncConnectionFailure(Object error) {
  if (error is SocketException || error is TimeoutException) return true;
  if (error is MySqlException) {
    return error.errorNumber == 2006 ||
        error.errorNumber == 2013 ||
        error.sqlState.startsWith('08');
  }
  // mysql1 0.20.0 的 BufferedSocket 在已关闭的 socket 上抛出这两个错误。
  return error is StateError &&
      (error.message == 'Cannot write to socket, it is closed' ||
          error.message == 'Cannot read from socket, it is closed');
}

/// 执行器始终引用本对象；重连只替换通过身份检查的底层连接。
/// 失败的事务不会在这里重试，未知提交仍由原操作编号恢复。
class ReconnectingPrimaryStore implements PrimaryStore {
  ReconnectingPrimaryStore({
    required this.databaseUuid,
    required PrimaryStoreOpener openStore,
    required PrimaryStoreCloser closeStore,
  })  : _openStore = openStore,
        _closeStore = closeStore;

  final String databaseUuid;
  final PrimaryStoreOpener _openStore;
  final PrimaryStoreCloser _closeStore;
  PrimaryStore? _current;
  Future<void>? _connecting;
  bool _closed = false;

  bool get connected => _current != null && !_closed;

  Future<void> reconnect({int minimumRevision = 0}) {
    _requireOpen();
    final pending = _connecting;
    if (pending != null) return pending;
    final attempt = _connect(minimumRevision);
    final tracked = attempt.whenComplete(() => _connecting = null);
    _connecting = tracked;
    return tracked;
  }

  Future<void> _connect(int minimumRevision) async {
    PrimaryStore? candidate;
    var expired = false;
    var discarded = false;
    Future<void> discard() async {
      final opened = candidate;
      if (opened == null || discarded) return;
      discarded = true;
      await _dispose(opened);
    }

    Future<PrimaryStore> prepare() async {
      final opened = await _openStore();
      candidate = opened;
      if (expired || _closed) {
        await discard();
        throw SyncProtocolException('not_ready', '连接尝试已结束，不能发布迟到连接');
      }
      try {
        final meta = await opened.readCommitted((tx) => tx.lockMeta());
        _validate(meta, minimumRevision);
        if (expired || _closed) {
          throw SyncProtocolException('not_ready', '会话已关闭，不能发布迟到连接');
        }
        return opened;
      } catch (_) {
        await discard();
        rethrow;
      }
    }

    try {
      final opened = await prepare().timeout(
        connectionProbeTimeout,
        onTimeout: () {
          expired = true;
          unawaited(discard());
          throw TimeoutException('主库连接探测超时', connectionProbeTimeout);
        },
      );
      final previous = _current;
      _current = opened;
      if (previous != null && !identical(previous, opened)) {
        await _dispose(previous);
      }
    } catch (_) {
      await discard();
      rethrow;
    }
  }

  Future<void> verifyIdentity({int minimumRevision = 0}) async {
    await _run((store) async {
      final meta = await store
          .readCommitted((tx) => tx.lockMeta())
          .timeout(connectionProbeTimeout);
      _validate(meta, minimumRevision);
    });
  }

  void _validate(SyncMeta meta, int minimumRevision) {
    if (meta.databaseUuid != databaseUuid) {
      throw SyncProtocolException('identity_mismatch', '主库身份不一致，已阻止续传');
    }
    if (meta.protocolVersion != protocolVersion ||
        meta.schemaVersion != schemaVersion) {
      throw SyncProtocolException('schema_mismatch', '主库协议或结构版本不符');
    }
    if (meta.currentRevision < minimumRevision) {
      throw SyncProtocolException('identity_mismatch', '主库版本倒退，已阻止续传');
    }
  }

  @override
  Future<T> readCommitted<T>(Future<T> Function(PrimaryTransaction tx) action) {
    return _run((store) => store.readCommitted(action));
  }

  @override
  Future<T> repeatableRead<T>(
      Future<T> Function(PrimaryTransaction tx) action) {
    return _run((store) => store.repeatableRead(action));
  }

  Future<T> _run<T>(Future<T> Function(PrimaryStore store) action) async {
    _requireOpen();
    final current = _current;
    if (current == null) throw const SocketException('主库连接不可用');
    try {
      return await action(current);
    } catch (error) {
      if (isSyncConnectionFailure(error) && identical(current, _current)) {
        _current = null;
        await _dispose(current);
      }
      rethrow;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final current = _current;
    _current = null;
    if (current != null) await _dispose(current);
  }

  Future<void> _dispose(PrimaryStore store) async {
    try {
      await _closeStore(store);
    } catch (_) {
      // 失效连接的清理不能覆盖原事务异常或让迟到连接重新生效。
    }
  }

  void _requireOpen() {
    if (_closed) {
      throw SyncProtocolException('not_ready', '同步会话已关闭');
    }
  }
}
