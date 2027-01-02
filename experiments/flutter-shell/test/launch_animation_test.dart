import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/startup/launch_animation.dart';
import 'package:zt_flutter_exp/src/features/startup/launch_timeline.dart';

void main() {
  group('启动动画时间线（对照 DEV launch-timeline.ts）', () {
    test('阶段切换时刻与总时长', () {
      expect(kLaunchStage2At, 520);
      expect(kLaunchStage3At, 1250);
      expect(kLaunchStage4At, 1880);
      expect(kLaunchTotalMs, 2700);
      expect(kLaunchOutroMs, 240);
      expect(kLaunchQuickMs, 260);
      expect(launchStageOf(0), 1);
      expect(launchStageOf(519.9), 1);
      expect(launchStageOf(520), 2);
      expect(launchStageOf(1249.9), 2);
      expect(launchStageOf(1250), 3);
      expect(launchStageOf(1879.9), 3);
      expect(launchStageOf(1880), 4);
      expect(launchStageOf(0, quick: true), 4);
    });

    test('分段关键帧缓动首尾与中点连续', () {
      const frames = <(double, double)>[(0, 0), (0.35, 1), (1, 0)];
      expect(launchKeyframes(0, kLaunchEaseOutExpo, frames), 0);
      expect(launchKeyframes(1, kLaunchEaseOutExpo, frames), 0);
      expect(launchKeyframes(0.35, kLaunchEaseOutExpo, frames), 1);
      final double mid = launchKeyframes(0.175, kLaunchEaseOutExpo, frames);
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1));
      expect(launchPhase(500, 520, 280), 0);
      expect(launchPhase(660, 520, 280), 0.5);
      expect(launchPhase(900, 520, 280), 1);
    });
  });

  group('LaunchAnimation', () {
    testWidgets('reduced-motion 立即结束', (tester) async {
      bool finished = false;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: LaunchAnimation(onFinished: () => finished = true),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(finished, isTrue);
    });

    testWidgets('完整播放 2700ms 后 240ms 淡出再回调', (tester) async {
      bool finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: LaunchAnimation(onFinished: () => finished = true),
        ),
      );
      await tester.pump();
      expect(find.text('ZTMusic'), findsOneWidget);
      expect(find.text('哲听'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2600));
      expect(finished, isFalse);
      await tester.pump(const Duration(milliseconds: 100));
      expect(finished, isFalse);
      // 淡出控制器在完成回调里启动，先过一帧拿到起始时间再推进 240ms。
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump(const Duration(milliseconds: 16));
      expect(finished, isTrue);
    });

    testWidgets('同一会话二次挂载秒进：260ms + 240ms 淡出', (tester) async {
      // 上一个用例已 markLaunchPlayed。
      expect(hasPlayedLaunch(), isTrue);
      bool finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: LaunchAnimation(onFinished: () => finished = true),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(finished, isFalse);
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump(const Duration(milliseconds: 16));
      expect(finished, isTrue);
    });
  });
}
