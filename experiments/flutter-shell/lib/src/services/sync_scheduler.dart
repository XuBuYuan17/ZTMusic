import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, immutable, mapEquals;

import '../native/zt_core.dart';

/// 核缺失或不支持同步时统一使用的错误文本。
const String ztCoreUnavailableError = 'zt_core unavailable';

Map<String, dynamic> _unavailableMap() => <String, dynamic>{
      'ok': false,
      'error': ztCoreUnavailableError,
    };

/// 同步后端抽象。生产实现见 [ZtCoreSyncBackend]，单测注入假实现。
///
/// 各方法的返回形状与 `ZtCore` 的同步 C ABI 一致：
/// - [status]：`{ok, active, pending, lastSyncAt, error?}`
/// - [flush]：入参 `{userId, limit, pull, nowMs}`，返回
///   `{ok, result: {pushed, pulled, pending, lastSyncAt}, error?, code?}`；
///   注意 `zt_core_sync_flush` 是同步阻塞调用（单请求上限 15s），实现方必须放
///   worker isolate 或明确由调用方保证不占用 UI isolate。
/// - [setSession]：入参 `{base, token, userId}`；token/userId 任一为空即清空会话。
/// - [clearSession]：清空内存会话。
abstract class SyncBackend {
  Future<Map<String, dynamic>> status(int userId);

  Future<Map<String, dynamic>> flush(Map<String, dynamic> request);

  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session);

  Future<Map<String, dynamic>> clearSession();
}

typedef ZtCoreProvider = ZtCore? Function();

/// 用 [ZtCore] FFI 门面的默认 [SyncBackend]。
///
/// 动态库缺失（[ZtCore.maybe] 为 null）或旧库没有同步符号（[ZtCore.supportsSync]
/// 为 false）时，每个方法都返回 `{ok: false, error: 'zt_core unavailable'}`，不抛。
///
/// 阻塞语义：`zt_core_sync_flush` 同步阻塞（单请求上限 15s），[flush] 放进
/// `Isolate.run` 的 worker isolate 执行；worker 里重新取 `ZtCore.maybe`（进程级
/// 动态库与 Rust 全局连接/会话共享）。[status] / [setSession] / [clearSession]
/// 只碰本地内存与 SQLite，在当前 isolate 直接调用。
class ZtCoreSyncBackend implements SyncBackend {
  ZtCoreSyncBackend({ZtCoreProvider? coreProvider})
      : _coreProvider = coreProvider ?? _defaultCoreProvider;

  final ZtCoreProvider _coreProvider;

  static ZtCore? _defaultCoreProvider() => ZtCore.maybe;

  ZtCore? _resolve() {
    final ZtCore? core = _coreProvider();
    if (core == null || !core.supportsSync) return null;
    return core;
  }

