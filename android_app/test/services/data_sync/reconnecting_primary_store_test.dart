import 'dart:async';
import 'dart:io';

import 'package:dentist_app/services/data_sync/memory_primary_store.dart';
import 'package:dentist_app/services/data_sync/primary_store.dart';
import 'package:dentist_app/services/data_sync/reconnecting_primary_store.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const uuid = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  test('连接失败后可重新打开，消费者保持同一主库引用', () async {
    var attempts = 0;
    final primary = MemoryPrimaryStore(databaseUuid: uuid);
    final store = ReconnectingPrimaryStore(
      databaseUuid: uuid,
      openStore: () async {
        if (++attempts == 1) throw const SocketException('synthetic failure');
        return primary;
      },
      closeStore: (_) async {},
    );
    addTearDown(store.close);
    final PrimaryStore consumer = store;
    await expectLater(store.reconnect(), throwsA(isA<SocketException>()));
    expect(store.connected, isFalse);
    await store.reconnect();
    expect(attempts, 2);
    expect(
      (await consumer.readCommitted((tx) => tx.lockMeta())).databaseUuid,
      uuid,
    );
  });

  test('传输中断淘汰旧连接，不在连接层自动重试原业务事务', () async {
    final first = _FailingStore(MemoryPrimaryStore(databaseUuid: uuid));
    final second = MemoryPrimaryStore(databaseUuid: uuid);
    var opens = 0;
    final closed = <PrimaryStore>[];
    final store = ReconnectingPrimaryStore(
      databaseUuid: uuid,
      openStore: () async => ++opens == 1 ? first : second,
      closeStore: (value) async => closed.add(value),
    );
    addTearDown(store.close);
    await store.reconnect();
    first.failure = const SocketException('synthetic dropped socket');
    await expectLater(
      store.readCommitted((tx) => tx.lockMeta()),
      throwsA(isA<SocketException>()),
    );
    expect(opens, 1);
    expect(closed, [first]);
    expect(store.connected, isFalse);
    await store.reconnect();
    expect(opens, 2);
    expect(
      (await store.readCommitted((tx) => tx.lockMeta())).currentRevision,
      1,
    );
  });

  for (final mismatch in ['uuid', 'protocol', 'schema', 'revision']) {
    test('拒绝恢复到不匹配的 $mismatch，候选连接关闭且不发布', () async {
      final candidate = MemoryPrimaryStore(
        databaseUuid:
            mismatch == 'uuid' ? 'cccccccccccccccccccccccccccccccc' : uuid,
      );
      if (mismatch == 'protocol') candidate.protocol = 2;
      if (mismatch == 'schema') candidate.schema = 2;
      var closed = 0;
      final store = ReconnectingPrimaryStore(
        databaseUuid: uuid,
        openStore: () async => candidate,
        closeStore: (_) async {
          closed += 1;
        },
      );
      addTearDown(store.close);
      await expectLater(
        store.reconnect(minimumRevision: mismatch == 'revision' ? 2 : 1),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(store.connected, isFalse);
      expect(closed, 1);
    });
  }

  test('并发重连共享一次尝试，关闭后迟到连接不发布', () async {
    final opening = Completer<PrimaryStore>();
    var opens = 0;
    var closed = 0;
    final store = ReconnectingPrimaryStore(
      databaseUuid: uuid,
      openStore: () {
        opens += 1;
        return opening.future;
      },
      closeStore: (_) async {
        closed += 1;
      },
    );
    final first = store.reconnect();
    final second = store.reconnect();
    expect(identical(first, second), isTrue);
    expect(opens, 1);
    final failed = expectLater(first, throwsA(isA<SyncProtocolException>()));
    await store.close();
    opening.complete(MemoryPrimaryStore(databaseUuid: uuid));
    await failed;
    expect(store.connected, isFalse);
    expect(closed, 1);
    expect(() => store.reconnect(), throwsA(isA<SyncProtocolException>()));
    expect(opens, 1);
  });

  testWidgets('探测超过 5 秒后停止，迟到连接关闭且不发布', (tester) async {
    final opening = Completer<PrimaryStore>();
    var closed = 0;
    final store = ReconnectingPrimaryStore(
      databaseUuid: uuid,
      openStore: () => opening.future,
      closeStore: (_) async {
        closed += 1;
      },
    );
    addTearDown(store.close);
    final timedOut = expectLater(
      store.reconnect(),
      throwsA(isA<TimeoutException>()),
    );
    await tester.pump(connectionProbeTimeout);
    await timedOut;
    opening.complete(MemoryPrimaryStore(databaseUuid: uuid));
    await tester.pump();
    expect(store.connected, isFalse);
    expect(closed, 1);
  });

  test('协议和普通程序错误不被识别为可降级的传输异常', () async {
    expect(
      isSyncConnectionFailure(
        SyncProtocolException('permission_denied', 'denied'),
      ),
      isFalse,
    );
    expect(
      isSyncConnectionFailure(StateError('invalid configuration')),
      isFalse,
    );
    expect(isSyncConnectionFailure(const SocketException('closed')), isTrue);
    expect(isSyncConnectionFailure(TimeoutException('timeout')), isTrue);
    final primary = _FailingStore(MemoryPrimaryStore(databaseUuid: uuid));
    var closed = 0;
    final store = ReconnectingPrimaryStore(
      databaseUuid: uuid,
      openStore: () async => primary,
      closeStore: (_) async {
        closed += 1;
      },
    );
    addTearDown(store.close);
    await store.reconnect();
    primary.failure = SyncProtocolException('permission_denied', 'denied');
    await expectLater(
      store.readCommitted((tx) => tx.lockMeta()),
      throwsA(isA<SyncProtocolException>()),
    );
    expect(store.connected, isTrue);
    expect(closed, 0);
  });
}

class _FailingStore implements PrimaryStore {
  _FailingStore(this.inner);

  final PrimaryStore inner;
  Object? failure;

  @override
  Future<T> readCommitted<T>(Future<T> Function(PrimaryTransaction tx) action) {
    final error = failure;
    if (error != null) return Future<T>.error(error);
    return inner.readCommitted(action);
  }

  @override
  Future<T> repeatableRead<T>(
    Future<T> Function(PrimaryTransaction tx) action,
  ) {
    final error = failure;
    if (error != null) return Future<T>.error(error);
    return inner.repeatableRead(action);
  }
}
