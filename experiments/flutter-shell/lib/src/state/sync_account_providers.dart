import 'dart:isolate';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/zt_core.dart';

/// 默认的 ZT 同步服务地址（与 `rust/zt_core/src/sync.rs` 的 `DEFAULT_SYNC_BASE` 一致）。
const String defaultSyncBase = 'https://sync.xubuyuan.top';

/// 账号能力不可用时给界面/状态的提示。
const String syncAccountUnavailableError = '当前环境不支持 ZT 同步账号';

/// ZT 同步账号是否可用：Rust 核已加载且暴露同步符号。测试可 `overrideWithValue`。
final syncAccountAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsSync == true,
);

/// ZT 账号登录/注册的网络与会话接口。
///
/// 默认实现 [ZtCoreSyncAuthClient] 走 [ZtCore.maybe]；单测 override 为 fake，
/// 不加载动态库、不联网。返回值形状与 Rust C ABI 一致：
/// - [login]：入参 `{base, email, password}`，返回 `{ok, token?, record?, error?, code?}`
/// - [register]：入参 `{base, email, password, inviteCode}`，返回 `{ok, record?, token?, error?, code?}`
/// - [setSession]：入参 `{base, token, userId}`，返回 `{ok, active}`
/// - [clearSession]：返回 `{ok}`
abstract class SyncAuthClient {
  Future<Map<String, dynamic>> login(Map<String, dynamic> request);

  Future<Map<String, dynamic>> register(Map<String, dynamic> request);

  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session);

  Future<Map<String, dynamic>> clearSession();
}

typedef SyncCoreProvider = ZtCore? Function();

Map<String, dynamic> _unavailable() => <String, dynamic>{
      'ok': false,
      'error': 'zt_core unavailable',
      'code': 'unavailable',
    };

/// 用 [ZtCore] FFI 门面实现的默认 [SyncAuthClient]。
///
/// 动态库缺失或核不支持同步时各方法返回 `{ok: false, code: 'unavailable'}`，不抛。
/// 登录/注册是同步阻塞的 FFI（单请求上限 15s），与 `ZT flush` 一样放进
/// `Isolate.run` 的 worker isolate；会话读写只碰进程内存，在当前 isolate 直接调。
class ZtCoreSyncAuthClient implements SyncAuthClient {
  ZtCoreSyncAuthClient({SyncCoreProvider? coreProvider})
      : _coreProvider = coreProvider ?? _defaultCoreProvider;

  final SyncCoreProvider _coreProvider;

  static ZtCore? _defaultCoreProvider() => ZtCore.maybe;

  bool _ready() {
    final ZtCore? core = _coreProvider();
    return core != null && core.supportsSync;
  }

  @override
  Future<Map<String, dynamic>> login(Map<String, dynamic> request) async {
    if (!_ready()) return _unavailable();
    try {
      return await Isolate.run(() => _loginInWorker(request));
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString(), 'code': 'remote'};
    }
  }

  @override
  Future<Map<String, dynamic>> register(Map<String, dynamic> request) async {
    if (!_ready()) return _unavailable();
    try {
      return await Isolate.run(() => _registerInWorker(request));
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString(), 'code': 'remote'};
    }
  }

  @override
  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session) async {
    final ZtCore? core = _coreProvider();
    if (core == null || !core.supportsSync) return _unavailable();
    try {
      return core.syncSetSession(session);
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }

  @override
  Future<Map<String, dynamic>> clearSession() async {
    final ZtCore? core = _coreProvider();
    if (core == null || !core.supportsSync) return _unavailable();
    try {
      return core.syncClearSession();
    } catch (error) {
      return <String, dynamic>{'ok': false, 'error': error.toString()};
    }
  }
}

Map<String, dynamic> _loginInWorker(Map<String, dynamic> request) {
  final ZtCore? core = ZtCore.maybe;
  if (core == null || !core.supportsSync) return _unavailable();
  try {
    return core.syncLogin(request);
  } catch (error) {
    return <String, dynamic>{'ok': false, 'error': error.toString()};
  }
}

