import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_actions_providers.dart';

/// 只回灌 `myPlaylists` 的假门面，其余方法沿用 [MusicService] 默认实现。
class _FakeMusicService extends MusicService {
  _FakeMusicService()
      : super(
          coreRequest: (Map<String, dynamic> request) => const <String, dynamic>{
            'ok': false,
            'status': 0,
            'body': '',
            'cookie': null,
            'error': 'unused',
          },
        );

  /// myPlaylists 要返回的歌单；同时记录被调用过几次，用于断言退登不触发请求。
  List<ZtPlaylist> playlists = const <ZtPlaylist>[];
  final List<String> myPlaylistsUids = <String>[];

  @override
  Future<ServiceResult<List<ZtPlaylist>>> myPlaylists(String uid) {
    myPlaylistsUids.add(uid);
    return Future<ServiceResult<List<ZtPlaylist>>>.value(
      ServiceResult<List<ZtPlaylist>>.ok(playlists),
    );
  }
}

/// 已登录账号的控制器：只替换 [build] 的初值，`logout()` 用真实实现。
class _LoggedInAccount extends AccountController {
  @override
  AccountState build() =>
      const AccountState(loggedIn: true, uid: '42', cookieLoaded: true);
}

ZtPlaylist _playlist(String id, String name, int trackCount) {
  return ZtPlaylist(
    id: id,
    name: name,
    subtitle: '小明',
    trackCount: trackCount,
    coverColors: const <Color>[Color(0xFF123456), Color(0xFF654321)],
    coverLabel: name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
    tracks: const <ZtTrack>[],
  );
}

ProviderContainer _container(_FakeMusicService service) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      playlistActionsAvailableProvider.overrideWithValue(true),
      musicServiceProvider.overrideWithValue(service),
      accountProvider.overrideWith(() => _LoggedInAccount()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('AccountController.logout 清理我的歌单缓存', () {
    test('退登后 myPlaylistsProvider 回到初始空态', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..playlists = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container = _container(service);

      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState before = container.read(myPlaylistsProvider);
      expect(before.playlists.map((ZtPlaylist p) => p.name), <String>['晨间通勤']);
      expect(before.loaded, isTrue);
      expect(before.error, isNull);

      await container.read(accountProvider.notifier).logout();

      final MyPlaylistsState after = container.read(myPlaylistsProvider);
      expect(after.playlists, isEmpty);
      expect(after.loading, isFalse);
      expect(after.loaded, isFalse);
      expect(after.error, isNull);
      expect(container.read(accountProvider).loggedIn, isFalse);
    });

    test('退登本身不发请求，换到未登录态后 load 也不带旧歌单', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..playlists = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container = _container(service);

      await container.read(myPlaylistsProvider.notifier).load();
      expect(service.myPlaylistsUids, <String>['42']);

      await container.read(accountProvider.notifier).logout();
      // invalidate 只是重置 Notifier，不会顺带重拉一次 `/user/playlist`。
      expect(service.myPlaylistsUids, <String>['42']);

      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(service.myPlaylistsUids, <String>['42']);
      expect(state.playlists, isEmpty);
      expect(state.loaded, isTrue);
      expect(state.error, '登录后查看我的歌单');
    });

    test('歌单缓存从未建立时退登也不抛', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(service);

      await container.read(accountProvider.notifier).logout();

      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(state.playlists, isEmpty);
      expect(state.loaded, isFalse);
      expect(service.myPlaylistsUids, isEmpty);
    });
  });
}
