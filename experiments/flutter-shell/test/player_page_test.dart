import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/player/player_surface.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/player_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/lyric_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

/// 演示歌词分支的用例：显式钉住「真实歌词接口不可用」，不依赖 zt_core.dll 是否在磁盘上。
Widget _wrap({TargetPlatform platform = TargetPlatform.windows}) => ProviderScope(
      overrides: [
        platformProvider.overrideWithValue(platform),
        lyricServiceAvailableProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: const PlayerPage(),
      ),
    );

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假歌词服务：记录请求 id，返回固定 LRC。
class _FakeLyricService extends MusicService {
  _FakeLyricService({this.payload, this.failWith}) : super(coreRequest: _unusedCoreRequest);

  final ZtLyric? payload;
  final String? failWith;
  final List<String> requestedIds = <String>[];

  @override
  Future<ServiceResult<ZtLyric>> lyricWithTranslation(String id) {
    requestedIds.add(id);
    final String? error = failWith;
    if (error != null) {
      return Future<ServiceResult<ZtLyric>>.value(ServiceResult<ZtLyric>.fail(error));
    }
    return Future<ServiceResult<ZtLyric>>.value(
        ServiceResult<ZtLyric>.ok(payload ?? const ZtLyric(lrc: '')));
  }
}

/// 队列里放一首「真实数字 id」的曲目，才能触发歌词请求这条分支。
class _NumericTrackPlayer extends PlayerController {
  @override
  PlayerState build() {
    return PlayerState(
      queue: <ZtTrack>[
        const ZtTrack(
          id: '123456789',
          title: '真实曲',
          artist: '真实者',
          album: '真实专',
          duration: '3:00',
          coverColors: <Color>[Color(0xFF123456), Color(0xFF654321)],
          coverLabel: '真',
        ),
      ],
      index: 0,
      playing: false,
    );
  }
}

Widget _wrapRealLyric({
  required MusicService service,
  TargetPlatform platform = TargetPlatform.windows,
}) {
  return ProviderScope(
    overrides: <Override>[
      platformProvider.overrideWithValue(platform),
      lyricServiceAvailableProvider.overrideWithValue(true),
      musicServiceProvider.overrideWithValue(service),
      playerProvider.overrideWith(() => _NumericTrackPlayer()),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const PlayerPage(),
    ),
  );
}

void main() {
  testWidgets('桌面播放页渲染双栏：封面信息、歌词、译文、音质标与来源', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap());
    await tester.pump(const Duration(milliseconds: 50));

    // 原版桌面（PCPlayer）没有左上「正在播放」小标，收起走顶部居中把手。
    expect(find.text('正在播放'), findsNothing);
    expect(find.text('夜航'), findsWidgets);
    expect(find.text('林间信'), findsOneWidget);
    expect(find.text('风从海面吹过来'), findsOneWidget);
    expect(find.text('The wind blows in from the sea'), findsOneWidget);
    expect(find.text('歌词来源：演示数据'), findsOneWidget);
    // 进度条时间行中段的音质微标（原版 `.pb-quality`）。
    expect(find.text('标准'), findsOneWidget);
    expect(find.byIcon(Icons.subtitles_outlined), findsOneWidget);
    expect(find.byIcon(Icons.tune), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsWidgets);
    // 控制行队列键对照原版 `Icon name="list"`（横线组），不再是 queue_music。
    expect(find.byIcon(Icons.notes), findsOneWidget);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
  });

  testWidgets('播放推进进度，点击歌词行 seek 到该行时间，暂停停住', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap());
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('-4:00'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 5, milliseconds: 100));
    expect(find.text('0:05'), findsOneWidget);

    await tester.tap(find.text('路口的灯还亮着'));
    await tester.pump(const Duration(milliseconds: 50));
    // 进度条当前时间与第 3 行歌词右侧的时间标记同为 0:48（间奏节点占位后行序更靠上，
    // 这里选可点范围内的一行，验证「点行 → seek 到该行时间」的行为不变）。
    expect(find.text('0:48'), findsWidgets);
    expect(find.textContaining('-3:1'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
  });

  testWidgets('移动布局点「词」进入歌词模式并渲染歌词', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(platform: TargetPlatform.android));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('词'), findsOneWidget);
    expect(find.text('夜航'), findsOneWidget);
    expect(find.text('风从海面吹过来'), findsNothing);

    await tester.tap(find.text('词'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('风从海面吹过来'), findsOneWidget);
    expect(find.text('歌词来源：演示数据'), findsOneWidget);
  });

  testWidgets('移动端封面↔歌词模式走飞行过渡，结束后只剩一层', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(platform: TargetPlatform.android));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(PlayerCover), findsOneWidget);

    await tester.tap(find.text('词'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // 过渡中：源封面占位 + 头部目标占位 + 飞行层，三份同时在树里。
    expect(find.byType(PlayerCover), findsNWidgets(3));
    expect(find.text('风从海面吹过来'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(); // 等动画收尾的 setState 生效
    expect(find.byType(PlayerCover), findsOneWidget);
    expect(find.text('词'), findsNothing);

    // 点头部返回普通模式：同样有过渡，最终回到单层。
    await tester.tap(find.text('夜航'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PlayerCover), findsNWidgets(3));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(PlayerCover), findsOneWidget);
    expect(find.text('词'), findsOneWidget);
  });

  testWidgets('真核可用时播放页拉取网易云歌词且不显示来源行', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final _FakeLyricService service = _FakeLyricService(
      payload: const ZtLyric(
        lrc: '[00:12.00]真实的第一句\n[00:20.00]真实的第二句',
        tlyric: '[00:20.00]the real second line',
      ),
    );

    await tester.pumpWidget(_wrapRealLyric(service: service));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(service.requestedIds, <String>['123456789']);
    expect(find.text('真实的第一句'), findsOneWidget);
    expect(find.text('真实的第二句'), findsOneWidget);
    expect(find.text('the real second line'), findsOneWidget);
    // 原版只在来源不是 netease 时显示来源行，网易云真实歌词不标注来源。
    expect(find.textContaining('歌词来源'), findsNothing);
    expect(find.text('歌词来源：演示数据'), findsNothing);
    // 演示歌词不再出现在页面上。
    expect(find.text('风从海面吹过来'), findsNothing);
  });

  testWidgets('接口返回空歌词时显示暂无歌词且不显示来源', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final _FakeLyricService service = _FakeLyricService(payload: const ZtLyric(lrc: ''));

    await tester.pumpWidget(_wrapRealLyric(service: service));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(service.requestedIds, <String>['123456789']);
    expect(find.text('暂无歌词'), findsOneWidget);
    expect(find.textContaining('歌词来源：'), findsNothing);
  });

  testWidgets('桌面点歌词工具「源」打开匹配面板，匹配后来源行标出手动匹配', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap());
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('歌词来源：演示数据'), findsOneWidget);

    await tester.tap(find.text('源'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('歌词匹配'), findsOneWidget);

    await tester.tap(find.text('匹配').first);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('歌词来源：演示数据 · 手动匹配'), findsOneWidget);
  });

  testWidgets('歌词请求失败时回退演示歌词', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final _FakeLyricService service = _FakeLyricService(failWith: '歌词响应缺少 lrc');

    await tester.pumpWidget(_wrapRealLyric(service: service));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(service.requestedIds, <String>['123456789']);
    expect(find.text('风从海面吹过来'), findsOneWidget);
    expect(find.text('歌词来源：演示数据'), findsOneWidget);
  });
}
