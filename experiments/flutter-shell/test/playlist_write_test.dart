import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart' show ApiTransport;
import 'package:zt_flutter_exp/src/api/ncm_client.dart' show NcmClient;
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/playlist_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_actions_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_detail_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_write_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

/// 假核心：记录每次收到的入参，按顺序回灌预置出参（用尽后重复最后一条）。
class _FakeCore {
  _FakeCore([List<Map<String, dynamic>>? responses])
      : responses = responses ?? <Map<String, dynamic>>[_coreResponse()];

  final List<Map<String, dynamic>> responses;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final int index = requests.length - 1;
    return index < responses.length ? responses[index] : responses.last;
  }
}

Map<String, dynamic> _coreResponse({
  String body = '{"code":200}',
  int status = 200,
  bool? ok,
  String? error,
}) {
  return <String, dynamic>{
    'ok': ok ?? (status >= 200 && status < 300),
    'status': status,
    'body': body,
    'cookie': null,
    'error': error,
  };
}

MusicService _serviceWith(_FakeCore core) {
  return MusicService(
    client: NcmClient(transport: ApiTransport(coreRequest: core.handle)),
  );
}

Map<String, dynamic> _paramsOf(Map<String, dynamic> request) =>
    request['params'] as Map<String, dynamic>;

const ZtTrack _realTrackOne = ZtTrack(
  id: '9001',
  title: '真实曲目一',
  artist: '真实歌手甲',
  album: '真实专辑',
  duration: '3:21',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
);

const ZtTrack _realTrackTwo = ZtTrack(
  id: '9002',
  title: '真实曲目二',
  artist: '真实歌手乙',
  album: '真实专辑',
  duration: '4:02',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '实',
);

/// 服务端返回的真实详情（id 是数字，页面据此认定可写）。
const ZtPlaylist _realDetail = ZtPlaylist(
  id: '123',
  name: '真实歌单',
  subtitle: '2 首 · 小明',
  trackCount: 2,
  coverColors: <Color>[Color(0xFF2FA27A), Color(0xFF12372C)],
  coverLabel: '真',
  tracks: <ZtTrack>[_realTrackOne, _realTrackTwo],
);

/// 页面拿到的占位歌单（资料库列表只有摘要，详情靠 [playlistDetailProvider] 覆盖）。
const ZtPlaylist _passedReal = ZtPlaylist(
  id: '123',
  name: '占位歌单',
  subtitle: '',
  trackCount: 0,
  coverColors: <Color>[Color(0xFF101010), Color(0xFF000000)],
  coverLabel: '占',
  tracks: <ZtTrack>[],
);

/// 非数字 id：与测试里常见的假歌单同类，页面不得对它发写请求。
const ZtPlaylist _passedFakeId = ZtPlaylist(
  id: 'real-pl-1',
  name: '演示歌单',
  subtitle: '演示副标题',
  trackCount: 1,
  coverColors: <Color>[Color(0xFF7C6CF0), Color(0xFF2E3A8C)],
  coverLabel: '演',
  tracks: <ZtTrack>[_realTrackOne],
);

class _RenameCall {
  _RenameCall(this.playlistId, this.name);
  final String playlistId;
  final String name;
}

class _DescCall {
  _DescCall(this.playlistId, this.desc);
  final String playlistId;
  final String desc;
}

class _RemoveCall {
  _RemoveCall(this.playlistId, this.trackIds);
  final String playlistId;
  final List<String> trackIds;
}

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'cookie': null,
    'error': 'unused',
  };
}

/// 假服务：四个写方法 + 详情 + 我的歌单都可编排结果并记录调用。
class _FakeWriteService extends MusicService {
  _FakeWriteService() : super(coreRequest: _unusedCoreRequest);

  ServiceResult<bool>? renameResult;
  ServiceResult<bool>? descResult;
  ServiceResult<bool>? deleteResult;
  ServiceResult<bool>? removeResult;
  Object? renameThrows;

