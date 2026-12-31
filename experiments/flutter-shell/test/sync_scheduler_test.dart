import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/services/sync_scheduler.dart';

class _FakeSyncBackend implements SyncBackend {
  final List<Map<String, dynamic>> flushRequests = <Map<String, dynamic>>[];
  final List<int> statusRequests = <int>[];

  Map<String, dynamic> Function(Map<String, dynamic> request)? onFlush;
  Map<String, dynamic> Function(int userId)? onStatus;

  Completer<Map<String, dynamic>>? flushGate;

  @override
  Future<Map<String, dynamic>> flush(Map<String, dynamic> request) async {
    flushRequests.add(request);
    final Completer<Map<String, dynamic>>? gate = flushGate;
    if (gate != null) return gate.future;
    final Map<String, dynamic> Function(Map<String, dynamic>)? handler = onFlush;
    if (handler != null) return handler(request);
    return _okFlush();
  }

  @override
  Future<Map<String, dynamic>> status(int userId) async {
    statusRequests.add(userId);
    final Map<String, dynamic> Function(int)? handler = onStatus;
    if (handler != null) return handler(userId);
    return <String, dynamic>{
      'ok': true,
      'active': false,
      'pending': 0,
      'lastSyncAt': 0,
    };
  }

  @override
  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session) async {
    return <String, dynamic>{'ok': true, 'active': true};
  }

  @override
  Future<Map<String, dynamic>> clearSession() async {
    return <String, dynamic>{'ok': true};
  }
}

Map<String, dynamic> _okFlush({
  int pushed = 0,
  int pulled = 0,
  int pending = 0,
  int lastSyncAt = 0,
}) {
  return <String, dynamic>{
    'ok': true,
    'result': <String, dynamic>{
      'pushed': pushed,
      'pulled': pulled,
      'pending': pending,
      'lastSyncAt': lastSyncAt,
    },
  };
}

Map<String, dynamic> _failFlush(String error, {String? code}) {
  return <String, dynamic>{
    'ok': false,
    'result': null,
    'error': error,
    if (code != null) 'code': code,
  };
}

class _FakeTimer implements Timer {
  _FakeTimer(this.interval, this.callback);

  final Duration interval;
  final void Function(Timer) callback;
  bool _active = true;
  int _tick = 0;
  int cancelCalls = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() {
    cancelCalls += 1;
    _active = false;
  }

  void fire() {
    if (!_active) return;
    _tick += 1;
    callback(this);
  }
}

class _ManualTimerFactory {
  final List<_FakeTimer> timers = <_FakeTimer>[];

  Timer call(Duration interval, void Function(Timer) callback) {
    final _FakeTimer timer = _FakeTimer(interval, callback);
    timers.add(timer);
    return timer;
  }

  _FakeTimer get latest => timers.last;
}

DateTime _fixedNow() => DateTime.fromMillisecondsSinceEpoch(1735600000123);

