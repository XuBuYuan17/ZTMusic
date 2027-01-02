import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/netease_mapper.dart';
import '../data/mock_data.dart';
import '../models/models.dart';
import '../native/zt_core.dart';
import 'account_providers.dart';
import 'playlist_actions_providers.dart';

/// 新置顶排在前面。与搜索历史共用核心偏好库，无核时只保留当前会话。
final sidebarPinsProvider =
    NotifierProvider<SidebarPinsController, List<String>>(
  () => SidebarPinsController(ZtCore.maybe),
);

class SidebarPinsController extends Notifier<List<String>> {
  SidebarPinsController(this._core);

  final ZtCore? _core;
  late String _key;
  final _snapshots = <String, ZtPlaylist>{};

  @override
  List<String> build() {
    final owner = ref.watch(accountProvider.select(
      (account) => account.loggedIn ? account.uid : 'guest',
    ));
    _snapshots.clear();
    // 正在恢复登录、尚未取得 uid 时不读写访客或其他账号的歌单。
    _key = owner == null ? '' : 'sidebar.pins.$owner';
    final core = _core;
    if (_key.isEmpty || core == null || !core.supportsDb) return const [];
    try {
      final result = core.dbPrefsGet(_key);
      final value = result['value'];
      if (result['ok'] == true && value is String) {
        for (final playlist in mapNeteasePlaylists(jsonDecode(value))) {
          _snapshots[playlist.id] = playlist;
        }
      }
    } catch (_) {
      // 偏好损坏或库不可用不阻断外壳启动。
      return const [];
    }
    return List.unmodifiable(_snapshots.keys);
  }

  void toggle(ZtPlaylist playlist) {
    final id = playlist.id;
    if (id.trim().isEmpty) return;
    if (_snapshots.remove(id) != null) {
      state = List.unmodifiable(state.where((entry) => entry != id));
    } else {
      _snapshots[id] = playlist;
      state = List.unmodifiable([id, ...state]);
    }
    final core = _core;
    if (_key.isEmpty || core == null || !core.supportsDb) return;
    try {
      // ponytail: 只存打开详情所需的摘要，不把整张歌单的曲目写进偏好库。
      // 已知上限：无核环境只保留内存；接入真实详情后无需迁移摘要。
      core.dbPrefsSet(
          _key,
          jsonEncode([
            for (final id in state)
              {
                'id': id,
                'name': _snapshots[id]!.name,
                'trackCount': _snapshots[id]!.trackCount,
              },
          ]));
    } catch (_) {
      // 写入失败时本次会话的置顶仍然有效。
    }
  }
}

/// 优先复用已有歌单，未加载资料库时也能从摘要打开并按 id 拉取详情。
final sidebarPlaylistsProvider = Provider<List<ZtPlaylist>>((ref) {
  final ids = ref.watch(sidebarPinsProvider);
  if (ids.isEmpty) return const [];
  final playlists = {
    ...ref.read(sidebarPinsProvider.notifier)._snapshots,
    for (final playlist in ztPlaylists) playlist.id: playlist,
    for (final playlist in ref.watch(myPlaylistsProvider).playlists)
      playlist.id: playlist,
  };
  return [
    for (final id in ids)
      if (playlists[id] case final playlist?) playlist
  ];
});
