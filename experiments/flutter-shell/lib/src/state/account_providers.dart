import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_transport.dart' show normalizeCookieForRequest;
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'playlist_actions_providers.dart';

/// 会话 cookie 在 Rust 核偏好库（`dbPrefsGet`）里的键名。
const String neteaseCookiePrefsKey = 'netease.cookie';

/// Rust 核不可用时的降级 CoreRequest：永远返回 `ok: false`，不发任何网络请求。
Map<String, dynamic> _coreUnavailableRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'cookie': null,
    'error': 'zt_core unavailable',
  };
}

/// 业务服务门面的默认实例。
///
/// 真核（`ZtCore.maybe` 存在且带 `zt_core_api_request`）可用时走真实请求；
/// 否则注入 [_coreUnavailableRequest]，调用方法会得到 `ok=false` 而不是崩溃，
/// 测试 / Windows 无核环境也安全。
final musicServiceProvider = Provider<MusicService>((ref) {
  final ZtCore? core = ZtCore.maybe;
  if (core != null && core.supportsApiRequest) {
    return MusicService(coreRequest: core.apiRequest);
  }
  return MusicService(coreRequest: _coreUnavailableRequest);
});

/// 账号状态（不可变）。
///
/// * [loggedIn]：当前是否持有一个可用的登录会话。本地恢复出有效 cookie 时乐观置
///   true，[AccountController.refresh] 用 `/user/account` 确认或否定。
/// * [uid] / [nickname] / [avatarUrl]：账号资料，未刷新前 uid 可能为 null。
/// * [cookieLoaded]：会话 cookie 是否已从本地持久层恢复并注入请求层。
class AccountState {
  const AccountState({
    this.loggedIn = false,
    this.uid,
    this.nickname = '',
    this.avatarUrl,
    this.cookieLoaded = false,
  });

  final bool loggedIn;
  final String? uid;
  final String nickname;
  final String? avatarUrl;
  final bool cookieLoaded;

  AccountState copyWith({
    bool? loggedIn,
    String? uid,
    String? nickname,
    String? avatarUrl,
    bool? cookieLoaded,
  }) {
    return AccountState(
      loggedIn: loggedIn ?? this.loggedIn,
      uid: uid ?? this.uid,
      nickname: nickname ?? this.nickname,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      cookieLoaded: cookieLoaded ?? this.cookieLoaded,
    );
  }

  @override
  String toString() => 'AccountState(loggedIn: $loggedIn, uid: $uid, '
      'nickname: $nickname, cookieLoaded: $cookieLoaded)';
}

class AccountController extends Notifier<AccountState> {
  @override
  AccountState build() => const AccountState();

  MusicService get _service => ref.read(musicServiceProvider);

  /// 从 Rust 核偏好库恢复网易云会话 cookie（不联网）。
  ///
  /// [ZtCore.maybe] 为 null 或 `supportsDb` 为 false 时直接保持未登录；
  /// 读不到 cookie 或 cookie 里没有有效 `MUSIC_U` 同样保持未登录。
  Future<void> loadSession() async {
    final ZtCore? core = ZtCore.maybe;
    if (core == null || !core.supportsDb) return;

    final Map<String, dynamic> raw = core.dbPrefsGet(neteaseCookiePrefsKey);
    final Object? value = raw['ok'] == true ? raw['value'] : null;
    final String cookie = value is String ? value.trim() : '';
    if (cookie.isEmpty || normalizeCookieForRequest(cookie).isEmpty) {
      state = const AccountState();
      return;
    }
    _service.cookies.set(cookie);
    state = const AccountState(loggedIn: true, cookieLoaded: true);
  }

  /// 把请求层当前会话 cookie 写入 Rust 核偏好库，供下次启动 [loadSession] 恢复。
  ///
  /// [ZtCore.maybe] 为 null 或 `supportsDb` 为 false 时静默 no-op；写入失败忽略。
  Future<void> persistSessionCookie() async {
    try {
      final ZtCore? core = ZtCore.maybe;
      if (core == null || !core.supportsDb) return;
      final String cookie = _service.cookies.raw().trim();
      if (cookie.isEmpty) return;
      final Map<String, dynamic> result =
          core.dbPrefsSet(neteaseCookiePrefsKey, cookie);
      if (result['ok'] != true) {
        debugPrint('[account] persistSessionCookie failed: $result');
      }
    } catch (e) {
      debugPrint('[account] persistSessionCookie failed: $e');
    }
  }

  /// 用注入的 [MusicService] 调 `/user/account` 刷新登录态与账号资料。
  ///
  /// 失败（网络错误 / 未登录 / 核心不可用）时置为未登录并清空资料；
  /// 不清 cookie，便于网络抖动后再次 [refresh]。
  Future<void> refresh() async {
    final ServiceResult<ZtAccountInfo> result = await _service.userAccount();
    final ZtAccountInfo? info = result.ok ? result.value : null;
    if (info == null) {
      state = AccountState(cookieLoaded: state.cookieLoaded);
      return;
    }
    state = AccountState(
      loggedIn: true,
      uid: info.uid,
      nickname: info.nickname,
      avatarUrl: info.avatarUrl,
      cookieLoaded: state.cookieLoaded,
    );
  }

  /// 退出登录：清请求层 cookie、清偏好库里的 `netease.cookie`、重置状态，
  /// 并作废旧账号的「我的歌单」缓存（[myPlaylistsProvider] 重新 build 即空态，
  /// 避免下一个账号看到上一个账号的歌单列表）。
  Future<void> logout() async {
    _service.cookies.clear();
    final ZtCore? core = ZtCore.maybe;
    if (core != null && core.supportsDb) {
      core.dbPrefsRemove(neteaseCookiePrefsKey);
    }
    state = const AccountState();
    // 同步清空而不是 invalidate：invalidate 的延迟销毁会让紧接着读/load 的新实例被误标 disposed。
    ref.read(myPlaylistsProvider.notifier).clear();
  }
}

final accountProvider =
    NotifierProvider<AccountController, AccountState>(AccountController.new);
