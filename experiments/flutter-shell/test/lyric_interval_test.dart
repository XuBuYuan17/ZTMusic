import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/widgets/lyric_view.dart';

/// 对照原版 `src/lib/player/lyric-timeline.ts` + `lyric-render.ts` 的间奏节点。
const double _epsilon = 0.001;

ZtLyricNode? _firstInterval(List<ZtLyricNode> nodes) {
  for (final node in nodes) {
    if (node.kind == LyricNodeKind.interval) return node;
  }
  return null;
}

int _intervalCount(List<ZtLyricNode> nodes) =>
    nodes.where((node) => node.kind == LyricNodeKind.interval).length;

List<ZtLyricLine> _lines(List<double> times) => [
      for (final double time in times) ZtLyricLine(time: time, text: '第${times.indexOf(time) + 1}句'),
    ];

/// 三点行里的圆点：间奏行的点用圆形 DecoratedBox 画，歌词行不会有圆形。
final Finder _dotCircles = find.descendant(
  of: find.byType(PlayerLyricsView),
  matching: find.byWidgetPredicate(
    (Widget widget) =>
        widget is DecoratedBox &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).shape == BoxShape.circle,
  ),
);

/// 每个圆点外面套着一层 `Opacity`（点行整体被 `ExcludeSemantics` 包着，避免误伤别的 Opacity）。
List<double> _dotOpacities(WidgetTester tester) {
  final Finder hosts = find.descendant(
    of: find.descendant(of: find.byType(PlayerLyricsView), matching: find.byType(ExcludeSemantics)),
    matching: find.byType(Opacity),
  );
  return tester.widgetList<Opacity>(hosts).map((Opacity widget) => widget.opacity).toList();
}

