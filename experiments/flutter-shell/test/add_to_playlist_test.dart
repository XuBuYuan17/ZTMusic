import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart' show ApiTransport;
import 'package:zt_flutter_exp/src/api/ncm_client.dart' show NcmClient;
import 'package:zt_flutter_exp/src/data/mock_data.dart' show ztPlaylists;
import 'package:zt_flutter_exp/src/features/song_menu/add_to_playlist_sheet.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_actions_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtTrack _track = ZtTrack(
  id: 'pl-9001',
  title: '添加到歌单测试曲',
  artist: '测试歌手',
  album: '测试专辑',
  duration: '3:00',
  coverColors: <Color>[Color(0xFF112233), Color(0xFF445566)],
  coverLabel: '测',
);

/// 假核心：记录每次收到的入参，按顺序回灌预置出参（用尽后重复最后一条）。
class _FakeCore {
  _FakeCore(List<Map<String, dynamic>> responses) : _responses = responses;

  final List<Map<String, dynamic>> _responses;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final int index = requests.length - 1;
    return index < _responses.length ? _responses[index] : _responses.last;
  }
}

Map<String, dynamic> _coreResponse({
  String body = '{"code":200}',
  int status = 200,
}) {
  return <String, dynamic>{
    'ok': status >= 200 && status < 300,
    'status': status,
    'body': body,
    'cookie': null,
    'error': null,
  };
}

MusicService _serviceWith(_FakeCore core) {
  return MusicService(
    client: NcmClient(transport: ApiTransport(coreRequest: core.handle)),
  );
}

Map<String, dynamic> _paramsOf(Map<String, dynamic> request) =>
    request['params'] as Map<String, dynamic>;

/// `/user/playlist` 的真实形状：自己的普通歌单 / 「我喜欢的音乐」（specialType 5）
/// / 别人创建的歌单 / 缺 creator / 缺 id，前两条之一才该被面板列出。
const String _userPlaylistBody = '''
{"code":200,"playlist":[
  {"id":111,"name":"晨间通勤","trackCount":23,
   "coverImgUrl":"https://p1.music.126.net/a.jpg",
   "creator":{"userId":42,"nickname":"小明"},"specialType":0,"subscribed":false},
  {"id":222,"name":"我喜欢的音乐","trackCount":220,
   "creator":{"userId":42,"nickname":"小明"},"specialType":5},
  {"id":333,"name":"别人的歌单","trackCount":9,
   "creator":{"userId":999,"nickname":"TA"},"subscribed":true},
  {"id":444,"name":"深夜工作","trackCount":3},
  {"name":"缺少id"}
]}
''';

