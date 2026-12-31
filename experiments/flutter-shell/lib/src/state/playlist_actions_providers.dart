import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 「添加到歌单」是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
/// 为 false 时面板整体退回演示行为（本地勾选 / 本地追加新建歌单），不发任何请求。
final playlistActionsAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 一次歌单写入操作的结果。
///
/// * [ok]：动作是否成立（[offline] 为 true 时表示「演示意义上」成立）。
/// * [offline]：核不可用，本次只在本地生效，文案需要标「演示」。
/// * [error]：失败摘要，仅在 [ok] 为 false 时有意义。
/// * [playlistId]：[PlaylistActionsController.createAndAdd] 新建出来的歌单 id；
///   建单成功但加歌失败时同样带上（歌单确实存在了，面板要把它显示出来）。
class ActionResult {
  const ActionResult({
    required this.ok,
    this.offline = false,
    this.error,
    this.playlistId,
  });

  final bool ok;
  final bool offline;
  final String? error;
  final String? playlistId;

  @override
  String toString() => 'ActionResult(ok: $ok, offline: $offline, '
      'playlistId: $playlistId, error: $error)';
}

/// 我的歌单列表状态（不可变）。
///
/// * [playlists]：`/user/playlist` 映射后的可写入歌单摘要；失败时保留上一次结果。
/// * [loading]：是否有一次加载在途。
/// * [loaded]：至少一轮加载尝试已完成（无论成功失败）。
/// * [error]：失败摘要；成功或未开始为 null。
class MyPlaylistsState {
  const MyPlaylistsState({
    this.playlists = const <ZtPlaylist>[],
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<ZtPlaylist> playlists;
  final bool loading;
  final bool loaded;
  final String? error;

  MyPlaylistsState copyWith({
    List<ZtPlaylist>? playlists,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return MyPlaylistsState(
      playlists: playlists ?? this.playlists,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'MyPlaylistsState(playlists: ${playlists.length}, '
      'loading: $loading, loaded: $loaded, error: $error)';
}

/// 我的歌单列表控制器。
///
/// 写法对照 `liked_providers.dart` 的 `LikedController`：在途去重、`_generation` 作废已取消请求的结果、
/// 失败只记 [MyPlaylistsState.error] 并保留旧数据，本类不抛异常。
class MyPlaylistsController extends Notifier<MyPlaylistsState> {
  bool _inFlight = false;
  bool _disposed = false;
  int _generation = 0;

  /// 这份状态是为哪个 uid 建的；换账号后 [load] 会重拉（对照原实现的
  /// `userPlaylistsOwnerId`），避免把上一个账号的歌单留给新账号看。加载失败时
  /// 不写它，下次打开面板会自动重试。
  String _ownerId = '';

  @override
  MyPlaylistsState build() {
    ref.onDispose(() => _disposed = true);
    return const MyPlaylistsState();
  }

  /// 加载我的歌单。
  ///
  /// 已加载过且 [force] 为 false 时直接返回；在途时重复调用也忽略。核不可用 /
  /// 未登录都不发请求，只置 loaded 并写明原因；面板据此回退演示数据。
  Future<void> load({bool force = false}) async {
    if (_inFlight) return;
    final AccountState account = ref.read(accountProvider);
    final String uid = (account.uid ?? '').trim();
    if (!force && state.loaded && _ownerId == uid) return;

    _inFlight = true;
    final int generation = _generation;
    state = state.copyWith(loading: true, clearError: true);

    if (!ref.read(playlistActionsAvailableProvider)) {
      _ownerId = uid;
      _inFlight = false;
      if (_disposed || generation != _generation) return;
      state = const MyPlaylistsState(
        loading: false,
        loaded: true,
        error: '未连接 Rust 核，显示演示歌单',
      );
      return;
    }
    if (!account.loggedIn || uid.isEmpty) {
      _ownerId = uid;
      _inFlight = false;
      if (_disposed || generation != _generation) return;
      state = const MyPlaylistsState(
        loading: false,
        loaded: true,
        error: '登录后查看我的歌单',
      );
      return;
    }

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<ZtPlaylist>> result;
    try {
      result = await service.myPlaylists(uid);
    } catch (e) {
      result = ServiceResult<List<ZtPlaylist>>.fail('请求失败: $e');
    }
    _inFlight = false;
    if (_disposed || generation != _generation) return;

    if (!result.ok) {
      state = MyPlaylistsState(
        playlists: state.playlists,
        loading: false,
        loaded: true,
        error: result.error ?? '我的歌单加载失败',
      );
      return;
    }
    _ownerId = uid;
    state = MyPlaylistsState(
      playlists: result.value ?? const <ZtPlaylist>[],
      loading: false,
      loaded: true,
    );
  }

  /// 强制重新加载（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() => load(force: true);

  /// 清空数据并作废在途请求的结果（退出登录时用）。
  void clear() {
    _generation++;
    _ownerId = '';
    if (_disposed) return;
    state = const MyPlaylistsState();
  }
}

final myPlaylistsProvider =
    NotifierProvider<MyPlaylistsController, MyPlaylistsState>(
  MyPlaylistsController.new,
);

/// 歌单写入动作（加歌 / 建单并加歌）。
///
/// 本身无状态：已添加的标记留在面板里，列表数据留在 [myPlaylistsProvider] 里，
/// 成功后这里只负责触发一次重拉，让面板上的曲目数是服务端的真值。
/// 所有异常都收拢成 `ok: false`，本类的方法不抛。
class PlaylistActionsController {
  PlaylistActionsController(this._ref);

  final Ref _ref;

  /// 把 [track] 加进 [playlist]。核不可用时返回 `offline: true`，由面板本地勾选。
  Future<ActionResult> addTrack(ZtTrack track, ZtPlaylist playlist) async {
    if (!_available) return const ActionResult(ok: true, offline: true);
    final MusicService service = _ref.read(musicServiceProvider);
    final ServiceResult<bool> result =
        await service.addTracksToPlaylist(playlist.id, <String>[track.id]);
    if (!result.ok) {
      return ActionResult(
        ok: false,
        error: result.error ?? '添加到歌单失败',
      );
    }
    await _refresh();
    return ActionResult(ok: true, playlistId: playlist.id);
  }

  /// 新建名为 [name] 的歌单并把 [track] 加进去。
  ///
  /// 核不可用时返回 `offline: true`，由面板本地追加一条演示歌单。建单成功但
  /// 加歌失败时返回 `ok: false` 且带上 [ActionResult.playlistId]——歌单确实建好了。
  Future<ActionResult> createAndAdd(String name, ZtTrack track) async {
    if (!_available) return const ActionResult(ok: true, offline: true);
    final MusicService service = _ref.read(musicServiceProvider);
    final String title = name.trim();
    if (title.isEmpty) {
      return const ActionResult(ok: false, error: '歌单名称不能为空');
    }

    final ServiceResult<String> created = await service.createPlaylist(title);
    final String? id = created.ok ? created.value : null;
    if (id == null || id.isEmpty) {
      return ActionResult(ok: false, error: created.error ?? '新建歌单失败');
    }

    final ServiceResult<bool> added =
        await service.addTracksToPlaylist(id, <String>[track.id]);
    await _refresh();
    if (!added.ok) {
      return ActionResult(
        ok: false,
        playlistId: id,
        error: added.error ?? '歌单已创建，但添加歌曲失败',
      );
    }
    return ActionResult(ok: true, playlistId: id);
  }

  bool get _available => _ref.read(playlistActionsAvailableProvider);

  /// 写操作成功后重拉列表（在途时 `load` 自己会忽略，不会叠请求）。
  Future<void> _refresh() =>
      _ref.read(myPlaylistsProvider.notifier).load(force: true);
}

final playlistActionsProvider = Provider<PlaylistActionsController>(
  (Ref ref) => PlaylistActionsController(ref),
);
