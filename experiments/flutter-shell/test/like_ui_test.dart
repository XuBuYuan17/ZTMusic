import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/player/player_surface.dart';
import 'package:zt_flutter_exp/src/features/song_menu/song_context_menu.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/player_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/shell/player_bar.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/like_providers.dart';
import 'package:zt_flutter_exp/src/state/lyric_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/widgets/pressable.dart';

/// 播放页红心与底部播放条红心的接线用例：两处都读同一份 [likeProvider]。
/// 核不可用时只做本地切换（不发请求、不弹提示），核可用时带 uid 调 `/like`、
/// 失败由控制器回滚并弹出错误提示。
const ZtTrack _track = ZtTrack(
  id: 'like-ui-1',
  title: '红心测试曲',
  artist: '测试歌手',
  album: '测试专辑',
  duration: '3:00',
  coverColors: <Color>[Color(0xFF112233), Color(0xFF445566)],
  coverLabel: '红',
);

const ZtTrack _otherTrack = ZtTrack(
  id: 'like-ui-2',
  title: '另一首',
  artist: '测试歌手',
  album: '测试专辑',
  duration: '4:00',
  coverColors: <Color>[Color(0xFF990000), Color(0xFF330000)],
  coverLabel: '另',
);

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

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

/// 假 MusicService：只覆写 like，记录调用参数；[likeResult] 非 null 表示接口失败。
class _FakeMusicService extends MusicService {
  _FakeMusicService({this.likeResult}) : super(coreRequest: _unusedCoreRequest);

  ServiceResult<bool>? likeResult;
  final List<_LikeCall> likeCalls = <_LikeCall>[];

  @override
  Future<ServiceResult<bool>> like(String id, {required bool like, String? uid}) async {
    likeCalls.add(_LikeCall(id, like, uid));
    return likeResult ?? ServiceResult<bool>.ok(true);
  }
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.fixed);

  final AccountState fixed;

  @override
  AccountState build() => fixed;
}

/// 固定队列的播放器：避开真实内核/引擎分支，只喂 UI 需要的曲目。
class _QueuePlayer extends PlayerController {
  _QueuePlayer(this.queue);

  final List<ZtTrack> queue;

  @override
  PlayerState build() => PlayerState(queue: queue, index: 0, playing: false);
}

ProviderContainer _container({
  required bool available,
  required List<ZtTrack> queue,
  _FakeMusicService? service,
  AccountState account = const AccountState(),
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      likeServiceAvailableProvider.overrideWithValue(available),
      // 红心用例不关心歌词：钉住「不可用」让播放页走演示分支、零副作用。
      lyricServiceAvailableProvider.overrideWithValue(false),
      platformProvider.overrideWithValue(TargetPlatform.windows),
      accountProvider.overrideWith(() => _FixedAccountController(account)),
      playerProvider.overrideWith(() => _QueuePlayer(queue)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Widget _app(ProviderContainer container, Widget home) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: buildZtTheme(Brightness.dark), home: home),
  );
}

/// 播放条单独渲染：给足宽度让喜欢键（≥560）与时间/音量（≥640）都出现。
Widget _playerBarHost({List<Widget> extra = const <Widget>[]}) {
  return Scaffold(
    body: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: PlayerBar.maxWidth,
          height: PlayerBar.height,
          child: const PlayerBar(),
        ),
        ...extra,
      ],
    ),
  );
}

void _useViewport(WidgetTester tester, Size size) {
  final Size originalSize = tester.view.physicalSize;
  final double originalRatio = tester.view.devicePixelRatio;
  addTearDown(() {
    tester.view.physicalSize = originalSize;
    tester.view.devicePixelRatio = originalRatio;
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
}

/// SnackBar 自带 2s 计时器，收尾要把它跑完，否则测试会留下挂起计时器。
Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(SnackBar), findsNothing);
}

/// 播放页的红心（三处布局同一时刻只渲染一个）；限定在 PlayerPage 子树内。
Finder _heartCircle() => find.descendant(
      of: find.byType(PlayerPage),
      matching: find.byWidgetPredicate(
        (Widget w) =>
            w is PlayerActionCircle &&
            (w.icon == Icons.favorite || w.icon == Icons.favorite_border),
      ),
    );

/// 播放条的红心按钮（`ZtPressable` 的语义标签就是图标文案）。
/// 限定在 PlayerBar 子树内：操作条里同名标签的按钮不算。
Finder _barHeart() => find.descendant(
      of: find.byType(PlayerBar),
      matching: find.byWidgetPredicate(
        (Widget w) =>
            w is ZtPressable &&
            (w.semanticLabel == '喜欢' || w.semanticLabel == '取消喜欢'),
      ),
    );