  @override
  Future<Map<String, dynamic>> status(int userId) async {
    final ZtCore? core = _resolve();
    if (core == null) return _unavailableMap();
    try {
      return core.syncStatus(userId);
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }

  @override
  Future<Map<String, dynamic>> flush(Map<String, dynamic> request) async {
    if (_resolve() == null) return _unavailableMap();
    try {
      return await Isolate.run(() => _flushInWorkerIsolate(request));
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }

  @override
  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session) async {
    final ZtCore? core = _resolve();
    if (core == null) return _unavailableMap();
    try {
      return core.syncSetSession(session);
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }

  @override
  Future<Map<String, dynamic>> clearSession() async {
    final ZtCore? core = _resolve();
    if (core == null) return _unavailableMap();
    try {
      return core.syncClearSession();
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }
}

Map<String, dynamic> _flushInWorkerIsolate(Map<String, dynamic> request) {
  final ZtCore? core = ZtCore.maybe;
  if (core == null || !core.supportsSync) return _unavailableMap();
  try {
    return core.syncFlush(request);
  } catch (error) {
    return <String, dynamic>{'ok': false, 'error': error.toString()};
  }
}

/// [SyncScheduler] 的最近一次状态快照（不可变）。
@immutable
class SyncSchedulerState {
  const SyncSchedulerState({
    this.active = false,
    this.pending = 0,
    this.lastSyncAt = 0,
    this.lastResult,
    this.lastError,
    this.running = false,
  });

  /// 同步会话是否已配置（对应 `zt_core_sync_status.active`）。
  final bool active;

  /// outbox 待同步条数。
  final int pending;

  /// 最近一次成功同步的毫秒时间戳；0 表示还没同步过。
  final int lastSyncAt;

  /// 最近一次成功 flush 的 `result`（`{pushed, pulled, pending, lastSyncAt}`）。
  final Map<String, dynamic>? lastResult;

  /// 最近一次失败的错误文本；成功 flush 会清掉它，refreshStatus 成功不动它。
  final String? lastError;

  /// 是否有一轮 flush 正在进行。
  final bool running;

  SyncSchedulerState copyWith({
    bool? active,
    int? pending,
    int? lastSyncAt,
    Map<String, dynamic>? lastResult,
    String? lastError,
    bool? running,
    bool clearLastResult = false,
    bool clearLastError = false,
  }) {
    return SyncSchedulerState(
      active: active ?? this.active,
      pending: pending ?? this.pending,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastResult: clearLastResult ? null : (lastResult ?? this.lastResult),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      running: running ?? this.running,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SyncSchedulerState &&
        other.active == active &&
        other.pending == pending &&
        other.lastSyncAt == lastSyncAt &&
        other.running == running &&
        other.lastError == lastError &&
        mapEquals(other.lastResult, lastResult);
  }

  @override
  int get hashCode =>
      Object.hash(active, pending, lastSyncAt, running, lastError, lastResult?.length);

  @override
  String toString() => 'SyncSchedulerState(active: $active, pending: $pending, '
      'lastSyncAt: $lastSyncAt, running: $running, lastError: $lastError, '
      'lastResult: $lastResult)';
}

/// 周期定时器工厂，默认 [Timer.periodic]；单测注入手动触发的假计时器。
typedef SyncTimerFactory = Timer Function(
  Duration interval,
  void Function(Timer) callback,
);

/// Dart 侧同步调度器：手动刷新状态、手动/周期执行一轮 flush，并对外暴露
/// [state]（`ValueListenable`）供界面监听。
///
/// 状态通知选 `ValueListenable<SyncSchedulerState>`（[state]）：监听用
/// `scheduler.state.addListener(...)`，读取用 `scheduler.state.value`；
/// 构造后不会自动启动周期任务，需要调用 [start]。
class SyncScheduler {
  SyncScheduler({
    required SyncBackend backend,
    DateTime Function()? now,
    Duration interval = const Duration(minutes: 15),
    bool pull = true,
    int limit = 200,
    SyncTimerFactory? timerFactory,
  })  : _backend = backend,
        _now = now ?? DateTime.now,
        _interval = interval,
        _pull = pull,
        _limit = limit,
        _timerFactory = timerFactory ?? Timer.periodic;

  final SyncBackend _backend;
  final DateTime Function() _now;
  final Duration _interval;
  final bool _pull;
  final int _limit;
  final SyncTimerFactory _timerFactory;

  final ValueNotifier<SyncSchedulerState> _stateNotifier =
      ValueNotifier<SyncSchedulerState>(const SyncSchedulerState());
  SyncSchedulerState _current = const SyncSchedulerState();
  Timer? _timer;
  int? _scheduledUserId;
  bool _disposed = false;

  /// 状态变化通知。
  ValueListenable<SyncSchedulerState> get state => _stateNotifier;

  /// 当前状态（同步读取，不经过 [state]）。
  SyncSchedulerState get current => _current;

  /// 周期调度是否已启动。
  bool get isStarted => _timer != null;

  /// 周期调度绑定的本地 userId；未启动时为 null。
  int? get scheduledUserId => _scheduledUserId;

  /// 读取本地同步状态（不访问网络），把 `active / pending / lastSyncAt` 映射进状态。
  ///
  /// 正在 flush 时直接返回当前状态，避免中途覆盖；异常与 `ok=false` 都收拢到
  /// `lastError`，不抛。
  Future<SyncSchedulerState> refreshStatus(int userId) async {
    if (_disposed || _current.running) return _current;
    Map<String, dynamic> response;
    try {
      response = await _backend.status(userId);
    } catch (error) {
      _setState(_current.copyWith(lastError: error.toString()));
      return _current;
    }
    if (_disposed) return _current;
    if (response['ok'] == true) {
      _setState(_current.copyWith(
        active: response['active'] == true,
        pending: _asInt(response['pending'], _current.pending),
        lastSyncAt: _asInt(response['lastSyncAt'], _current.lastSyncAt),
      ));
    } else {
      final Object? active = response['active'];
      _setState(_current.copyWith(
        active: active is bool ? active : null,
        lastError: _errorText(response, 'sync status failed'),
      ));
    }
    return _current;
  }

  /// 立即执行一轮 flush（推 outbox + 可选增量拉取）。
  ///
  /// 入参形状 `{userId, limit, pull, nowMs}`，`nowMs` 取构造注入的时钟。
  /// 重入保护：`running` 时直接返回当前状态，不再调用后端。失败（`ok=false` 或
  /// 后端抛异常）收拢到 `lastError` 不抛；成功后更新 `pending / lastSyncAt /
  /// lastResult` 并清掉 `lastError`。
  Future<SyncSchedulerState> flushNow(
    int userId, {
    int limit = 200,
    bool pull = true,
  }) async {
    if (_disposed || _current.running) return _current;
    _setState(_current.copyWith(running: true));
    final Map<String, dynamic> request = <String, dynamic>{
      'userId': userId,
      'limit': limit,
      'pull': pull,
      'nowMs': _now().millisecondsSinceEpoch,
    };
    try {
      final Map<String, dynamic> response = await _backend.flush(request);
      if (_disposed) return _current;
      if (response['ok'] == true) {
        final Object? raw = response['result'];
        if (raw is Map<String, dynamic>) {
          _setState(_current.copyWith(
            pending: _asInt(raw['pending'], _current.pending),
            lastSyncAt: _asInt(raw['lastSyncAt'], _current.lastSyncAt),
            lastResult: Map<String, dynamic>.unmodifiable(raw),
            clearLastError: true,
            running: false,
          ));
        } else {
          _setState(_current.copyWith(
            lastError: 'sync flush returned no result',
            running: false,
          ));
        }
      } else {
        _setState(_current.copyWith(
          lastError: _errorText(response, 'sync flush failed'),
          running: false,
        ));
      }
    } catch (error) {
      if (!_disposed) {
        _setState(_current.copyWith(lastError: error.toString(), running: false));
      }
    }
    return _current;
  }

  /// 启动周期调度：每个 `interval` 用构造时的 `limit` / `pull` 调一次 [flushNow]。
  /// 重复调用会先取消旧 Timer。
  void start(int userId) {
    if (_disposed) return;
    stop();
    _scheduledUserId = userId;
    _timer = _timerFactory(_interval, (Timer timer) {
      unawaited(flushNow(userId, limit: _limit, pull: _pull));
    });
  }

  /// 停止周期调度并取消 Timer；进行中的 flush 不受影响。
  void stop() {
    _timer?.cancel();
    _timer = null;
    _scheduledUserId = null;
  }

  /// 释放调度器：取消 Timer 并释放状态通知。之后的方法调用不再更新状态。
  void dispose() {
    stop();
    _disposed = true;
    _stateNotifier.dispose();
  }

  void _setState(SyncSchedulerState next) {
    if (_disposed || next == _current) return;
    _current = next;
    _stateNotifier.value = next;
  }
}

int _asInt(Object? value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

String _errorText(Map<String, dynamic> response, String fallback) {
  final Object? error = response['error'];
  if (error is String && error.isNotEmpty) return error;
  final Object? code = response['code'];
  if (code is String && code.isNotEmpty) return '$fallback ($code)';
  return fallback;
}

/// 用 [ZtCoreSyncBackend] 创建默认调度器（15 分钟周期、带 pull、limit 200）。
///
/// 核缺失或不支持同步时仍返回可用实例，各方法只产出 `ok:false` 状态
/// （`lastError == 'zt_core unavailable'`），不崩溃。
SyncScheduler createDefaultSyncScheduler({
  Duration interval = const Duration(minutes: 15),
  bool pull = true,
  int limit = 200,
  DateTime Function()? now,
  SyncTimerFactory? timerFactory,
}) {
  return SyncScheduler(
    backend: ZtCoreSyncBackend(),
    interval: interval,
    pull: pull,
    limit: limit,
    now: now,
    timerFactory: timerFactory,
  );
}
