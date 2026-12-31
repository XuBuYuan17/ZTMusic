import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';
import 'liked_providers.dart';

/// 喜欢 / 取消喜欢是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
/// 为 false 时 [LikeController.toggle] 只做本地覆盖（演示行为），不发任何请求。
final likeServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 一次喜欢切换的结果：[ok] 表示动作是否成立（含本地演示切换），
/// [liked] 是切换后 UI 应当显示的状态，[error] 仅在 [ok] 为 false 时有意义。
///
/// [offline] 为 true 说明核不可用、只在本地生效（文案需要标「演示」）。
class LikeToggleResult {
  const LikeToggleResult({
    required this.ok,
    required this.liked,
    this.error,
    this.offline = false,
  });

  final bool ok;
  final bool liked;
  final String? error;
  final bool offline;

  @override
  String toString() =>
      'LikeToggleResult(ok: $ok, liked: $liked, offline: $offline, error: $error)';
}

/// 喜欢状态覆盖表（trackId -> liked）。
///
/// mock 数据里的 `track.liked` 是不可变的常量，这里按 id 记一层覆盖，
/// 让歌曲菜单与操作条共享同一份状态；[isLiked] 负责「覆盖优先、否则回退
/// `track.liked`」。核可用时 [toggle] 先乐观写入再调 `/like`，失败回滚。
class LikeController extends Notifier<Map<String, bool>> {
  final Set<String> _busy = <String>{};
  bool _disposed = false;

  @override
  Map<String, bool> build() {
    ref.onDispose(() {
      _disposed = true;
      _busy.clear();
    });
    return const <String, bool>{};
  }

  /// 当前是否被喜欢：覆盖表优先，否则用曲目自带的 `liked`。
  bool isLiked(ZtTrack track) => state[track.id] ?? track.liked;

  /// 切换喜欢状态；[desired] 指定目标状态（不给则取反）。
  ///
  /// 同一首歌有请求在途时直接返回当前状态、不重复发请求。核不可用时只做本地
  /// 覆盖并返回 `offline: true`；核可用时乐观写入 -> `/like` -> 失败回滚。
  /// 任何异常都被收拢成 `ok: false`，本方法不抛。
  Future<LikeToggleResult> toggle(ZtTrack track, {bool? desired}) async {
    final String id = track.id;
    final bool previous = isLiked(track);
    final bool next = desired ?? !previous;

    if (_busy.contains(id)) {
      return LikeToggleResult(ok: true, liked: previous);
    }

    if (!ref.read(likeServiceAvailableProvider)) {
      _write(id, next);
      return LikeToggleResult(ok: true, liked: next, offline: true);
    }

    final bool hadOverride = state.containsKey(id);
    final bool? overrideValue = state[id];
    _busy.add(id);
    _write(id, next);

    String? error;
    try {
      final AccountState account = ref.read(accountProvider);
      final String uid = (account.uid ?? '').trim();
      final ServiceResult<bool> result = await ref
          .read(musicServiceProvider)
          .like(id, like: next, uid: uid.isEmpty ? null : uid);
      if (!result.ok) {
        error = result.error ?? '操作失败';
      }
    } catch (e) {
      error = '请求失败: $e';
    } finally {
      _busy.remove(id);
    }

    if (error != null) {
      // 回滚到发请求前的值：原本没有覆盖项就删掉，回落到 track.liked。
      if (!hadOverride) {
        _remove(id);
      } else {
        _write(id, overrideValue ?? track.liked);
      }
      return LikeToggleResult(
        ok: false,
        liked: hadOverride ? (overrideValue ?? track.liked) : track.liked,
        error: error,
      );
    }

    _refreshLikedList();
    return LikeToggleResult(ok: true, liked: next);
  }

  void _write(String id, bool value) {
    if (_disposed) return;
    state = <String, bool>{...state, id: value};
  }

  void _remove(String id) {
    if (_disposed) return;
    if (!state.containsKey(id)) return;
    final Map<String, bool> next = <String, bool>{...state}..remove(id);
    state = next;
  }

  /// 喜欢成功后刷新「我喜欢的音乐」列表：仅在喜欢列表已经加载过时重取，
  /// 避免没访问过喜欢页就凭空多发两次请求；失败静默（覆盖表仍是真相源）。
  void _refreshLikedList() {
    try {
      if (!ref.read(likedProvider).loaded) return;
      ref
          .read(likedProvider.notifier)
          .load(force: true)
          .catchError((Object _) {});
    } catch (_) {
      // likedProvider 不可用（测试环境未装配等）时忽略
    }
  }
}

final likeProvider =
    NotifierProvider<LikeController, Map<String, bool>>(LikeController.new);