Future<void> _settle() async {
  for (int i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('SyncScheduler.flushNow', () {
    test('成功时传入 {userId, limit, pull, nowMs} 并更新 pending/lastSyncAt/lastResult', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      backend.onFlush = (Map<String, dynamic> request) =>
          _okFlush(pushed: 2, pulled: 1, pending: 4, lastSyncAt: 1735600000999);
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);
      final List<SyncSchedulerState> seen = <SyncSchedulerState>[];
      scheduler.state.addListener(() => seen.add(scheduler.state.value));

      final SyncSchedulerState state = await scheduler.flushNow(7);

      expect(backend.flushRequests, hasLength(1));
      expect(backend.flushRequests.single, <String, dynamic>{
        'userId': 7,
        'limit': 200,
        'pull': true,
        'nowMs': 1735600000123,
      });
      expect(state.running, isFalse);
      expect(state.pending, 4);
      expect(state.lastSyncAt, 1735600000999);
      expect(state.lastError, isNull);
      expect(state.lastResult, <String, dynamic>{
        'pushed': 2,
        'pulled': 1,
        'pending': 4,
        'lastSyncAt': 1735600000999,
      });
      expect(seen.first.running, isTrue);
      expect(seen.last, state);
      expect(scheduler.current, state);
      scheduler.dispose();
    });

    test('自定义 limit/pull 原样传给后端', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);

      await scheduler.flushNow(9, limit: 37, pull: false);

      expect(backend.flushRequests.single, <String, dynamic>{
        'userId': 9,
        'limit': 37,
        'pull': false,
        'nowMs': 1735600000123,
      });
      scheduler.dispose();
    });

    test('running 时重入直接返回当前状态，不再调用后端', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      final Completer<Map<String, dynamic>> gate = Completer<Map<String, dynamic>>();
      backend.flushGate = gate;
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);

      final Future<SyncSchedulerState> first = scheduler.flushNow(3);
      expect(scheduler.current.running, isTrue);

      final SyncSchedulerState second = await scheduler.flushNow(3);
      expect(second.running, isTrue);
      expect(backend.flushRequests, hasLength(1));

      gate.complete(_okFlush(pending: 0, lastSyncAt: 55));
      final SyncSchedulerState done = await first;
      expect(done.running, isFalse);
      expect(done.pending, 0);
      expect(done.lastSyncAt, 55);
      expect(backend.flushRequests, hasLength(1));
      scheduler.dispose();
    });

    test('ok=false 不抛，记录 lastError 并保留既有 pending/lastSyncAt，随后成功会清掉错误', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      backend.onFlush = (Map<String, dynamic> request) =>
          _okFlush(pending: 5, lastSyncAt: 100);
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);

      await scheduler.flushNow(1);
      backend.onFlush = (Map<String, dynamic> request) =>
          _failFlush('ZT 账户登录已失效，请重新登录', code: 'remote');
      final SyncSchedulerState failed = await scheduler.flushNow(1);
      expect(failed.running, isFalse);
      expect(failed.lastError, 'ZT 账户登录已失效，请重新登录');
      expect(failed.pending, 5);
      expect(failed.lastSyncAt, 100);
      expect(failed.lastResult, isNotNull);

      backend.onFlush = (Map<String, dynamic> request) =>
          _okFlush(pending: 0, lastSyncAt: 200);
      final SyncSchedulerState recovered = await scheduler.flushNow(1);
      expect(recovered.running, isFalse);
      expect(recovered.lastError, isNull);
      expect(recovered.pending, 0);
      expect(recovered.lastSyncAt, 200);
      scheduler.dispose();
    });

    test('后端抛异常时不抛出，记录 lastError 并复位 running', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      backend.onFlush = (Map<String, dynamic> request) =>
          throw StateError('backend boom');
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);

      final SyncSchedulerState state = await scheduler.flushNow(1);

      expect(state.running, isFalse);
      expect(state.lastError, contains('backend boom'));
      expect(state.pending, 0);
      scheduler.dispose();
    });
  });

  group('SyncScheduler.refreshStatus', () {
    test('映射 active/pending/lastSyncAt', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      backend.onStatus = (int userId) => <String, dynamic>{
            'ok': true,
            'active': true,
            'pending': 3,
            'lastSyncAt': 1234567890123,
          };
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);

      final SyncSchedulerState state = await scheduler.refreshStatus(8);

      expect(backend.statusRequests, <int>[8]);
      expect(state.active, isTrue);
      expect(state.pending, 3);
      expect(state.lastSyncAt, 1234567890123);
      expect(state.lastError, isNull);
      expect(state.running, isFalse);
      scheduler.dispose();
    });

    test('ok=false 与异常都收拢到 lastError 不抛', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      backend.onStatus = (int userId) => <String, dynamic>{
            'ok': false,
            'active': false,
            'pending': 0,
            'lastSyncAt': 0,
            'error': 'database is not open, call zt_core_db_open first',
          };
      final SyncScheduler scheduler =
          SyncScheduler(backend: backend, now: _fixedNow);

      final SyncSchedulerState failed = await scheduler.refreshStatus(1);
      expect(failed.active, isFalse);
      expect(failed.lastError, 'database is not open, call zt_core_db_open first');
      expect(failed.running, isFalse);

      backend.onStatus = (int userId) => throw StateError('status boom');
      final SyncSchedulerState threw = await scheduler.refreshStatus(1);
      expect(threw.lastError, contains('status boom'));
      expect(threw.running, isFalse);
      scheduler.dispose();
    });
  });

  group('SyncScheduler 周期调度', () {
    test('start 周期触发 flushNow，使用构造时的 interval/limit/pull', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      final _ManualTimerFactory timerFactory = _ManualTimerFactory();
      final SyncScheduler scheduler = SyncScheduler(
        backend: backend,
        interval: const Duration(minutes: 5),
        pull: false,
        limit: 25,
        now: _fixedNow,
        timerFactory: timerFactory.call,
      );

      expect(scheduler.isStarted, isFalse);
      scheduler.start(42);
      expect(scheduler.isStarted, isTrue);
      expect(scheduler.scheduledUserId, 42);
      expect(timerFactory.timers, hasLength(1));
      expect(timerFactory.latest.interval, const Duration(minutes: 5));
      expect(backend.flushRequests, isEmpty);

      timerFactory.latest.fire();
      await _settle();
      expect(backend.flushRequests, hasLength(1));
      expect(backend.flushRequests.single, <String, dynamic>{
        'userId': 42,
        'limit': 25,
        'pull': false,
        'nowMs': 1735600000123,
      });

      timerFactory.latest.fire();
      await _settle();
      expect(backend.flushRequests, hasLength(2));
      scheduler.dispose();
    });

    test('stop 取消 Timer 后不再触发，dispose 同样取消', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      final _ManualTimerFactory timerFactory = _ManualTimerFactory();
      final SyncScheduler scheduler = SyncScheduler(
        backend: backend,
        now: _fixedNow,
        timerFactory: timerFactory.call,
      );

      scheduler.start(1);
      final _FakeTimer first = timerFactory.latest;
      scheduler.stop();
      expect(first.isActive, isFalse);
      expect(first.cancelCalls, 1);
      expect(scheduler.isStarted, isFalse);
      expect(scheduler.scheduledUserId, isNull);
      first.fire();
      await _settle();
      expect(backend.flushRequests, isEmpty);

      scheduler.start(2);
      final _FakeTimer second = timerFactory.latest;
      scheduler.dispose();
      expect(second.isActive, isFalse);
      expect(second.cancelCalls, 1);
      expect(scheduler.isStarted, isFalse);
      second.fire();
      await _settle();
      expect(backend.flushRequests, isEmpty);
    });

    test('再次 start 先取消旧 Timer，并绑定新 userId', () async {
      final _FakeSyncBackend backend = _FakeSyncBackend();
      final _ManualTimerFactory timerFactory = _ManualTimerFactory();
      final SyncScheduler scheduler = SyncScheduler(
        backend: backend,
        now: _fixedNow,
        timerFactory: timerFactory.call,
      );

      scheduler.start(1);
      final _FakeTimer first = timerFactory.latest;
      scheduler.start(2);
      final _FakeTimer second = timerFactory.latest;
      expect(first.isActive, isFalse);
      expect(second.isActive, isTrue);
      expect(scheduler.scheduledUserId, 2);

      second.fire();
      await _settle();
      expect(backend.flushRequests, hasLength(1));
      expect(backend.flushRequests.single['userId'], 2);
      scheduler.dispose();
    });
  });

  group('核缺失降级', () {
    test('ZtCoreSyncBackend 各方法返回 ok:false 且不抛', () async {
      final ZtCoreSyncBackend backend =
          ZtCoreSyncBackend(coreProvider: () => null);

      expect(await backend.status(1), <String, dynamic>{
        'ok': false,
        'error': 'zt_core unavailable',
      });
      expect(await backend.flush(<String, dynamic>{'userId': 1}), <String, dynamic>{
        'ok': false,
        'error': 'zt_core unavailable',
      });
      expect(
        await backend.setSession(<String, dynamic>{
          'base': 'https://sync.test',
          'token': 't',
          'userId': 'u',
        }),
        <String, dynamic>{'ok': false, 'error': 'zt_core unavailable'},
      );
      expect(await backend.clearSession(), <String, dynamic>{
        'ok': false,
        'error': 'zt_core unavailable',
      });
    });

    test('调度器在核缺失时 flushNow/refreshStatus 返回失败状态不崩', () async {
      final SyncScheduler scheduler = SyncScheduler(
        backend: ZtCoreSyncBackend(coreProvider: () => null),
        now: _fixedNow,
      );

      final SyncSchedulerState refreshed = await scheduler.refreshStatus(1);
      expect(refreshed.active, isFalse);
      expect(refreshed.pending, 0);
      expect(refreshed.lastError, 'zt_core unavailable');
      expect(refreshed.running, isFalse);

      final SyncSchedulerState flushed = await scheduler.flushNow(1);
      expect(flushed.running, isFalse);
      expect(flushed.pending, 0);
      expect(flushed.lastSyncAt, 0);
      expect(flushed.lastError, 'zt_core unavailable');
      scheduler.dispose();
    });

    test('createDefaultSyncScheduler 不自动启动，默认 15 分钟间隔', () async {
      final _ManualTimerFactory timerFactory = _ManualTimerFactory();
      final SyncScheduler scheduler = createDefaultSyncScheduler(
        now: _fixedNow,
        timerFactory: timerFactory.call,
      );

      expect(scheduler.isStarted, isFalse);
      expect(scheduler.current, const SyncSchedulerState());
      expect(timerFactory.timers, isEmpty);

      scheduler.start(1);
      expect(timerFactory.timers, hasLength(1));
      expect(timerFactory.latest.interval, const Duration(minutes: 15));
      expect(timerFactory.latest.isActive, isTrue);

      scheduler.dispose();
      expect(timerFactory.latest.isActive, isFalse);
    });
  });
}