void main() {
  group('MusicService.myPlaylists', () {
    test('映射成歌单摘要：只留自己能写的歌单，按接口顺序', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _userPlaylistBody),
      ]);
      final ServiceResult<List<ZtPlaylist>> result =
          await _serviceWith(core).myPlaylists('42');

      expect(result.ok, isTrue);
      final List<ZtPlaylist> playlists = result.value!;
      // 222（specialType 5）与 333（别人的）被过滤，缺 id 的条目被丢弃。
      expect(playlists.map((ZtPlaylist p) => p.id), <String>['111', '444']);
      expect(core.requests.single['endpoint'], '/user/playlist');
      expect(_paramsOf(core.requests.single)['uid'], '42');
      expect(_paramsOf(core.requests.single)['limit'], 100);

      final ZtPlaylist first = playlists.first;
      expect(first.name, '晨间通勤');
      expect(first.trackCount, 23);
      expect(first.subtitle, '小明');
      expect(first.coverLabel, '晨');
      expect(first.coverColors.length, 2);
      // 摘要不带曲目，避免面板以为整张歌单已经在内存里。
      expect(first.tracks, isEmpty);
      // 缺 creator 时按可写处理，副标题退回占位文案。
      expect(playlists.last.subtitle, '我的歌单');
      expect(playlists.last.coverColors, isNotEmpty);
    });

    test('同一封面种子给出稳定配色', () async {
      final MusicService service = _serviceWith(_FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _userPlaylistBody),
      ]));
      final List<Color> a = (await service.myPlaylists('42')).value!.first.coverColors;
      final List<Color> b = (await service.myPlaylists('42')).value!.first.coverColors;
      expect(a, b);
    });

    test('缺 playlist 数组按响应形状不符失败', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"playlist":null}'),
      ]);
      final ServiceResult<List<ZtPlaylist>> result =
          await _serviceWith(core).myPlaylists('42');
      expect(result.ok, isFalse);
      expect(result.error, '我的歌单响应缺少 playlist');
      expect(result.value, isNull);
    });

    test('业务 code 非 200 时带上服务端说明', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":405,"msg":"please login"}'),
      ]);
      final ServiceResult<List<ZtPlaylist>> result =
          await _serviceWith(core).myPlaylists('42');
      expect(result.ok, isFalse);
      expect(result.error, 'please login');
    });

    test('uid 为空不发请求', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(),
      ]);
      final ServiceResult<List<ZtPlaylist>> result =
          await _serviceWith(core).myPlaylists('  ');
      expect(result.ok, isFalse);
      expect(result.error, '缺少用户 uid');
      expect(core.requests, isEmpty);
    });
  });

  group('MusicService.createPlaylist', () {
    test('顶层 id 是数字也转成字符串', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"id":778899,"playlist":{"id":778899}}'),
      ]);
      final ServiceResult<String> result =
          await _serviceWith(core).createPlaylist('  晨间通勤  ');

      expect(result.ok, isTrue);
      expect(result.value, '778899');
      expect(core.requests.single['endpoint'], '/playlist/create');
      final Map<String, dynamic> params = _paramsOf(core.requests.single);
      expect(params['name'], '晨间通勤');
      expect(params.containsKey('privacy'), isFalse);
      expect(params['timestamp'], isA<int>());
    });

    test('只有 playlist.id 时也能取到；privacy 传 10', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"playlist":{"id":"555001"}}'),
      ]);
      final ServiceResult<String> result =
          await _serviceWith(core).createPlaylist('私密歌单', privacy: true);
      expect(result.value, '555001');
      expect(_paramsOf(core.requests.single)['privacy'], '10');
    });

    test('两处都没有 id 时失败', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final ServiceResult<String> result =
          await _serviceWith(core).createPlaylist('无名歌单');
      expect(result.ok, isFalse);
      expect(result.error, '新建歌单响应缺少 id');
    });

    test('名称为空不发请求', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(),
      ]);
      final ServiceResult<String> result =
          await _serviceWith(core).createPlaylist('   ');
      expect(result.ok, isFalse);
      expect(result.error, '歌单名称不能为空');
      expect(core.requests, isEmpty);
    });
  });

  group('MusicService.addTracksToPlaylist', () {
    test('op=add 且 tracks 逗号拼接；只要 code 200 就算成功', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final ServiceResult<bool> result =
          await _serviceWith(core).addTracksToPlaylist('111', <String>['1', '2']);

      expect(result.ok, isTrue);
      expect(result.value, isTrue);
      expect(core.requests.single['endpoint'], '/playlist/tracks');
      final Map<String, dynamic> params = _paramsOf(core.requests.single);
      expect(params['op'], 'add');
      expect(params['pid'], '111');
      expect(params['tracks'], '1,2');
    });

    test('业务失败时带上服务端说明', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":502,"message":"无权限"}'),
      ]);
      final ServiceResult<bool> result =
          await _serviceWith(core).addTracksToPlaylist('111', <String>['1']);
      expect(result.ok, isFalse);
      expect(result.error, '无权限');
      expect(result.value, isNull);
      expect(result.status, 200);
    });

    test('传输失败也收拢成 fail，不抛出', () async {
      final MusicService service = MusicService(
        coreRequest: (Map<String, dynamic> request) => const <String, dynamic>{
          'ok': false,
          'status': 0,
          'body': '',
          'cookie': null,
          'error': 'zt_core unavailable',
        },
      );
      final ServiceResult<bool> result =
          await service.addTracksToPlaylist('111', <String>['1']);
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
    });

    test('歌单 id 或歌曲 id 为空时不发请求', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(),
      ]);
      final MusicService service = _serviceWith(core);

      final ServiceResult<bool> noPlaylist =
          await service.addTracksToPlaylist('', <String>['1']);
      expect(noPlaylist.error, '缺少歌单 id');

      final ServiceResult<bool> noTrack =
          await service.addTracksToPlaylist('111', <String>['', '  ']);
      expect(noTrack.error, '缺少歌曲 id');
      expect(core.requests, isEmpty);
    });
  });

  group('MyPlaylistsController', () {
    test('核不可用时不请求，给出回退演示的提示', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: false, service: service, account: _loggedIn);

      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(service.myPlaylistsUids, isEmpty);
      expect(state.loaded, isTrue);
      expect(state.loading, isFalse);
      expect(state.error, '未连接 Rust 核，显示演示歌单');
      expect(state.playlists, isEmpty);
    });

    test('核可用但未登录时也不请求', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(available: true, service: service);

      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(service.myPlaylistsUids, isEmpty);
      expect(state.loaded, isTrue);
      expect(state.error, '登录后查看我的歌单');
    });

    test('成功：写入歌单并清掉旧 error', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(service.myPlaylistsUids, <String>['42']);
      expect(state.playlists.map((ZtPlaylist p) => p.name), <String>['晨间通勤']);
      expect(state.loaded, isTrue);
      expect(state.error, isNull);
      expect(state.toString(), contains('playlists: 1'));
    });

    test('失败保留上一次数据，只记 error', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final MyPlaylistsController controller =
          container.read(myPlaylistsProvider.notifier);

      await controller.load();
      expect(container.read(myPlaylistsProvider).playlists.length, 1);

      service.myPlaylistsFailure =
          const ServiceResult<List<ZtPlaylist>>.fail('网络异常', status: 0);
      await controller.retry();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(state.error, '网络异常');
      expect(state.playlists.map((ZtPlaylist p) => p.id), <String>['111']);
      expect(state.loading, isFalse);
      expect(service.myPlaylistsUids.length, 2);
    });

    test('请求抛异常时收拢成失败', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsThrows = StateError('boom');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(state.loaded, isTrue);
      expect(state.error, contains('boom'));
    });

    test('已加载时重复 load 不再请求，force/retry 才重拉', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final MyPlaylistsController controller =
          container.read(myPlaylistsProvider.notifier);

      await controller.load();
      await controller.load();
      expect(service.myPlaylistsUids.length, 1);

      await controller.load(force: true);
      expect(service.myPlaylistsUids.length, 2);

      await controller.retry();
      expect(service.myPlaylistsUids.length, 3);
    });

    test('在途时重复调用只发一次请求', () async {
      final Completer<ServiceResult<List<ZtPlaylist>>> gate =
          Completer<ServiceResult<List<ZtPlaylist>>>();
      final _FakeMusicService service = _FakeMusicService()..myPlaylistsGate = gate;
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final MyPlaylistsController controller =
          container.read(myPlaylistsProvider.notifier);

      final Future<void> first = controller.load();
      await controller.load();
      expect(service.myPlaylistsUids.length, 1);
      expect(container.read(myPlaylistsProvider).loading, isTrue);

      gate.complete(ServiceResult<List<ZtPlaylist>>.ok(<ZtPlaylist>[
        _playlist('111', '晨间通勤', 23),
      ]));
      await first;
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(state.loading, isFalse);
      expect(state.playlists.length, 1);
    });

    test('换账号后重拉，不会把上一个账号的歌单留下', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final _FakeAccountController account =
          container.read(accountProvider.notifier) as _FakeAccountController;

      await container.read(myPlaylistsProvider.notifier).load();
      expect(container.read(myPlaylistsProvider).playlists.length, 1);
      // 同一账号重复 load 直接命中缓存。
      await container.read(myPlaylistsProvider.notifier).load();
      expect(service.myPlaylistsUids.length, 1);

      account.setAccount(const AccountState(loggedIn: true, uid: '77'));
      await container.read(myPlaylistsProvider.notifier).load();
      expect(service.myPlaylistsUids, <String>['42', '77']);

      account.setAccount(const AccountState());
      await container.read(myPlaylistsProvider.notifier).load();
      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(state.error, '登录后查看我的歌单');
      // 退登时不留下上一个账号的歌单（面板此时走演示数据）。
      expect(state.playlists, isEmpty);
    });

    test('clear 作废在途结果并清空状态', () async {
      final Completer<ServiceResult<List<ZtPlaylist>>> gate =
          Completer<ServiceResult<List<ZtPlaylist>>>();
      final _FakeMusicService service = _FakeMusicService()..myPlaylistsGate = gate;
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final MyPlaylistsController controller =
          container.read(myPlaylistsProvider.notifier);

      final Future<void> pending = controller.load();
      controller.clear();
      gate.complete(ServiceResult<List<ZtPlaylist>>.ok(<ZtPlaylist>[
        _playlist('111', '晨间通勤', 23),
      ]));
      await pending;

      final MyPlaylistsState state = container.read(myPlaylistsProvider);
      expect(state.playlists, isEmpty);
      expect(state.loaded, isFalse);
      expect(state.loading, isFalse);
    });
  });

  group('PlaylistActionsController', () {
    test('addTrack 成功：按歌单 id + 曲目 id 调用，并重拉列表', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result = await container
          .read(playlistActionsProvider)
          .addTrack(_track, _playlist('111', '晨间通勤', 23));

      expect(result.ok, isTrue);
      expect(result.offline, isFalse);
      expect(result.playlistId, '111');
      expect(result.error, isNull);
      expect(service.addCalls.single.playlistId, '111');
      expect(service.addCalls.single.trackIds, <String>[_track.id]);
      // 加歌成功后刷新一次（曲目数取服务端真值）。
      expect(service.myPlaylistsUids.length, 1);
      expect(container.read(myPlaylistsProvider).playlists.first.trackCount, 23);
    });

    test('addTrack 失败：返回 error 且不刷新列表', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..addResult = const ServiceResult<bool>.fail('无权限', status: 502);
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result = await container
          .read(playlistActionsProvider)
          .addTrack(_track, _playlist('111', '晨间通勤', 23));

      expect(result.ok, isFalse);
      expect(result.error, '无权限');
      expect(result.playlistId, isNull);
      expect(service.myPlaylistsUids, isEmpty);
    });

    test('核不可用时 addTrack 返回 offline，不发任何请求', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: false, service: service, account: _loggedIn);

      final ActionResult result = await container
          .read(playlistActionsProvider)
          .addTrack(_track, _playlist('liked', '我喜欢的音乐', 220));

      expect(result.ok, isTrue);
      expect(result.offline, isTrue);
      expect(result.playlistId, isNull);
      expect(service.addCalls, isEmpty);
      expect(service.myPlaylistsUids, isEmpty);
    });

    test('createAndAdd 两步：建单 → 加歌 → 刷新，返回新歌单 id', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..createResult = const ServiceResult<String>.ok('778899');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result = await container
          .read(playlistActionsProvider)
          .createAndAdd('  深夜工作  ', _track);

      expect(result.ok, isTrue);
      expect(result.playlistId, '778899');
      expect(service.createCalls.single.name, '深夜工作');
      expect(service.createCalls.single.privacy, isFalse);
      expect(service.addCalls.single.playlistId, '778899');
      expect(service.addCalls.single.trackIds, <String>[_track.id]);
      expect(service.myPlaylistsUids.length, 1);
    });

    test('建单失败时不会去加歌', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..createResult = const ServiceResult<String>.fail('需要登录');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result =
          await container.read(playlistActionsProvider).createAndAdd('无名', _track);

      expect(result.ok, isFalse);
      expect(result.error, '需要登录');
      expect(result.playlistId, isNull);
      expect(service.addCalls, isEmpty);
      expect(service.myPlaylistsUids, isEmpty);
    });

    test('建单成功但加歌失败：ok=false 仍带回歌单 id，并刷新列表', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..createResult = const ServiceResult<String>.ok('778899')
        ..addResult = const ServiceResult<bool>.fail('歌曲不存在');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result =
          await container.read(playlistActionsProvider).createAndAdd('新名', _track);

      expect(result.ok, isFalse);
      expect(result.playlistId, '778899');
      expect(result.error, '歌曲不存在');
      expect(service.myPlaylistsUids.length, 1);
    });

    test('核不可用时 createAndAdd 返回 offline，由面板本地追加', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: false, service: service, account: _loggedIn);

      final ActionResult result =
          await container.read(playlistActionsProvider).createAndAdd('演示', _track);

      expect(result.ok, isTrue);
      expect(result.offline, isTrue);
      expect(service.createCalls, isEmpty);
      expect(service.addCalls, isEmpty);
    });

    test('名称为空时直接失败，不请求建单', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result =
          await container.read(playlistActionsProvider).createAndAdd('  ', _track);

      expect(result.ok, isFalse);
      expect(result.error, '歌单名称不能为空');
      expect(service.createCalls, isEmpty);
    });
  });

  group('添加到歌单面板', () {
    void useTallViewport(WidgetTester tester) {
      final Size originalSize = tester.view.physicalSize;
      final double originalRatio = tester.view.devicePixelRatio;
      addTearDown(() {
        tester.view.physicalSize = originalSize;
        tester.view.devicePixelRatio = originalRatio;
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2000);
    }

    Widget wrap({
      required bool available,
      required Widget child,
      _FakeMusicService? service,
      AccountState account = const AccountState(),
    }) {
      return ProviderScope(
        overrides: <Override>[
          playlistActionsAvailableProvider.overrideWithValue(available),
          accountProvider.overrideWith(() => _FakeAccountController(account)),
          if (service != null) musicServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: buildZtTheme(Brightness.dark),
          home: Scaffold(body: child),
        ),
      );
    }

    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.text('打开面板'));
      await tester.pumpAndSettle();
      expect(find.text('添加到歌单'), findsOneWidget);
    }

    // SnackBar 自带 2s 计时器，收尾要把它跑完，否则测试会留下挂起计时器。
    Future<void> drainSnackBar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }

    testWidgets('核不可用时保持演示：列 ztPlaylists、本地勾选、不发请求', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService();
      await tester.pumpWidget(
        wrap(
          available: false,
          service: service,
          account: _loggedIn,
          child: const _SheetLauncher(),
        ),
      );
      await openSheet(tester);

      expect(find.text('新建歌单'), findsOneWidget);
      for (final ZtPlaylist playlist in ztPlaylists) {
        expect(find.text(playlist.name), findsOneWidget);
      }
      // 演示路径完全不碰我的歌单接口。
      expect(service.myPlaylistsUids, isEmpty);

      await tester.tap(find.text('私人雷达'));
      await tester.pumpAndSettle();
      expect(find.text('已添加到「私人雷达」（演示）'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(service.addCalls, isEmpty);
      await drainSnackBar(tester);

      await tester.tap(find.text('私人雷达'));
      await tester.pumpAndSettle();
      expect(find.text('已从「私人雷达」移除（演示）'), findsOneWidget);
      expect(service.addCalls, isEmpty);
      await drainSnackBar(tester);
    });

    testWidgets('核可用时列真实歌单并真的加歌', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsValue = <ZtPlaylist>[
          _playlist('111', '晨间通勤', 23),
          _playlist('444', '深夜工作', 3),
        ];
      await tester.pumpWidget(
        wrap(
          available: true,
          service: service,
          account: _loggedIn,
          child: const _SheetLauncher(),
        ),
      );
      await openSheet(tester);

      expect(service.myPlaylistsUids, <String>['42']);
      expect(find.text('晨间通勤'), findsOneWidget);
      expect(find.text('23 首'), findsOneWidget);
      expect(find.text('私人雷达'), findsNothing, reason: '真实路径不再列演示歌单');

      await tester.tap(find.text('晨间通勤'));
      await tester.pumpAndSettle();
      expect(service.addCalls.single.playlistId, '111');
      expect(service.addCalls.single.trackIds, <String>[_track.id]);
      expect(find.text('已添加到「晨间通勤」'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      // 加歌成功后重拉了一次列表。
      expect(service.myPlaylistsUids.length, 2);
      await drainSnackBar(tester);

      // 已添加的行再点不重复发请求。
      await tester.tap(find.text('晨间通勤'));
      await tester.pumpAndSettle();
      expect(service.addCalls.length, 1);
    });

    testWidgets('核可用但接口失败：行内提示错误 + 重试，不标已添加', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)]
        ..addResult = const ServiceResult<bool>.fail('无权限');
      await tester.pumpWidget(
        wrap(
          available: true,
          service: service,
          account: _loggedIn,
          child: const _SheetLauncher(),
        ),
      );
      await openSheet(tester);

      await tester.tap(find.text('晨间通勤'));
      await tester.pumpAndSettle();
      expect(find.text('无权限'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(service.myPlaylistsUids.length, 1, reason: '失败不刷新列表');
      await drainSnackBar(tester);
    });

    testWidgets('核可用但未登录：提示登录后查看，不发请求', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService();
      await tester.pumpWidget(
        wrap(
          available: true,
          service: service,
          child: const _SheetLauncher(),
        ),
      );
      await openSheet(tester);

      expect(find.text('登录后查看我的歌单'), findsOneWidget);
      expect(find.text('新建歌单'), findsOneWidget);
      expect(service.myPlaylistsUids, isEmpty);
      expect(service.addCalls, isEmpty);
    });

    testWidgets('核可用且新建歌单：走 createPlaylist + addTracksToPlaylist', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService()
        ..createResult = const ServiceResult<String>.ok('778899');
      await tester.pumpWidget(
        wrap(
          available: true,
          service: service,
          account: _loggedIn,
          child: const _SheetLauncher(),
        ),
      );
      await openSheet(tester);

      await tester.tap(find.text('新建歌单'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '通勤循环');
      // 输入后需重建，「创建」按钮才会从禁用电亮
      await tester.pump();
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();

      expect(service.createCalls.single.name, '通勤循环');
      expect(service.addCalls.single.playlistId, '778899');
      expect(service.addCalls.single.trackIds, <String>[_track.id]);
      expect(find.text('已创建「通勤循环」并添加'), findsOneWidget);
      // 服务端列表还没带回新歌单时先在顶部占位并标为已添加。
      expect(find.text('通勤循环'), findsOneWidget);
      // 打开面板拉一次 + 建单加歌成功后重拉一次。
      expect(service.myPlaylistsUids.length, 2);
      await drainSnackBar(tester);
    });
  });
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