String _barHeartLabel(WidgetTester tester) =>
    tester.widget<ZtPressable>(_barHeart()).semanticLabel ?? '';

IconData _barHeartIcon(WidgetTester tester) => tester
    .widget<Icon>(find.descendant(of: _barHeart(), matching: find.byType(Icon)))
    .icon!;

/// 播放页红心的可见状态：图标与无障碍文案一起判，避免只看图标漏掉标签。
void _expectPageHeart(
  WidgetTester tester, {
  required IconData icon,
  required String label,
}) {
  final PlayerActionCircle heart = tester.widget<PlayerActionCircle>(_heartCircle());
  expect(heart.icon, icon, reason: '播放页红心图标');
  expect(heart.semanticLabel, label, reason: '播放页红心文案');
}

void main() {
  group('播放页红心接共享 likeProvider', () {
    testWidgets('核不可用时点击只做本地切换，不发请求也不提示', (tester) async {
      _useViewport(tester, const Size(1280, 800));
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(
        available: false,
        queue: <ZtTrack>[_track],
        service: service,
        account: _loggedIn,
      );

      await tester.pumpWidget(_app(container, const PlayerPage()));
      await tester.pump(const Duration(milliseconds: 50));
      _expectPageHeart(tester, icon: Icons.favorite_border, label: '喜欢');
      expect(container.read(likeProvider), isEmpty);

      await tester.tap(_heartCircle());
      await tester.pump();

      _expectPageHeart(tester, icon: Icons.favorite, label: '取消喜欢');
      expect(container.read(likeProvider), <String, bool>{'like-ui-1': true});
      expect(service.likeCalls, isEmpty);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(_heartCircle());
      await tester.pump();

      _expectPageHeart(tester, icon: Icons.favorite_border, label: '喜欢');
      expect(container.read(likeProvider), <String, bool>{'like-ui-1': false});
      expect(service.likeCalls, isEmpty);
    });

    testWidgets('核可用且成功：按当前曲目带 uid 调 /like，红心停在喜欢态', (tester) async {
      _useViewport(tester, const Size(1280, 800));
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(
        available: true,
        queue: <ZtTrack>[_track],
        service: service,
        account: _loggedIn,
      );

      await tester.pumpWidget(_app(container, const PlayerPage()));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(_heartCircle());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.likeCalls.length, 1);
      expect(service.likeCalls.single.id, 'like-ui-1');
      expect(service.likeCalls.single.like, isTrue);
      expect(service.likeCalls.single.uid, '42');
      _expectPageHeart(tester, icon: Icons.favorite, label: '取消喜欢');
      expect(container.read(likeProvider), <String, bool>{'like-ui-1': true});
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('核可用但失败：红心回滚原状并弹出错误提示', (tester) async {
      _useViewport(tester, const Size(1280, 800));
      final _FakeMusicService service = _FakeMusicService(
        likeResult: const ServiceResult<bool>.fail('账号未登录', status: 502),
      );
      final ProviderContainer container = _container(
        available: true,
        queue: <ZtTrack>[_track],
        service: service,
        account: _loggedIn,
      );

      await tester.pumpWidget(_app(container, const PlayerPage()));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(_heartCircle());
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.likeCalls.single.like, isTrue);
      expect(find.text('账号未登录'), findsOneWidget);
      // 回滚后覆盖项整个删掉，图标/文案回到未喜欢（不是停在乐观态）。
      expect(container.read(likeProvider), isEmpty);
      _expectPageHeart(tester, icon: Icons.favorite_border, label: '喜欢');
      expect(tester.takeException(), isNull);
      await _drainSnackBar(tester);
    });

    testWidgets('红心随共享状态刷新，切歌回退各自曲目的 liked', (tester) async {
      _useViewport(tester, const Size(1280, 800));
      final ProviderContainer container = _container(
        available: false,
        queue: <ZtTrack>[_track, _otherTrack],
      );

      await tester.pumpWidget(_app(container, const PlayerPage()));
      await tester.pump(const Duration(milliseconds: 50));
      _expectPageHeart(tester, icon: Icons.favorite_border, label: '喜欢');

      // 不经播放页点击，直接改共享状态（等价于歌曲菜单/操作条上的操作）。
      final LikeToggleResult result =
          await container.read(likeProvider.notifier).toggle(_track, desired: true);
      expect(result.ok, isTrue);
      await tester.pump();
      _expectPageHeart(tester, icon: Icons.favorite, label: '取消喜欢');

      // 切到另一首：回退该曲目自带的 liked，而不是沿用上一首的本地状态。
      container.read(playerProvider.notifier).state = PlayerState(
        queue: <ZtTrack>[_track, _otherTrack],
        index: 1,
        playing: false,
      );
      await tester.pump();
      _expectPageHeart(tester, icon: Icons.favorite_border, label: '喜欢');
      expect(container.read(likeProvider), <String, bool>{'like-ui-1': true});

      // 切回来时覆盖表仍然生效。
      container.read(playerProvider.notifier).state = PlayerState(
        queue: <ZtTrack>[_track, _otherTrack],
        index: 0,
        playing: false,
      );
      await tester.pump();
      _expectPageHeart(tester, icon: Icons.favorite, label: '取消喜欢');
    });
  });

  group('播放条红心接共享 likeProvider', () {
    testWidgets('核不可用时点击只做本地切换，不发请求也不提示', (tester) async {
      _useViewport(tester, const Size(1000, 400));
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(
        available: false,
        queue: <ZtTrack>[_track],
        service: service,
        account: _loggedIn,
      );

      await tester.pumpWidget(_app(container, _playerBarHost()));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_barHeartLabel(tester), '喜欢');
      expect(_barHeartIcon(tester), Icons.favorite_border);

      await tester.tap(_barHeart());
      await tester.pump();

      expect(_barHeartLabel(tester), '取消喜欢');
      expect(_barHeartIcon(tester), Icons.favorite);
      expect(container.read(likeProvider), <String, bool>{'like-ui-1': true});
      expect(service.likeCalls, isEmpty);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(_barHeart());
      await tester.pump();

      expect(_barHeartLabel(tester), '喜欢');
      expect(_barHeartIcon(tester), Icons.favorite_border);
      expect(service.likeCalls, isEmpty);
    });

    testWidgets('核可用且成功：按当前曲目带 uid 调 /like', (tester) async {
      _useViewport(tester, const Size(1000, 400));
      final _FakeMusicService service = _FakeMusicService();
      final ProviderContainer container = _container(
        available: true,
        queue: <ZtTrack>[_track],
        service: service,
        account: _loggedIn,
      );

      await tester.pumpWidget(_app(container, _playerBarHost()));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(_barHeart());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.likeCalls.length, 1);
      expect(service.likeCalls.single.id, 'like-ui-1');
      expect(service.likeCalls.single.like, isTrue);
      expect(service.likeCalls.single.uid, '42');
      expect(_barHeartLabel(tester), '取消喜欢');
      expect(_barHeartIcon(tester), Icons.favorite);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('核可用但失败：红心回滚原状并弹出错误提示', (tester) async {
      _useViewport(tester, const Size(1000, 400));
      final _FakeMusicService service = _FakeMusicService(
        likeResult: const ServiceResult<bool>.fail('账号未登录', status: 502),
      );
      final ProviderContainer container = _container(
        available: true,
        queue: <ZtTrack>[_track],
        service: service,
        account: _loggedIn,
      );

      await tester.pumpWidget(_app(container, _playerBarHost()));
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(_barHeart());
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.likeCalls.single.like, isTrue);
      expect(find.text('账号未登录'), findsOneWidget);
      expect(container.read(likeProvider), isEmpty);
      expect(_barHeartLabel(tester), '喜欢');
      expect(_barHeartIcon(tester), Icons.favorite_border);
      expect(tester.takeException(), isNull);
      await _drainSnackBar(tester);
    });

    testWidgets('播放条与歌曲操作条共用同一份喜欢状态', (tester) async {
      _useViewport(tester, const Size(1000, 400));
      final ProviderContainer container = _container(
        available: false,
        queue: <ZtTrack>[_track],
      );

      await tester.pumpWidget(
        _app(container, _playerBarHost(extra: <Widget>[const SongContextStrip(track: _track)])),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('喜欢'), findsOneWidget);

      await tester.tap(_barHeart());
      await tester.pump();

      // 播放条的点击直接反映到操作条文案上：同一份覆盖表，不再是两套本地状态。
      expect(find.text('已喜欢'), findsOneWidget);
      expect(find.text('喜欢'), findsNothing);
      expect(container.read(likeProvider), <String, bool>{'like-ui-1': true});
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
