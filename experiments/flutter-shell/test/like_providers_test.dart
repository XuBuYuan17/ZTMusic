import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart' show ApiTransport;
import 'package:zt_flutter_exp/src/api/ncm_client.dart' show NcmClient;
import 'package:zt_flutter_exp/src/features/song_menu/song_context_menu.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/like_providers.dart';
import 'package:zt_flutter_exp/src/state/liked_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtTrack _track = ZtTrack(
  id: 'like-1',
  title: '喜欢测试曲',
  artist: '测试歌手',
  album: '测试专辑',
  duration: '3:00',
  coverColors: <Color>[Color(0xFF112233), Color(0xFF445566)],
  coverLabel: '喜',
);

const ZtTrack _likedTrack = ZtTrack(
  id: 'like-2',
  title: '已喜欢曲',
  artist: '测试歌手',
  album: '测试专辑',
  duration: '4:00',
  coverColors: <Color>[Color(0xFF990000), Color(0xFF330000)],
  coverLabel: '已',
  liked: true,
);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'cookie': null,
    'error': 'unused',
  };
}

class _LikeCall {
  _LikeCall(this.id, this.like, this.uid);

  final String id;
  final bool like;
  final String? uid;
}

/// 假 MusicService：只覆写 like（可选覆写 likelist），记录调用参数。
class _FakeMusicService extends MusicService {
  _FakeMusicService({
    this.likeResult,
    this.likeGate,
  }) : super(coreRequest: _unusedCoreRequest);

  /// like 的返回；null 表示成功。
  ServiceResult<bool>? likeResult;

  /// 非 null 时 like 挂起等它完成（用来制造「在途请求」）。
  Completer<ServiceResult<bool>>? likeGate;

  /// 非 null 时 like 直接抛出该异常（模拟传输层炸掉）。
  Object? likeThrows;

  /// likelist 返回的 id 列表（用于「刷新喜欢页」断言）。
  List<String> likelistIds = <String>[];

  final List<_LikeCall> likeCalls = <_LikeCall>[];
  final List<String> likelistUids = <String>[];

  @override
  Future<ServiceResult<bool>> like(
    String id, {
    required bool like,
    String? uid,
  }) async {
    likeCalls.add(_LikeCall(id, like, uid));
    final Object? throws = likeThrows;
    if (throws != null) throw throws;
    final Completer<ServiceResult<bool>>? gate = likeGate;
    if (gate != null) return gate.future;
    return likeResult ?? ServiceResult<bool>.ok(true);
  }

  @override
  Future<ServiceResult<List<String>>> likelist(String uid) {
    likelistUids.add(uid);
    return Future<ServiceResult<List<String>>>.value(
      ServiceResult<List<String>>.ok(likelistIds),
    );
  }

  @override
  Future<ServiceResult<List<ZtTrack>>> songDetail(List<String> ids) {
    return Future<ServiceResult<List<ZtTrack>>>.value(
      ServiceResult<List<ZtTrack>>.ok(const <ZtTrack>[]),
    );
  }
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.fixed);

  final AccountState fixed;

  @override
  AccountState build() => fixed;
}

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

ProviderContainer _container({
  required bool available,
  _FakeMusicService? service,
  AccountState account = const AccountState(),
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      likeServiceAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FixedAccountController(account)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// 假核心：记录入参并按顺序回灌预置响应。
class _FakeCore {
  _FakeCore(this.responses);

  final List<Map<String, dynamic>> responses;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final int index = requests.length - 1;
    return index < responses.length ? responses[index] : responses.last;
  }
}

Map<String, dynamic> _coreResponse({String body = '{"code":200}', int status = 200}) {
  return <String, dynamic>{
    'ok': true,
    'status': status,
    'body': body,
    'cookie': null,
    'error': null,
  };
}

MusicService _serviceWith(_FakeCore core) {
  return MusicService(
    client: NcmClient(
      transport: ApiTransport(coreRequest: core.handle),
    ),
  );
}

/// 只负责打开歌曲菜单面板的宿主（`showSongContextMenu` 需要现成的 Navigator）。
class _MenuLauncher extends StatelessWidget {
  const _MenuLauncher();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: TextButton(
        onPressed: () => showSongContextMenu(context, track: _track),
        child: const Text('打开菜单'),
      ),
    );
  }
}