  /// 详情返回的歌单；[detailIds] 记录每次请求的 id（用来数刷新）。
  ServiceResult<ZtPlaylist> detailResult =
      const ServiceResult<ZtPlaylist>.ok(_realDetail);
  List<ZtPlaylist>? myPlaylistsValue;

  final List<_RenameCall> renameCalls = <_RenameCall>[];
  final List<_DescCall> descCalls = <_DescCall>[];
  final List<String> deleteCalls = <String>[];
  final List<_RemoveCall> removeCalls = <_RemoveCall>[];
  final List<String> detailIds = <String>[];
  final List<String> myPlaylistsUids = <String>[];

  @override
  Future<ServiceResult<bool>> renamePlaylist(
    String playlistId,
    String name,
  ) {
    renameCalls.add(_RenameCall(playlistId, name));
    final Object? throws = renameThrows;
    if (throws != null) return Future<ServiceResult<bool>>.error(throws);
    return Future<ServiceResult<bool>>.value(
      renameResult ?? const ServiceResult<bool>.ok(true),
    );
  }

  @override
  Future<ServiceResult<bool>> updatePlaylistDesc(
    String playlistId,
    String desc,
  ) {
    descCalls.add(_DescCall(playlistId, desc));
    return Future<ServiceResult<bool>>.value(
      descResult ?? const ServiceResult<bool>.ok(true),
    );
  }

  @override
  Future<ServiceResult<bool>> deletePlaylist(String playlistId) {
    deleteCalls.add(playlistId);
    return Future<ServiceResult<bool>>.value(
      deleteResult ?? const ServiceResult<bool>.ok(true),
    );
  }

  @override
  Future<ServiceResult<bool>> removeTracksFromPlaylist(
    String playlistId,
    List<String> trackIds,
  ) {
    removeCalls.add(_RemoveCall(playlistId, trackIds));
    return Future<ServiceResult<bool>>.value(
      removeResult ?? const ServiceResult<bool>.ok(true),
    );
  }

  @override
  Future<ServiceResult<ZtPlaylist>> playlistDetail(String id) {
    detailIds.add(id);
    return Future<ServiceResult<ZtPlaylist>>.value(detailResult);
  }

  @override
  Future<ServiceResult<List<ZtPlaylist>>> myPlaylists(String uid) {
    myPlaylistsUids.add(uid);
    return Future<ServiceResult<List<ZtPlaylist>>>.value(
      ServiceResult<List<ZtPlaylist>>.ok(
        myPlaylistsValue ?? const <ZtPlaylist>[_realDetail],
      ),
    );
  }
}

/// 账号状态假实现：`myPlaylists` 需要登录态才会真的请求。
class _FakeAccountController extends AccountController {
  _FakeAccountController(this.account);

  AccountState account;

  @override
  AccountState build() => account;
}

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