void main() {
  group('buildLyricNodes', () {
    test('首句在 6s 之后才生成开场间奏，窗口 3.2s', () {
      final nodes = ztBuildLyricNodes(_lines(<double>[12, 20]));
      expect(nodes.length, 4);
      final interval = _firstInterval(nodes)!;
      expect(interval.kind, LyricNodeKind.interval);
      expect(interval.start, closeTo(8.8, _epsilon));
      expect(interval.end, 12);
      expect(interval.focusStart, interval.start);
      expect(nodes[1].kind, LyricNodeKind.line);
      // 紧跟间奏的行把 focusStart 提前 600ms（原版 LYRIC_RETRACT_SECONDS）。
      expect(nodes[1].focusStart, closeTo(11.4, _epsilon));
      // 行的 end 被下一节点的开始时间截断。
      expect(nodes[1].end, closeTo(16.8, _epsilon));
    });

    test('首句早于 6s 时没有开场间奏', () {
      final nodes = ztBuildLyricNodes(_lines(<double>[3, 20]));
      expect(nodes.first.kind, LyricNodeKind.line);
      expect(_intervalCount(nodes), 1); // 只剩 3s → 20s 那一条
    });

    test('间隔小于 7s 不插入间奏', () {
      final nodes = ztBuildLyricNodes(_lines(<double>[3, 5, 6.5]));
      expect(_intervalCount(nodes), 0);
      expect(nodes.length, 3);
    });

    test('间奏起点取「上一行 +1.8s」与「本行 -3.2s」的较晚者', () {
      // prev=3, next=10：gap 7 → start = max(4.8, 6.8) = 6.8
      final nodes = ztBuildLyricNodes(_lines(<double>[3, 10]));
      expect(_intervalCount(nodes), 1);
      final interval = _firstInterval(nodes)!;
      expect(interval.start, closeTo(6.8, _epsilon));
      expect(interval.end, 10);
      // prev=3, next=8：gap 5 < 7 → 无间奏
      expect(_intervalCount(ztBuildLyricNodes(_lines(<double>[3, 8]))), 0);
    });

    test('制作信息行与空行不进时间轴', () {
      final nodes = ztBuildLyricNodes(<ZtLyricLine>[
        const ZtLyricLine(time: 8, text: '作词：某人'),
        const ZtLyricLine(time: 10, text: '   '),
        const ZtLyricLine(time: 12, text: '真正的一句'),
        const ZtLyricLine(time: 14, text: 'Producer: X'),
      ]);
      expect(nodes.where((node) => node.kind == LyricNodeKind.line).length, 1);
      expect(nodes.length, 2); // 开场间奏 + 唯一一句
      expect(nodes.any((node) => node.text.contains('作词')), isFalse);
      expect(nodes.any((node) => node.text.contains('Producer')), isFalse);
    });

    test('演示歌词时间轴：12 句 18s 间隔 → 12 个间奏节点', () {
      final nodes = ztBuildLyricNodes(ztDemoLyricLines);
      expect(nodes.length, 24);
      expect(_intervalCount(nodes), 12);
      expect(nodes.first.kind, LyricNodeKind.interval);
    });

    test('findActiveNodeIndex 在间奏窗口内选中间奏节点', () {
      final nodes = ztBuildLyricNodes(ztDemoLyricLines);
      expect(ztFindActiveNodeIndex(nodes, 0), -1);
      expect(ztFindActiveNodeIndex(nodes, 9), 0); // 开场间奏 [8.8, 12)
      expect(ztFindActiveNodeIndex(nodes, 12), 1); // 第一句
      expect(ztFindActiveNodeIndex(nodes, 27), 2); // 第二个间奏 [26.8, 30)
    });
  });

  group('intervalState / 点亮公式', () {
    final node = ZtLyricNode(
      kind: LyricNodeKind.interval,
      start: 26.8,
      end: 30,
      focusStart: 26.8,
    );

    test('窗口外 presence=0，窗口内 presence=1', () {
      expect(ztIntervalState(node, 26.0).presence, 0);
      expect(ztIntervalState(node, 30.0).presence, 0);
      expect(ztIntervalState(node, 27.0).presence, 1);
      expect(ztIntervalTargetExpanded(node, 27.0), isTrue);
    });

    test('末尾 600ms 收拢：presence 线性归零、progress 停在 1', () {
      final state = ztIntervalState(node, 29.7);
      expect(state.progress, 1);
      expect(state.presence, closeTo(0.5, 0.01));
      expect(ztIntervalTargetExpanded(node, 29.7), isFalse);
    });

    test('progress 由 (t-start)/(end-start-0.6) 得出', () {
      final state = ztIntervalState(node, 28.1);
      expect(state.progress, closeTo((28.1 - 26.8) / (29.4 - 26.8), 0.0001));
    });

    test('三个点按 progress*3+0.35-j 依次点亮', () {
      List<double> litOf(double seconds) {
        final state = ztIntervalState(node, seconds);
        return <double>[
          for (var j = 0; j < 3; j++)
            ztIntervalDotVisual(
              presence: state.presence,
              progress: state.progress,
              dot: j,
              // 取相位为 0 的时刻，避免正弦项影响断言（呼吸是纯视觉效果）。
              seconds: 0.0,
            ).opacity
        ];
      }

      // progress≈0.269 → lit = 1 / 0.157 / 0 → opacity = 1 / 0.359 / 0.24
      expect(litOf(27.5)[0], closeTo(1.0, 0.001));
      expect(litOf(27.5)[1], closeTo(0.24 + 0.76 * 0.157, 0.01));
      expect(litOf(27.5)[2], closeTo(0.24, 0.001));
      // 接近结束：三点都亮
      expect(litOf(29.0)[0], greaterThan(0.99));
      expect(litOf(29.0)[1], greaterThan(0.99));
      expect(litOf(29.0)[2], greaterThan(litOf(27.5)[2]));
      // presence 参与缩放：收拢阶段整体变暗
      expect(litOf(29.7)[0], lessThan(litOf(29.0)[0]));
    });

    test('点亮数随进度递增（原版 0.35 提前量的等价判断）', () {
      int litCount(double seconds) {
        final state = ztIntervalState(node, seconds);
        var count = 0;
        for (var j = 0; j < 3; j++) {
          if (state.progress * 3 + 0.35 - j >= 1) count++;
        }
        return count;
      }

      expect(litCount(26.8), 0);
      expect(litCount(27.5), 1);
      expect(litCount(28.5), 2);
      expect(litCount(29.4), 3);
    });
  });

  group('歌词视图渲染间奏三点', () {
    Widget wrap(ValueNotifier<double> position) => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 520,
              height: 640,
              child: PlayerLyricsView(
                lines: ztDemoLyricLines,
                position: position,
                layout: LyricLayout.desktop,
              ),
            ),
          ),
        );

    void useViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('间奏窗口内出现三个点，窗口外不画', (tester) async {
      useViewport(tester);
      final position = ValueNotifier<double>(15);
      addTearDown(position.dispose);
      await tester.pumpWidget(wrap(position));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_dotCircles, findsNothing);

      position.value = 27.5; // 第二个间奏 [26.8, 30) 之内
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_dotCircles, findsNWidgets(3));

      position.value = 29.0;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final later = _dotOpacities(tester);
      expect(later.length, 3);
      expect(later[2], greaterThan(0.5));

      position.value = 31; // 间奏结束，回到歌词行
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_dotCircles, findsNothing);
    });

    testWidgets('间奏展开会改变后续行的目标位置（弹簧高度参与排版）', (tester) async {
      useViewport(tester);
      final position = ValueNotifier<double>(15);
      addTearDown(position.dispose);
      await tester.pumpWidget(wrap(position));
      await tester.pump(const Duration(milliseconds: 100));
      final before = tester.getTopLeft(find.text('带着夏天的温度')).dy;

      position.value = 27.5;
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      final after = tester.getTopLeft(find.text('带着夏天的温度')).dy;
      // 激活节点从第 1 句前移到间奏行（撑高 58px），后续行重新按锚点排布、整体上移。
      expect(after, lessThan(before));
    });
  });
}