void main() {
  group('LikeController', () {
    test('核不可用时只在本地切换，不发任何请求', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: false, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      final LikeToggleResult liked = await controller.toggle(_track);
      expect(liked.ok, isTrue);
      expect(liked.liked, isTrue);
      expect(liked.offline, isTrue);
      expect(liked.error, isNull);
      expect(container.read(likeProvider), <String, bool>{'like-1': true});
      expect(controller.isLiked(_track), isTrue);
      expect(service.likeCalls, isEmpty);

      final LikeToggleResult unlike = await controller.toggle(_track);
      expect(unlike.liked, isFalse);
      expect(unlike.offline, isTrue);
      expect(container.read(likeProvider), <String, bool>{'like-1': false});
      expect(service.likeCalls, isEmpty);
    });

    test('isLiked 在没有覆盖时回退 track.liked', () {
      final ProviderContainer container = _container(available: false);
      final LikeController controller = container.read(likeProvider.notifier);
      expect(controller.isLiked(_track), isFalse);
      expect(controller.isLiked(_likedTrack), isTrue);
      expect(container.read(likeProvider), isEmpty);
    });

    test('核可用且成功：带 uid 调 /like，状态保持，取消喜欢同样带上参数', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(
        available: true,
        service: service,
        account: _loggedIn,
      );
      final LikeController controller = container.read(likeProvider.notifier);

      final LikeToggleResult result = await controller.toggle(_track);
      expect(result.ok, isTrue);
      expect(result.liked, isTrue);
      expect(result.offline, isFalse);
      expect(service.likeCalls.length, 1);
      expect(service.likeCalls.single.id, 'like-1');
      expect(service.likeCalls.single.like, isTrue);
      expect(service.likeCalls.single.uid, '42');
      expect(container.read(likeProvider), <String, bool>{'like-1': true});

      final LikeToggleResult second = await controller.toggle(_track);
      expect(second.ok, isTrue);
      expect(second.liked, isFalse);
      expect(service.likeCalls.length, 2);
      expect(service.likeCalls.last.like, isFalse);
      expect(service.likeCalls.last.uid, '42');
      expect(container.read(likeProvider), <String, bool>{'like-1': false});
    });

    test('desired 指定目标状态；未登录（uid 空）时不带 uid 请求', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(available: true, service: service);
      final LikeController controller = container.read(likeProvider.notifier);

      final LikeToggleResult result =
          await controller.toggle(_likedTrack, desired: true);
      expect(result.ok, isTrue);
      expect(result.liked, isTrue);
      expect(service.likeCalls.single.like, isTrue);
      expect(service.likeCalls.single.uid, isNull);
      // 目标状态与当前一致时仍然落库覆盖，避免 UI 与实际状态背离。
      expect(controller.isLiked(_likedTrack), isTrue);
    });

    test('核可用但失败：回滚覆盖表并返回 error', () async {
      final _FakeMusicService service = _FakeMusicService(
        likeResult: const ServiceResult<bool>.fail('账号未登录', status: 502),
      );
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      final LikeToggleResult result = await controller.toggle(_track);
      expect(result.ok, isFalse);
      expect(result.liked, isFalse);
      expect(result.error, '账号未登录');
      // 原本没有覆盖项 → 删掉 key，回退 track.liked。
      expect(container.read(likeProvider), isEmpty);
      expect(controller.isLiked(_track), isFalse);

      final LikeToggleResult likedFail = await controller.toggle(_likedTrack);
      expect(likedFail.ok, isFalse);
      expect(likedFail.liked, isTrue);
      expect(container.read(likeProvider), isEmpty);
      expect(controller.isLiked(_likedTrack), isTrue);
    });

    test('失败时回滚到既有的覆盖值', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      expect((await controller.toggle(_track)).ok, isTrue);
      expect(container.read(likeProvider), <String, bool>{'like-1': true});

      service.likeResult = const ServiceResult<bool>.fail('网络异常', status: 0);
      final LikeToggleResult failed = await controller.toggle(_track);
      expect(failed.ok, isFalse);
      expect(failed.error, '网络异常');
      expect(container.read(likeProvider), <String, bool>{'like-1': true});
      expect(controller.isLiked(_track), isTrue);
    });

    test('请求异常也收拢成失败，不抛出', () async {
      final _FakeMusicService service = _FakeMusicService()
        ..likeThrows = StateError('boom');
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      final LikeToggleResult result = await controller.toggle(_track);
      expect(result.ok, isFalse);
      expect(result.error, contains('boom'));
      expect(container.read(likeProvider), isEmpty);
    });

    test('同一首歌请求在途时不重复发请求', () async {
      final _FakeMusicService service =
          _FakeMusicService(likeGate: Completer<ServiceResult<bool>>());
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      final Future<LikeToggleResult> first = controller.toggle(_track);
      final LikeToggleResult reentered = await controller.toggle(_track);
      expect(reentered.ok, isTrue);
      // 返回当前（乐观）状态，不触发第二次请求。
      expect(reentered.liked, isTrue);
      expect(service.likeCalls.length, 1);

      service.likeGate!.complete(ServiceResult<bool>.ok(true));
      final LikeToggleResult result = await first;
      expect(result.ok, isTrue);
      expect(result.liked, isTrue);
      expect(service.likeCalls.length, 1);

      // 在途结束后可以再次切换。
      service.likeGate = null;
      final LikeToggleResult third = await controller.toggle(_track);
      expect(third.liked, isFalse);
      expect(service.likeCalls.length, 2);
    });

    test('不同歌曲互不阻塞', () async {
      final _FakeMusicService service =
          _FakeMusicService(likeGate: Completer<ServiceResult<bool>>());
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      final Future<LikeToggleResult> first = controller.toggle(_track);
      final Future<LikeToggleResult> second = controller.toggle(_likedTrack);
      // 两次请求都已在途（共用同一门控），互不阻塞
      expect(service.likeCalls.length, 2);

      service.likeGate!.complete(ServiceResult<bool>.ok(true));
      expect((await first).ok, isTrue);
      expect((await second).ok, isTrue);
      expect(container.read(likeProvider), <String, bool>{
        'like-1': true,
        'like-2': false,
      });
    });

    test('喜欢成功后只在喜欢列表已加载过时重取', () async {
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container =
          _container(available: true, service: service, account: _loggedIn);
      final LikeController controller = container.read(likeProvider.notifier);

      await controller.toggle(_track);
      await Future<void>.delayed(Duration.zero);
      expect(service.likelistUids, isEmpty);

      await container.read(likedProvider.notifier).load();
      expect(service.likelistUids, <String>['42']);

      await controller.toggle(_likedTrack);
      await Future<void>.delayed(Duration.zero);
      expect(service.likelistUids, <String>['42', '42']);
    });
  });

  group('MusicService.like', () {
    test('无 uid 走 /like，带 uid 走 /song/like，code 200 返回 ok(true)', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"message":"ok","id":123}'),
        _coreResponse(body: '{"code":200}'),
      ]);
      final MusicService service = _serviceWith(core);

      final ServiceResult<bool> plain =
          await service.like('123', like: true);
      expect(plain.ok, isTrue);
      expect(plain.value, isTrue);
      expect(plain.error, isNull);
      expect(plain.status, 200);

      final ServiceResult<bool> withUid =
          await service.like('456', like: false, uid: '42');
      expect(withUid.ok, isTrue);

      expect(core.requests[0]['endpoint'], '/like');
      final Map<String, dynamic> first =
          core.requests[0]['params'] as Map<String, dynamic>;
      expect(first['id'], '123');
      expect(first['like'], isTrue);
      expect(first['timestamp'], isA<int>());

      expect(core.requests[1]['endpoint'], '/song/like');
      final Map<String, dynamic> second =
          core.requests[1]['params'] as Map<String, dynamic>;
      expect(second['id'], '456');
      expect(second['uid'], '42');
      expect(second['like'], isFalse);
    });

    test('业务 code 非 200 时返回 fail 并带服务端说明', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":502,"message":"需要登录"}'),
      ]);
      final MusicService service = _serviceWith(core);

      final ServiceResult<bool> result = await service.like('1', like: true);
      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, '需要登录');
    });

    test('核心不可用（传输失败）时返回 fail 不抛出', () async {
      final MusicService service = MusicService(coreRequest: _coreUnavailable);

      final ServiceResult<bool> result = await service.like('1', like: false);
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
      expect(result.value, isNull);
    });
  });

  group('歌曲菜单与操作条', () {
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
          likeServiceAvailableProvider.overrideWithValue(available),
          accountProvider.overrideWith(() => _FixedAccountController(account)),
          if (service != null) musicServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: buildZtTheme(Brightness.dark),
          home: Scaffold(body: child),
        ),
      );
    }

    // SnackBar 自带 2s 计时器，收尾要把它跑完，否则测试会留下挂起计时器。
    Future<void> drainSnackBar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }

    testWidgets('操作条：核不可用时点击喜欢本地切换并标「演示」', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService();
      await tester.pumpWidget(
        wrap(
          available: false,
          service: service,
          account: _loggedIn,
          child: const SongContextStrip(track: _track),
        ),
      );
      expect(find.text('喜欢'), findsOneWidget);

      await tester.tap(find.text('喜欢'));
      await tester.pumpAndSettle();
      expect(find.text('已喜欢'), findsOneWidget);
      expect(find.text('已喜欢「喜欢测试曲」（演示）'), findsOneWidget);
      expect(service.likeCalls, isEmpty);
      await drainSnackBar(tester);

      await tester.tap(find.text('已喜欢'));
      await tester.pumpAndSettle();
      expect(find.text('喜欢'), findsOneWidget);
      expect(find.text('已取消喜欢（演示）'), findsOneWidget);
      expect(service.likeCalls, isEmpty);
      await drainSnackBar(tester);
    });

    testWidgets('操作条：请求失败时回滚状态并提示错误', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService(
        likeResult: const ServiceResult<bool>.fail('账号未登录', status: 502),
      );
      await tester.pumpWidget(
        wrap(
          available: true,
          service: service,
          account: _loggedIn,
          child: const SongContextStrip(track: _track),
        ),
      );

      await tester.tap(find.text('喜欢'));
      await tester.pumpAndSettle();
      expect(service.likeCalls.length, 1);
      expect(service.likeCalls.single.like, isTrue);
      expect(service.likeCalls.single.uid, '42');
      // 回滚后仍是未喜欢，提示的是接口错误而不是成功文案。
      expect(find.text('喜欢'), findsOneWidget);
      expect(find.text('账号未登录'), findsOneWidget);
      expect(find.text('已喜欢「喜欢测试曲」'), findsNothing);
      expect(tester.takeException(), isNull);
      await drainSnackBar(tester);
    });

    testWidgets('菜单：点击「喜欢」行就地切换、菜单不关闭', (tester) async {
      useTallViewport(tester);
      final _FakeMusicService service = _FakeMusicService();
      await tester.pumpWidget(
        wrap(available: false, service: service, account: _loggedIn, child: const _MenuLauncher()),
      );

      await tester.tap(find.text('打开菜单'));
      await tester.pumpAndSettle();
      expect(find.text('歌曲操作'), findsOneWidget);
      expect(find.text('喜欢'), findsOneWidget);

      await tester.tap(find.text('喜欢'));
      await tester.pumpAndSettle();
      expect(find.text('取消喜欢'), findsOneWidget);
      expect(find.text('已喜欢「喜欢测试曲」（演示）'), findsOneWidget);
      expect(service.likeCalls, isEmpty);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      await drainSnackBar(tester);
    });

    testWidgets('菜单与操作条共用同一份喜欢状态', (tester) async {
      useTallViewport(tester);
      await tester.pumpWidget(
        wrap(
          available: false,
          account: _loggedIn,
          child: ListView(
            children: const <Widget>[
              SongContextStrip(track: _track),
              _MenuLauncher(),
            ],
          ),
        ),
      );

      // 先在操作条上喜欢，再打开菜单：菜单行应当已经是「取消喜欢」。
      await tester.tap(find.text('喜欢'));
      await tester.pumpAndSettle();
      expect(find.text('已喜欢'), findsOneWidget);
      await drainSnackBar(tester);

      await tester.tap(find.text('打开菜单'));
      await tester.pumpAndSettle();
      expect(find.text('取消喜欢'), findsOneWidget);
      expect(find.text('已取消喜欢'), findsNothing);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
    });
  });
}

Map<String, dynamic> _coreUnavailable(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'cookie': null,
    'error': 'zt_core unavailable',
  };
}
