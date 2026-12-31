import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../services/music_service.dart';
import 'account_providers.dart';
import 'playlist_actions_providers.dart';
import 'playlist_detail_providers.dart';
import 'providers.dart';

/// 歌单写操作（改名 / 改简介 / 删歌单 / 移曲）。
///
/// 与 [PlaylistActionsController] 的分工：那边是「把歌加进歌单」的添加侧（挂在
/// 添加到歌单面板上），这里是歌单详情页自己的编辑侧。可用性直接复用
/// [playlistActionsAvailableProvider]——两者判据完全相同（Rust 核暴露
/// `zt_core_api_request`），测试里 override 一次即可，不必再维护第二个开关。
///
/// 本类只负责「发一次请求 + 成功后把相关状态刷新」，不判断当前歌单是不是真实
/// 网易云歌单：那是页面的职责（见 `playlist_page.dart` 的 `_isRealPlaylist`），
/// 演示歌单根本不会走到这里。所有异常都收拢成 `ok: false`，方法不抛。
class PlaylistWriteActions {
  PlaylistWriteActions(this._ref);

  final Ref _ref;

  /// 重命名歌单（`/playlist/name/update`）。空 [name] 不发请求。
  Future<ActionResult> rename(String playlistId, String name) async {
    if (!_available) return const ActionResult(ok: true, offline: true);
    final String title = name.trim();
    if (title.isEmpty) {
      return const ActionResult(ok: false, error: '歌单名称不能为空');
    }
    return _send(
      playlistId,
      () => _ref.read(musicServiceProvider).renamePlaylist(playlistId, title),
      '重命名歌单失败',
    );
  }

  /// 修改歌单简介（`/playlist/desc/update`）。[desc] 允许空串（清空简介）。
  Future<ActionResult> updateDesc(String playlistId, String desc) async {
    if (!_available) return const ActionResult(ok: true, offline: true);
    return _send(
      playlistId,
      () => _ref.read(musicServiceProvider).updatePlaylistDesc(playlistId, desc),
      '更新歌单简介失败',
    );
  }

  /// 从歌单移除 [trackIds]（`/playlist/tracks` `op=del`）。
  ///
  /// 空白 id 会被剔掉；剔完为空时直接失败，不发请求（服务端拿到 `tracks=` 空串
  /// 的语义不可靠）。返回的 [ActionResult.playlistId] 便于页面拼提示文案。
  Future<ActionResult> removeTracks(
    String playlistId,
    List<String> trackIds,
  ) async {
    if (!_available) return const ActionResult(ok: true, offline: true);
    final List<String> ids = trackIds
        .map((String id) => id.trim())
        .where((String id) => id.isNotEmpty)
        .toList(growable: false);
    if (ids.isEmpty) {
      return const ActionResult(ok: false, error: '缺少歌曲 id');
    }
    return _send(
      playlistId,
      () =>
          _ref.read(musicServiceProvider).removeTracksFromPlaylist(playlistId, ids),
      '移除歌曲失败',
    );
  }

  /// 删除歌单（`/playlist/delete`）。
  ///
  /// 成功后详情页已经没有东西可展示：清掉 [playlistDetailProvider]，并在
  /// [openedPlaylistProvider] 正是这个歌单时退回资料库；不可逆，调用方必须
  /// 自己先弹确认。
  Future<ActionResult> delete(String playlistId) async {
    if (!_available) return const ActionResult(ok: true, offline: true);
    final ServiceResult<bool> result = await _attempt(
      () => _ref.read(musicServiceProvider).deletePlaylist(playlistId),
    );
    if (!result.ok) {
      return ActionResult(ok: false, error: result.error ?? '删除歌单失败');
    }
    _ref.read(playlistDetailProvider.notifier).clear();
    final ZtPlaylist? opened = _ref.read(openedPlaylistProvider);
    if (opened != null && opened.id == playlistId) {
      _ref.read(openedPlaylistProvider.notifier).state = null;
      _ref.read(activeViewProvider.notifier).state = ZtView.library;
    }
    await _refreshMyPlaylists();
    return ActionResult(ok: true, playlistId: playlistId);
  }

  bool get _available => _ref.read(playlistActionsAvailableProvider);

  /// 跑一次写请求：失败或异常都返回 `ok: false`，成功才刷新状态。
  Future<ActionResult> _send(
    String playlistId,
    Future<ServiceResult<bool>> Function() send,
    String fallbackError,
  ) async {
    final ServiceResult<bool> result = await _attempt(send);
    if (!result.ok) {
      return ActionResult(ok: false, error: result.error ?? fallbackError);
    }
    await _refreshPlaylist(playlistId);
    await _refreshMyPlaylists();
    return ActionResult(ok: true, playlistId: playlistId);
  }

  /// [MusicService] 的写方法本身不抛，但测试注入的假实现可能抛；这里兜住。
  Future<ServiceResult<bool>> _attempt(
    Future<ServiceResult<bool>> Function() send,
  ) async {
    try {
      return await send();
    } catch (error) {
      return ServiceResult<bool>.fail('请求失败: $error');
    }
  }

  /// 当前详情正好是 [playlistId] 且已经加载过一次时强制重拉，让页面显示服务端真值。
  ///
  /// [PlaylistDetailController.load] 自己吞掉失败（只写 [PlaylistDetailState.error]），
  /// 所以这里不额外处理；详情还没加载过（或看的是别的歌单）时什么都不做。
  Future<void> _refreshPlaylist(String playlistId) {
    final PlaylistDetailState state = _ref.read(playlistDetailProvider);
    if (!state.loaded || state.id != playlistId || state.detail == null) {
      return Future<void>.value();
    }
    return _ref.read(playlistDetailProvider.notifier).load(playlistId, force: true);
  }

  /// 我的歌单已经加载过时重拉一次（曲目数 / 列表增删都取服务端真值）。
  ///
  /// 没加载过就不顺手拉——面板打开时会自己拉，这里替没登录的账号发请求只会多一条错误。
  Future<void> _refreshMyPlaylists() {
    if (!_ref.read(myPlaylistsProvider).loaded) return Future<void>.value();
    return _ref.read(myPlaylistsProvider.notifier).load(force: true);
  }
}

final playlistWriteActionsProvider = Provider<PlaylistWriteActions>(
  (Ref ref) => PlaylistWriteActions(ref),
);