Map<String, dynamic> _registerInWorker(Map<String, dynamic> request) {
  final ZtCore? core = ZtCore.maybe;
  if (core == null || !core.supportsSync) return _unavailable();
  try {
    return core.syncRegister(request);
  } catch (error) {
    return <String, dynamic>{'ok': false, 'error': error.toString()};
  }
}

/// ZT 同步账号状态（不可变）。
///
/// * [loggedIn]：当前是否持有已配置的同步会话（登录成功或注册返回 token）。
/// * [email] / [recordId]：PocketBase `users` 记录的邮箱与 id；注册成功但未登录时
///   也会记下刚创建的账号，便于界面提示去登录。
/// * [loading]：登录/注册请求进行中（表单主按钮显示 loading）。
/// * [busy]：任意账号操作进行中（含退出登录），用于禁用表单输入、防重复提交。
/// * [error]：最近一次失败的可读错误文本；成功操作会清空。
@immutable
class SyncAccountState {
  const SyncAccountState({
    this.loggedIn = false,
    this.email = '',
    this.recordId = '',
    this.loading = false,
    this.error = '',
    this.busy = false,
  });

  final bool loggedIn;
  final String email;
  final String recordId;
  final bool loading;
  final String error;
  final bool busy;

  SyncAccountState copyWith({
    bool? loggedIn,
    String? email,
    String? recordId,
    bool? loading,
    String? error,
    bool? busy,
  }) {
    return SyncAccountState(
      loggedIn: loggedIn ?? this.loggedIn,
      email: email ?? this.email,
      recordId: recordId ?? this.recordId,
      loading: loading ?? this.loading,
      error: error ?? this.error,
      busy: busy ?? this.busy,
    );
  }

  @override
  String toString() => 'SyncAccountState(loggedIn: $loggedIn, email: $email, '
      'recordId: $recordId, loading: $loading, busy: $busy, error: $error)';
}

String _asString(Object? value) => value is String ? value.trim() : '';

String _errorText(Map<String, dynamic> response, String fallback) {
  final Object? error = response['error'];
  if (error is String && error.trim().isNotEmpty) return error.trim();
  final Object? code = response['code'];
  if (code is String && code.isNotEmpty) return '$fallback（$code）';
  return fallback;
}

class _AccountRecord {
  const _AccountRecord({required this.id, required this.email});

  final String id;
  final String email;
}

_AccountRecord _readRecord(Object? raw, {required String fallbackEmail}) {
  if (raw is Map<String, dynamic>) {
    final Object? rawId = raw['id'];
    final Object? rawEmail = raw['email'];
    final String id = _asString(rawId);
    final String mail = _asString(rawEmail);
    return _AccountRecord(id: id, email: mail.isEmpty ? fallbackEmail : mail);
  }
  return _AccountRecord(id: '', email: fallbackEmail);
}

/// ZT 同步账号控制器：登录 / 邀请码注册 / 退出登录。
///
/// 网络调用统一走 [syncAuthClientProvider]，登录成功后用现有
/// `zt_core_sync_set_session` 把 `{base, token, userId}` 交给 Rust 同步层。
/// 所有失败都收拢到 [SyncAccountState.error] 并返回 `false`，不向界面抛异常。
class SyncAccountController extends Notifier<SyncAccountState> {
  @override
  SyncAccountState build() => const SyncAccountState();

  SyncAuthClient get _client => ref.read(syncAuthClientProvider);

  bool get _available => ref.read(syncAccountAvailableProvider);

  String _normalizeBase(String base) {
    final String trimmed = base.trim();
    return trimmed.isEmpty ? defaultSyncBase : trimmed;
  }

  SyncAccountState _unavailableState() =>
      state.copyWith(loading: false, busy: false, error: syncAccountUnavailableError);

