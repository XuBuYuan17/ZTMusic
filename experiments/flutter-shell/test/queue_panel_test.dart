import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/features/player/queue_panel.dart';
import 'package:zt_flutter_exp/src/shell/player_bar.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Widget _desktopHarness(ProviderContainer container) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: SizedBox(
              width: PlayerBar.maxWidth,
              child: const PlayerBar(),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('桌面端打开为右侧 340px 浮层抽屉，含播放列表标题与关闭/Esc 退出', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(_desktopHarness(container));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.queue_music));
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey<String>('desktop-queue-panel'));
    expect(panel, findsOneWidget);
    final rect = tester.getRect(panel);
    expect(rect.width, QueuePanel.desktopWidth);
    expect(rect.right, closeTo(1280 - 12, 0.5));
    expect(rect.top, closeTo(12, 0.5));
    expect(rect.bottom, closeTo(800 - 12, 0.5));
    expect(find.text('播放列表'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
  });

  testWidgets('移除单曲可撤销恢复原位，清除需二次确认且清空后播放器安全退回空态',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(_desktopHarness(container));
    await tester.pumpAndSettle();

    final initialCount = container.read(playerProvider).queue.length;
    final secondTrack = container.read(playerProvider).queue[1];

    await tester.tap(find.byIcon(Icons.queue_music));
    await tester.pumpAndSettle();

    // 悬停第二行显露移除键并移除。
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text(secondTrack.title)));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('移除 ${secondTrack.title}'));
    await tester.pumpAndSettle();

    expect(container.read(playerProvider).queue.length, initialCount - 1);
    expect(find.text('已移除歌曲'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);

    // 点撤销恢复到下标 1。
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).queue.length, initialCount);
    expect(container.read(playerProvider).queue[1].id, secondTrack.id);
    expect(find.text('已移除歌曲'), findsNothing);

    // 清除二次确认：先点取消不清空，再点确认清空退回空态。
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    expect(find.text('确定清空播放队列？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).queue.length, initialCount);

    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认清空'));
    await tester.pumpAndSettle();

    expect(container.read(playerProvider).queue, isEmpty);
    expect(container.read(playerProvider).hasTrack, isFalse);
    expect(container.read(playerProvider).track.title, '未在播放');
    expect(find.text('暂无播放列表'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('撤销 6 秒后失效，队列又变动时也立即失效', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(_desktopHarness(container));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.queue_music));
    await tester.pumpAndSettle();

    Future<void> removeSecond() async {
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).at(1));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsOneWidget);
    }

    await removeSecond();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.text('撤销'), findsNothing);

    await removeSecond();
    container.read(playerProvider.notifier).moveQueueItem(0, 1);
    await tester.pump();
    expect(find.text('撤销'), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });

  test('PlayerController 队列编辑方法维护当前曲目索引与空队列安全', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ctrl = container.read(playerProvider.notifier);

    ctrl.playQueue(ztTracks.take(4).toList(), startIndex: 1);
    final currentId = container.read(playerProvider).track.id;

    // 移动当前曲目从 1 到 3，index 应同步跟到 3。
    expect(ctrl.moveQueueItem(1, 3), isTrue);
    expect(container.read(playerProvider).index, 3);
    expect(container.read(playerProvider).track.id, currentId);

    // 移除前面一首（0），当前曲目索引左移到 2 且仍为同一首歌。
    expect(ctrl.removeQueueItem(0), isTrue);
    expect(container.read(playerProvider).index, 2);
    expect(container.read(playerProvider).track.id, currentId);

    // 清空后 next/previous/togglePlay 均为安全 no-op。
    ctrl.clearQueue();
    expect(container.read(playerProvider).queue, isEmpty);
    ctrl.next();
    ctrl.previous();
    ctrl.togglePlay();
    expect(container.read(playerProvider).playing, isFalse);
    expect(container.read(playerProvider).track.title, '未在播放');
  });
}
