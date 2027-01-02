import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/shell/player_bar.dart';
import 'package:zt_flutter_exp/src/state/lyric_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';
import 'package:zt_flutter_exp/src/widgets/lyric_view.dart';

class _TrackingPlayerController extends PlayerController {
  _TrackingPlayerController(this._initial);

  final PlayerState _initial;
  final List<int> seekCalls = <int>[];

  @override
  PlayerState build() => _initial;

  @override
  void seek(int positionMs) {
    seekCalls.add(positionMs);
    final total = state.durationMs;
    final clamped = total > 0 ? positionMs.clamp(0, total) : positionMs;
    state = state.copyWith(positionMs: clamped);
  }
}

class _FixedLyricController extends LyricController {
  _FixedLyricController(this._initial);

  final LyricState _initial;

  @override
  LyricState build() => _initial;
}

Widget _host(
  ProviderContainer container, {
  double width = PlayerBar.maxWidth,
  bool reducedMotion = false,
  Brightness brightness = Brightness.dark,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildZtTheme(brightness),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(1280, 800),
          disableAnimations: reducedMotion,
        ),
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: SizedBox(
                width: width,
                child: const PlayerBar(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('DEV 几何规格：62px 高度、18px 圆角且窄屏分级退让无溢出', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(_host(container, width: PlayerBar.maxWidth));
    await tester.pumpAndSettle();

    expect(PlayerBar.height, 62);
    expect(PlayerBar.borderRadius, ZtRadii.editorial);
    expect(tester.getSize(find.byType(PlayerBar)).height, 62);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
    expect(
      find.byIcon(
        ztTracks.first.liked ? Icons.favorite : Icons.favorite_border,
      ),
      findsOneWidget,
    );

    // 窄屏逐级退让，不产生 RenderFlex overflow。
    for (final w in <double>[620, 540, 440]) {
      await tester.pumpWidget(_host(container, width: w));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.byIcon(Icons.volume_up), findsNothing);
    expect(find.byIcon(Icons.skip_previous_rounded), findsNothing);
    expect(find.byIcon(Icons.queue_music), findsOneWidget);
  });

  testWidgets('进度条悬停展开至 6px、拖拽仅预览松手提交、键盘 ±5s/Home/End 生效',
      (tester) async {
    final controller = _TrackingPlayerController(
      PlayerState(
        queue: ztTracks,
        index: 0,
        playing: false,
        positionMs: 60000,
        durationMs: 240000,
      ),
    );
    final container = ProviderContainer(
      overrides: <Override>[playerProvider.overrideWith(() => controller)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_host(container));
    await tester.pumpAndSettle();

    final seekKey = find.byKey(const ValueKey<String>('mini-player-seek'));
    final trackKey = find.byKey(const ValueKey<String>('mini-player-seek-track'));
    final thumbKey = find.byKey(const ValueKey<String>('mini-player-seek-thumb'));

    expect(tester.getSize(trackKey).height, 2.5);
    expect(tester.widget<AnimatedOpacity>(thumbKey).opacity, 0);

    // 鼠标悬停展开到 6px 并显露 8px 圆点。
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(seekKey));
    await tester.pumpAndSettle();
    expect(tester.getSize(trackKey).height, 6);
    expect(tester.widget<AnimatedOpacity>(thumbKey).opacity, 1);

    await mouse.moveTo(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(tester.getSize(trackKey).height, 2.5);

    // 拖拽期间只预览时间、不触发 seek；松手时提交一次。
    final rect = tester.getRect(seekKey);
    final drag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.25, rect.center.dy),
    );
    await tester.pump();
    await drag.moveTo(Offset(rect.left + rect.width * 0.5, rect.center.dy));
    await tester.pump();
    expect(controller.seekCalls, isEmpty);
    expect(find.text('2:00 / 4:00'), findsOneWidget);

    await drag.up();
    await tester.pumpAndSettle();
    expect(controller.seekCalls.length, 1);
    expect(controller.seekCalls.single, closeTo(120000, 2000));

    // 键盘微调：→ +5s，← -5s，End 到末尾，Home 回起点。
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(controller.state.positionMs, closeTo(125000, 2000));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(controller.state.positionMs, closeTo(120000, 2000));

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(controller.state.positionMs, 240000);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(controller.state.positionMs, 0);
  });

  testWidgets('音量改为上方 156x40 悬浮胶囊，点外部与 Esc 关闭且不挤压条内按钮',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(_host(container));
    await tester.pumpAndSettle();

    final volumeIcon = find.byIcon(Icons.volume_up);
    final beforeCenter = tester.getCenter(volumeIcon);
    final popover = find.byKey(const ValueKey<String>('mini-volume-popover'));
    expect(popover, findsNothing);

    await tester.tap(volumeIcon);
    await tester.pumpAndSettle();
    expect(popover, findsOneWidget);
    final popRect = tester.getRect(popover);
    final barRect = tester.getRect(find.byType(PlayerBar));
    expect(popRect.width, 156);
    expect(popRect.height, 40);
    // 悬浮在播放条上方且不移动原音量按钮位置。
    expect(popRect.bottom, lessThan(barRect.top));
    expect(tester.getCenter(volumeIcon), beforeCenter);

    // 点按滑杆左缘把音量调到接近 0（触发静音图标）。
    await tester.tapAt(Offset(popRect.left + 15, popRect.center.dy));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).volume, lessThan(0.1));

    // Esc 关闭胶囊并恢复焦点。
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(popover, findsNothing);

    // 再打开后点击外部区域关闭。
    final toggleTarget = find.bySemanticsLabel('展开音量调节');
    await tester.tap(toggleTarget);
    await tester.pumpAndSettle();
    expect(popover, findsOneWidget);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(popover, findsNothing);
  });

  testWidgets('播放且加载歌词时显示当前行与译文，缓冲态显示载入提示', (tester) async {
    final track = ztTracks.first;
    final playerCtrl = _TrackingPlayerController(
      PlayerState(
        queue: ztTracks,
        index: 0,
        playing: true,
        positionMs: 15000,
        durationMs: 240000,
      ),
    );
    final lyricCtrl = _FixedLyricController(
      LyricState(
        trackId: track.id,
        lines: const <ZtLyricLine>[
          ZtLyricLine(time: 10, text: '风从海面吹来', translation: 'Wind from the sea'),
        ],
        source: LyricSource.demo,
        loaded: true,
      ),
    );
    final container = ProviderContainer(
      overrides: <Override>[
        playerProvider.overrideWith(() => playerCtrl),
        lyricProvider.overrideWith(() => lyricCtrl),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_host(container, reducedMotion: true));
    await tester.pump();
    expect(find.text('风从海面吹来'), findsOneWidget);
    expect(find.text('Wind from the sea'), findsOneWidget);

    // 缓冲且未播放时切换为载入态。
    playerCtrl.state = playerCtrl.state.copyWith(playing: false, buffering: true);
    await tester.pump();
    expect(find.text('正在载入…'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('mini-player-loading')),
      findsOneWidget,
    );
  });
}