  /// 登录 ZT 账户。成功时写入同步会话并更新为已登录；失败记录 [SyncAccountState.error]
  /// 并返回 `false`，不抛异常。
  Future<bool> login({
    required String email,
    required String password,
    String base = defaultSyncBase,
  }) async {
    if (state.busy) return false;
    if (!_available) {
      state = _unavailableState();
      return false;
    }
    final String mail = email.trim();
    final String target = _normalizeBase(base);
    state = state.copyWith(loading: true, busy: true, error: '');
    try {
      final Map<String, dynamic> response = await _client.login(<String, dynamic>{
        'base': target,
        'email': mail,
        'password': password,
      });
      if (response['ok'] != true) {
        state = state.copyWith(
          loading: false,
          busy: false,
          error: _errorText(response, '登录失败'),
        );
        return false;
      }
      final String token = _asString(response['token']);
      final _AccountRecord record = _readRecord(response['record'], fallbackEmail: mail);
      if (token.isEmpty || record.id.isEmpty) {
        state = state.copyWith(
          loading: false,
          busy: false,
          error: '登录失败：服务端响应缺少会话信息',
        );
        return false;
      }
      return await _applySession(
        base: target,
        token: token,
        recordId: record.id,
        email: record.email,
      );
    } catch (error) {
      state = state.copyWith(loading: false, busy: false, error: error.toString());
      return false;
    }
  }

  /// 用一次性邀请码注册 ZT 账户。成功返回 `true`；若响应带 token 则顺便写入会话并
  /// 置为已登录（标准 records create 不返回 token，此时保持未登录，由界面提示去登录）。
  Future<bool> register({
    required String email,
    required String password,
    required String inviteCode,
    String base = defaultSyncBase,
  }) async {
    if (state.busy) return false;
    if (!_available) {
      state = _unavailableState();
      return false;
    }
    final String mail = email.trim();
    final String code = inviteCode.trim();
    final String target = _normalizeBase(base);
    state = state.copyWith(loading: true, busy: true, error: '');
    try {
      final Map<String, dynamic> response = await _client.register(<String, dynamic>{
        'base': target,
        'email': mail,
        'password': password,
        'inviteCode': code,
      });
      if (response['ok'] != true) {
        state = state.copyWith(
          loading: false,
          busy: false,
          error: _errorText(response, '注册失败'),
        );
        return false;
      }
      final _AccountRecord record = _readRecord(response['record'], fallbackEmail: mail);
      final String token = _asString(response['token']);
      if (token.isNotEmpty && record.id.isNotEmpty) {
        return await _applySession(
          base: target,
          token: token,
          recordId: record.id,
          email: record.email,
        );
      }
      state = SyncAccountState(
        loggedIn: false,
        email: record.email,
        recordId: record.id,
      );
      return true;
    } catch (error) {
      state = state.copyWith(loading: false, busy: false, error: error.toString());
      return false;
    }
  }

  Future<bool> _applySession({
    required String base,
    required String token,
    required String recordId,
    required String email,
  }) async {
    final Map<String, dynamic> session = await _client.setSession(<String, dynamic>{
      'base': base,
      'token': token,
      'userId': recordId,
    });
    if (session['ok'] != true) {
      state = state.copyWith(
        loading: false,
        busy: false,
        error: _errorText(session, '保存同步会话失败'),
      );
      return false;
    }
    state = SyncAccountState(loggedIn: true, email: email, recordId: recordId);
    return true;
  }

  /// 退出登录：清 Rust 侧内存会话并重置状态。可用性缺失或清理失败都不抛。
  Future<void> logout() async {
    if (state.busy) return;
    if (_available) {
      state = state.copyWith(loading: false, busy: true, error: '');
      try {
        await _client.clearSession();
      } catch (_) {
        // 退出登录以本地状态为准，清会话失败不阻止界面退出。
      }
    }
    state = const SyncAccountState();
  }

  /// 清掉最近一次错误提示。
  void clearError() {
    if (state.error.isEmpty) return;
    state = state.copyWith(error: '');
  }
}

/// 默认 ZT 账号网络/会话客户端，测试可 override。
final syncAuthClientProvider = Provider<SyncAuthClient>(
  (ref) => ZtCoreSyncAuthClient(),
);

final syncAccountProvider =
    NotifierProvider<SyncAccountController, SyncAccountState>(SyncAccountController.new);