ProviderContainer _container({
  required bool available,
  _FakeWriteService? service,
  AccountState account = const AccountState(),
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      playlistActionsAvailableProvider.overrideWithValue(available),
      playlistServiceAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FakeAccountController(account)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// 把详情与我的歌单都推成「已加载」，写成功后的刷新才有迹可循。
Future<void> _prime(ProviderContainer container) async {
  await container.read(playlistDetailProvider.notifier).load('123');
  await container.read(myPlaylistsProvider.notifier).load();
}

void main() {
  group('MusicService 歌单写接口', () {
    test('renamePlaylist 走 /playlist/name/update，只要 code 200 就算成功', () async {
      final _FakeCore core = _FakeCore();
      final ServiceResult<bool> result =
          await _serviceWith(core).renamePlaylist('123', '新名字');

      expect(result.ok, isTrue);
      expect(result.value, isTrue);
      expect(core.requests, hasLength(1));
      expect(core.requests.single['endpoint'], '/playlist/name/update');
      expect(_paramsOf(core.requests.single)['id'], '123');
      expect(_paramsOf(core.requests.single)['name'], '新名字');
      expect(_paramsOf(core.requests.single).containsKey('timestamp'), isTrue);
    });

    test('renamePlaylist 会 trim 名称；业务失败带上服务端说明', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":403,"message":"无权限"}'),
      ]);
      final ServiceResult<bool> result =
          await _serviceWith(core).renamePlaylist('123', '  带空格  ');

      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, '无权限');
      expect(_paramsOf(core.requests.single)['name'], '带空格');
    });

    test('renamePlaylist 空 id / 空名都不发请求', () async {
      final _FakeCore core = _FakeCore();
      final MusicService service = _serviceWith(core);

      expect((await service.renamePlaylist('  ', '名字')).ok, isFalse);
      expect((await service.renamePlaylist('123', '   ')).ok, isFalse);
      expect(core.requests, isEmpty);
    });

    test('updatePlaylistDesc 允许空简介（清空是合法操作）', () async {
      final _FakeCore core = _FakeCore();
      final ServiceResult<bool> result =
          await _serviceWith(core).updatePlaylistDesc('123', '');

      expect(result.ok, isTrue);
      expect(core.requests.single['endpoint'], '/playlist/desc/update');
      expect(_paramsOf(core.requests.single)['desc'], '');
    });

    test('deletePlaylist 走 /playlist/delete；空 id 不发请求', () async {
      final _FakeCore core = _FakeCore();
      final MusicService service = _serviceWith(core);

      expect((await service.deletePlaylist('123')).ok, isTrue);
      expect(core.requests.single['endpoint'], '/playlist/delete');
      expect(_paramsOf(core.requests.single)['id'], '123');

      expect((await service.deletePlaylist(' ')).ok, isFalse);
      expect(core.requests, hasLength(1));
    });

    test('removeTracksFromPlaylist 用 op=del 并逗号拼接曲目 id', () async {
      final _FakeCore core = _FakeCore();
      final ServiceResult<bool> result = await _serviceWith(core)
          .removeTracksFromPlaylist('123', <String>['9001', ' ', '9002']);

      expect(result.ok, isTrue);
      expect(core.requests.single['endpoint'], '/playlist/tracks');
      final Map<String, dynamic> params = _paramsOf(core.requests.single);
      expect(params['op'], 'del');
      expect(params['pid'], '123');
      expect(params['tracks'], '9001,9002');
    });

    test('removeTracksFromPlaylist 空列表不发请求', () async {
      final _FakeCore core = _FakeCore();
      final MusicService service = _serviceWith(core);

      expect((await service.removeTracksFromPlaylist('123', <String>[])).ok,
          isFalse);
      expect((await service.removeTracksFromPlaylist('', <String>['9001'])).ok,
          isFalse);
      expect(core.requests, isEmpty);
    });

    test('核心抛异常时收拢成 fail，不外抛', () async {
      final MusicService service = MusicService(
        client: NcmClient(
          transport: ApiTransport(
            coreRequest: (Map<String, dynamic> request) =>
                throw StateError('boom'),
          ),
        ),
      );

      final ServiceResult<bool> result =
          await service.renamePlaylist('123', '新名字');
      expect(result.ok, isFalse);
      expect(result.error, contains('boom'));
    });

    test('传输失败（ok=false）也返回 fail 并带 error', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(status: 500, ok: false, error: 'gateway down'),
      ]);
      final ServiceResult<bool> result =
          await _serviceWith(core).deletePlaylist('123');

      expect(result.ok, isFalse);
      expect(result.error, 'gateway down');
      expect(result.status, 500);
    });
  });

  group('PlaylistWriteActions', () {
    test('核不可用时四个动作都是 offline，一个请求都不发', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: false, service: service, account: _loggedIn);
      await _prime(container);
      final int detailCalls = service.detailIds.length;

      final PlaylistWriteActions actions =
          container.read(playlistWriteActionsProvider);
      expect((await actions.rename('123', '新名字')).offline, isTrue);
      expect((await actions.updateDesc('123', '新简介')).offline, isTrue);
      expect((await actions.removeTracks('123', <String>['9001'])).offline,
          isTrue);
      expect((await actions.delete('123')).offline, isTrue);

      expect(service.renameCalls, isEmpty);
      expect(service.descCalls, isEmpty);
      expect(service.removeCalls, isEmpty);
      expect(service.deleteCalls, isEmpty);
      // offline 也算 ok，但不能顺手触发任何刷新（_prime 里的首拉不算在内）。
      expect(service.detailIds, hasLength(detailCalls));
      expect(service.myPlaylistsUids, isEmpty);
    });

    test('rename 成功：按 id 改名，并重拉详情与我的歌单', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).rename('123', ' 新名字 ');

      expect(result.ok, isTrue);
      expect(result.offline, isFalse);
      expect(result.error, isNull);
      expect(result.playlistId, '123');
      expect(service.renameCalls.single.playlistId, '123');
      expect(service.renameCalls.single.name, '新名字');
      // _prime 各拉一次 + 成功后各刷新一次。
      expect(service.detailIds, <String>['123', '123']);
      expect(service.myPlaylistsUids, <String>['42', '42']);
    });

    test('rename 空名不发请求', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).rename('123', '   ');

      expect(result.ok, isFalse);
      expect(result.error, '歌单名称不能为空');
      expect(service.renameCalls, isEmpty);
    });

    test('详情没加载过 / 不是同一个歌单时不重拉详情', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      // 详情拉的是别的歌单，列表也还没加载过。
      await container.read(playlistDetailProvider.notifier).load('999');

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).rename('123', '新名字');

      expect(result.ok, isTrue);
      expect(service.detailIds, <String>['999']);
      expect(service.myPlaylistsUids, isEmpty);
    });

    test('updateDesc 成功：空串也会发（清空简介），并发的是 desc 端点', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);

      final ActionResult result = await container
          .read(playlistWriteActionsProvider)
          .updateDesc('123', '');

      expect(result.ok, isTrue);
      expect(service.descCalls.single.playlistId, '123');
      expect(service.descCalls.single.desc, '');
      expect(service.detailIds, <String>['123', '123']);
    });

    test('removeTracks 成功：剔掉空白 id，刷新一次详情', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);

      final ActionResult result = await container
          .read(playlistWriteActionsProvider)
          .removeTracks('123', <String>['9001', '  ']);

      expect(result.ok, isTrue);
      expect(result.playlistId, '123');
      expect(service.removeCalls.single.trackIds, <String>['9001']);
      expect(service.detailIds, <String>['123', '123']);
    });

    test('removeTracks 一个有效 id 都没有时失败且不请求', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);

      final ActionResult result = await container
          .read(playlistWriteActionsProvider)
          .removeTracks('123', <String>['', '  ']);

      expect(result.ok, isFalse);
      expect(result.error, '缺少歌曲 id');
      expect(service.removeCalls, isEmpty);
      expect(service.detailIds, hasLength(1));
    });

    test('写失败：返回 error 且不刷新', () async {
      final _FakeWriteService service = _FakeWriteService()
        ..renameResult = const ServiceResult<bool>.fail('无权限', status: 403);
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).rename('123', '新名字');

      expect(result.ok, isFalse);
      expect(result.offline, isFalse);
      expect(result.error, '无权限');
      expect(result.playlistId, isNull);
      expect(service.detailIds, hasLength(1));
      expect(service.myPlaylistsUids, hasLength(1));
    });

    test('假服务抛异常时收拢成 fail，不抛出', () async {
      final _FakeWriteService service = _FakeWriteService()
        ..renameThrows = StateError('boom');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).rename('123', '新名字');

      expect(result.ok, isFalse);
      expect(result.error, contains('请求失败'));
      expect(service.detailIds, hasLength(1));
    });

    test('详情重拉失败也不影响写操作的结果', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);
      service.detailResult =
          const ServiceResult<ZtPlaylist>.fail('详情接口挂了');

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).rename('123', '新名字');

      expect(result.ok, isTrue);
      expect(service.detailIds, <String>['123', '123']);
      // 重拉失败保留上一次拿到的详情，页面不会突然空掉。
      expect(container.read(playlistDetailProvider).detail, isNotNull);
    });

    test('delete 成功：清详情、退出该歌单并回资料库', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);
      container.read(activeViewProvider.notifier).state = ZtView.explore;
      container.read(openedPlaylistProvider.notifier).state = _realDetail;

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).delete('123');

      expect(result.ok, isTrue);
      expect(service.deleteCalls, <String>['123']);
      expect(container.read(playlistDetailProvider).detail, isNull);
      expect(container.read(playlistDetailProvider).loaded, isFalse);
      expect(container.read(openedPlaylistProvider), isNull);
      expect(container.read(activeViewProvider), ZtView.library);
      expect(service.myPlaylistsUids, <String>['42', '42']);
    });

    test('delete 成功但打开的是别的歌单时不动导航', () async {
      final _FakeWriteService service = _FakeWriteService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      container.read(openedPlaylistProvider.notifier).state = _passedFakeId;
      container.read(activeViewProvider.notifier).state = ZtView.explore;

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).delete('123');

      expect(result.ok, isTrue);
      expect(container.read(openedPlaylistProvider), isNotNull);
      expect(container.read(activeViewProvider), ZtView.explore);
    });

    test('delete 失败：状态原样保留', () async {
      final _FakeWriteService service = _FakeWriteService()
        ..deleteResult = const ServiceResult<bool>.fail('删除失败');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      await _prime(container);
      container.read(openedPlaylistProvider.notifier).state = _realDetail;

      final ActionResult result =
          await container.read(playlistWriteActionsProvider).delete('123');

      expect(result.ok, isFalse);
      expect(result.error, '删除失败');
      expect(container.read(playlistDetailProvider).detail, isNotNull);
      expect(container.read(openedPlaylistProvider), isNotNull);
      expect(service.myPlaylistsUids, hasLength(1));
    });
  });

  group('歌单详情页写操作', () {
    Widget wrap(List<Override> overrides, Widget page) {
      return ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: buildZtTheme(Brightness.dark),
          home: Scaffold(body: page),
        ),
      );
    }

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

    // 工具栏的搜索框也是 TextField，必须把输入框限定在编辑弹窗里。
    Finder dialogField(int index) => find
        .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
        .at(index);

    Future<void> drainSnackBar(WidgetTester tester) async {
      // 默认 SnackBar 时长 4s，等 5s 再断言消失。
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }

    testWidgets('真实歌单改名：走 renamePlaylist 并提示已保存', (tester) async {
      useTallViewport(tester);
      final _FakeWriteService service = _FakeWriteService();
      await tester.pumpWidget(
        wrap(
          <Override>[
            playlistServiceAvailableProvider.overrideWithValue(true),
            playlistActionsAvailableProvider.overrideWithValue(true),
            musicServiceProvider.overrideWithValue(service),
          ],
          const PlaylistPage(playlist: _passedReal),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('真实歌单'), findsOneWidget);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(0), '改过的名字');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(service.renameCalls.single.playlistId, '123');
      expect(service.renameCalls.single.name, '改过的名字');
      // 只动过名称就不该碰简介端点。
      expect(service.descCalls, isEmpty);
      // 写成功后强制重拉一次详情（首拉 + 刷新）。
      expect(service.detailIds, <String>['123', '123']);
      expect(find.text('已保存'), findsOneWidget);
      expect(find.text('改过的名字'), findsWidgets);
      await drainSnackBar(tester);
    });

    testWidgets('真实歌单只改简介：走 updatePlaylistDesc', (tester) async {
      useTallViewport(tester);
      final _FakeWriteService service = _FakeWriteService();
      await tester.pumpWidget(
        wrap(
          <Override>[
            playlistServiceAvailableProvider.overrideWithValue(true),
            playlistActionsAvailableProvider.overrideWithValue(true),
            musicServiceProvider.overrideWithValue(service),
          ],
          const PlaylistPage(playlist: _passedReal),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(1), '新的歌单简介');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(service.renameCalls, isEmpty);
      expect(service.descCalls.single.playlistId, '123');
      expect(service.descCalls.single.desc, '新的歌单简介');
      expect(find.text('已保存'), findsOneWidget);
      await drainSnackBar(tester);
    });

    testWidgets('核不可用时改名保持演示：不发请求，只改本地', (tester) async {
      useTallViewport(tester);
      final _FakeWriteService service = _FakeWriteService();
      await tester.pumpWidget(
        wrap(
          <Override>[
            playlistServiceAvailableProvider.overrideWithValue(false),
            playlistActionsAvailableProvider.overrideWithValue(false),
            musicServiceProvider.overrideWithValue(service),
          ],
          // 演示歌单要自带曲目，页面才会渲染工具栏（「编辑」按钮）。
          const PlaylistPage(playlist: _passedFakeId),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.detailIds, isEmpty);

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(0), '本地改名');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(service.renameCalls, isEmpty);
      expect(service.descCalls, isEmpty);
      expect(find.text('本地改名'), findsOneWidget);
    });

    testWidgets('非数字 id 的歌单即使详情已加载也不发写请求', (tester) async {
      useTallViewport(tester);
      final _FakeWriteService service = _FakeWriteService();
      await tester.pumpWidget(
        wrap(
          <Override>[
            playlistServiceAvailableProvider.overrideWithValue(true),
            playlistActionsAvailableProvider.overrideWithValue(true),
            musicServiceProvider.overrideWithValue(service),
          ],
          const PlaylistPage(playlist: _passedFakeId),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(0), '随便改');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(service.renameCalls, isEmpty);
      expect(service.descCalls, isEmpty);
      expect(find.text('随便改'), findsOneWidget);
    });

    testWidgets('真实歌单多选后删除：走 removeTracksFromPlaylist', (tester) async {
      useTallViewport(tester);
      final _FakeWriteService service = _FakeWriteService();
      await tester.pumpWidget(
        wrap(
          <Override>[
            playlistServiceAvailableProvider.overrideWithValue(true),
            playlistActionsAvailableProvider.overrideWithValue(true),
            musicServiceProvider.overrideWithValue(service),
          ],
          const PlaylistPage(playlist: _passedReal),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('多选'));
      await tester.pumpAndSettle();
      expect(find.text('多选模式：点歌曲行选中，再点取消'), findsOneWidget);

      // 未选中就点删除：只提示，不发请求。
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(service.removeCalls, isEmpty);
      expect(find.text('先点歌曲行选中，再删除'), findsOneWidget);
      await drainSnackBar(tester);

      await tester.tap(find.text('真实曲目一'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 首'), findsOneWidget);

      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(service.removeCalls.single.playlistId, '123');
      expect(service.removeCalls.single.trackIds, <String>['9001']);
      expect(find.text('已移除 1 首歌曲'), findsOneWidget);
      expect(find.text('已选 1 首'), findsNothing);
      await drainSnackBar(tester);
    });

    testWidgets('操作面板的删除：确认后真的删歌单并退出详情', (tester) async {
      useTallViewport(tester);
      final _FakeWriteService service = _FakeWriteService();
      bool backed = false;
      await tester.pumpWidget(
        wrap(
          <Override>[
            playlistServiceAvailableProvider.overrideWithValue(true),
            playlistActionsAvailableProvider.overrideWithValue(true),
            musicServiceProvider.overrideWithValue(service),
          ],
          PlaylistPage(
            playlist: _passedReal,
            onBack: () => backed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      // 先取消：不发请求，也不退出。
      expect(find.text('删除歌单'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(service.deleteCalls, isEmpty);
      expect(backed, isFalse);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();

      expect(service.deleteCalls, <String>['123']);
      expect(find.text('已删除歌单'), findsOneWidget);
      expect(backed, isTrue);
      await drainSnackBar(tester);
    });
  });
}
