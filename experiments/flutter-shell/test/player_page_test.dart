import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/pages/player_page.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Widget _wrap({TargetPlatform platform = TargetPlatform.windows}) => ProviderScope(
      overrides: [platformProvider.overrideWithValue(platform)],
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: const PlayerPage(),
      ),
    );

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

    await tester.tap(find.text('把耳机音量调大一点'));
    await tester.pump(const Duration(milliseconds: 50));
    // 进度条当前时间与第 5 行歌词右侧的时间标记同为 1:24。
    expect(find.text('1:24'), findsWidgets);
    expect(find.textContaining('-2:3'), findsOneWidget);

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
}