/// 账号状态假实现：可以中途改 uid（换账号重拉的用例需要）。
class _FakeAccountController extends AccountController {
  _FakeAccountController(this.account);

  AccountState account;

  @override
  AccountState build() => account;

  void setAccount(AccountState next) {
    account = next;
    state = next;
  }
}

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

ProviderContainer _container({
  required bool available,
  _FakeMusicService? service,
  AccountState account = const AccountState(),
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      playlistActionsAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FakeAccountController(account)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

class _AddCall {
  _AddCall(this.playlistId, this.trackIds);

  final String playlistId;
  final List<String> trackIds;
}

class _CreateCall {
  _CreateCall(this.name, this.privacy);

  final String name;
  final bool privacy;
}

/// 假 MusicService：只覆写这次接线用到的三个方法，记录调用参数。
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

  /// myPlaylists 想返回的歌单；为 null 时返回空列表。
  List<ZtPlaylist>? myPlaylistsValue;

  /// 非 null 时 myPlaylists 直接返回该失败结果（优先于 [myPlaylistsValue]）。
  ServiceResult<List<ZtPlaylist>>? myPlaylistsFailure;

  /// 非 null 时 myPlaylists 直接抛该异常（模拟传输层炸掉）。
  Object? myPlaylistsThrows;

  /// 非 null 时 myPlaylists 挂起等它完成（制造「在途请求」）。
  Completer<ServiceResult<List<ZtPlaylist>>>? myPlaylistsGate;

  ServiceResult<String>? createResult;
  ServiceResult<bool>? addResult;

  final List<String> myPlaylistsUids = <String>[];
  final List<_AddCall> addCalls = <_AddCall>[];
  final List<_CreateCall> createCalls = <_CreateCall>[];

  @override
  Future<ServiceResult<List<ZtPlaylist>>> myPlaylists(String uid) {
    myPlaylistsUids.add(uid);
    final Completer<ServiceResult<List<ZtPlaylist>>>? gate = myPlaylistsGate;
    if (gate != null) return gate.future;
    final Object? throws = myPlaylistsThrows;
    if (throws != null) return Future<ServiceResult<List<ZtPlaylist>>>.error(throws);
    final ServiceResult<List<ZtPlaylist>>? failure = myPlaylistsFailure;
    if (failure != null) return Future<ServiceResult<List<ZtPlaylist>>>.value(failure);
    return Future<ServiceResult<List<ZtPlaylist>>>.value(
      ServiceResult<List<ZtPlaylist>>.ok(myPlaylistsValue ?? const <ZtPlaylist>[]),
    );
  }

  @override
  Future<ServiceResult<String>> createPlaylist(
    String name, {
    bool privacy = false,
  }) {
    createCalls.add(_CreateCall(name, privacy));
    return Future<ServiceResult<String>>.value(
      createResult ?? const ServiceResult<String>.fail('未预设结果'),
    );
  }

  @override
  Future<ServiceResult<bool>> addTracksToPlaylist(
    String playlistId,
    List<String> trackIds,
  ) {
    addCalls.add(_AddCall(playlistId, trackIds));
    return Future<ServiceResult<bool>>.value(
      addResult ?? ServiceResult<bool>.ok(true),
    );
  }
}

/// 只负责打开面板的宿主（`showAddToPlaylistSheet` 需要现成的 Navigator）。
class _SheetLauncher extends StatelessWidget {
  const _SheetLauncher();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: TextButton(
        onPressed: () => showAddToPlaylistSheet(context, track: _track),
        child: const Text('打开面板'),
      ),
    );
  }
}
