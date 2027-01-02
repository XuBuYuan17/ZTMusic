import 'dart:async' show Timer;
import '../utils/platform_env.dart';
import 'dart:math' as math;
import 'dart:ui' as ui show ImageFilter;
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../data/mock_data.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';

/// 一行带时间戳的歌词（对照原版 `DisplayLyricLine` 的最小字段集）。
class ZtLyricLine {
  const ZtLyricLine({required this.time, required this.text, this.translation});

  final double time;
  final String text;
  final String? translation;
}

const List<double> _demoLyricTimes = [
  12, 30, 48, 66, 84, 102, 120, 138, 156, 174, 192, 210,
];

const Map<int, String> _demoLyricTranslations = {
  0: 'The wind blows in from the sea',
  5: 'Leave the city behind us',
  10: 'Goodnight, you who cannot sleep',
};

/// 演示歌词：沿用 `ztLyricsDemo` 的原文，附带时间轴与 3 句英文译文。
final List<ZtLyricLine> ztDemoLyricLines = [
  for (var i = 0; i < ztLyricsDemo.length; i++)
    ZtLyricLine(
      time: i < _demoLyricTimes.length ? _demoLyricTimes[i] : _demoLyricTimes.last + (i - _demoLyricTimes.length + 1) * 18,
      text: ztLyricsDemo[i],
      translation: _demoLyricTranslations[i],
    ),
];

enum LyricLayout { desktop, mobile }

/// 测试进程里没有 `FLUTTER_TEST` 之外的判断依据：歌词三点间的「呼吸」是常驻动画，
/// 在 widget 测试里会让 `pumpAndSettle` 永不收敛，所以测试模式只在进度变化时重绘点位。
final bool _lyricTestMode = isFlutterTest;

// 以下时间常量取自原版 `src/lib/player/lyric-timeline.ts`。
const double _lyricLookaheadSeconds = 0.12;
const double _lyricIntroSeconds = 6;
const double _lyricGapSeconds = 7;
const double _lyricCountdownSeconds = 3.2;
const double _lyricRetractSeconds = 0.6;
const double _lyricLineHoldSeconds = 1.8;

/// 原版 `META_LINE`：制作信息行不进歌词时间轴。
final RegExp _lyricMetaLine = RegExp(
  r'^(?:作词|作曲|编曲|词|曲|制作人|监制|混音|母带|录音|和声|配唱|吉他|贝斯|鼓|键盘|弦乐|出品|发行|OP|SP'
  r'|Producer|Composer|Lyricist|Arranger|Mixing|Mastering|Recording|Vocals|Backing Vocals|Written by)\s*[:：]',
  caseSensitive: false,
);

enum LyricNodeKind { line, interval }

/// 歌词时间轴节点（原版 `LyricNode`）：`line` 是一句词，`interval` 是两句之间
/// 长间奏里插入的三点占位节点。
class ZtLyricNode {
  ZtLyricNode({
    required this.kind,
    required this.start,
    required this.end,
    required this.focusStart,
    this.text = '',
    this.translation = '',
    this.lineIndex = -1,
  });

  final LyricNodeKind kind;
  double start;
  double end;
  double focusStart;
  final String text;
  final String translation;
  final int lineIndex;
}

double _clamp01(double value) => value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0.0;

/// 原版 `buildLyricNodes`：过滤无效行与制作信息，按时间排序；首句在 6s 之后、或相邻
/// 两句间隔不小于 7s 时，在其间插入间奏节点（占位时长 3.2s，末尾 600ms 收拢）。
List<ZtLyricNode> ztBuildLyricNodes(List<ZtLyricLine> lines) {
  final effective = <({double time, String text, String translation, int index})>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final time = line.time;
    final text = line.text.trim();
    if (!time.isFinite || time < 0 || text.isEmpty || _lyricMetaLine.hasMatch(text)) continue;
    effective.add((time: time, text: text, translation: (line.translation ?? '').trim(), index: i));
  }
  effective.sort((a, b) => a.time.compareTo(b.time));

  final nodes = <ZtLyricNode>[];
  double? previousTime;
  for (final line in effective) {
    if (previousTime == null) {
      if (line.time >= _lyricIntroSeconds) {
        final start = math.max(0.0, line.time - _lyricCountdownSeconds);
        nodes.add(_intervalNode(start, line.time));
      }
    } else {
      if (line.time - previousTime >= _lyricGapSeconds) {
        final start = math.max(previousTime + _lyricLineHoldSeconds, line.time - _lyricCountdownSeconds);
        if (line.time - start > _lyricRetractSeconds) nodes.add(_intervalNode(start, line.time));
      }
    }
    nodes.add(ZtLyricNode(
      kind: LyricNodeKind.line,
      start: line.time,
      end: line.time + 8,
      focusStart: line.time,
      text: line.text,
      translation: line.translation,
      lineIndex: line.index,
    ));
    previousTime = line.time;
  }

  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    final next = i + 1 < nodes.length ? nodes[i + 1] : null;
    if (node.kind == LyricNodeKind.line) node.end = next != null ? next.start : node.start + 8;
    if (node.kind == LyricNodeKind.interval) {
      node.focusStart = node.start;
    } else if (i > 0 && nodes[i - 1].kind == LyricNodeKind.interval) {
      node.focusStart = math.max(0.0, node.start - _lyricRetractSeconds);
    }
  }
  return nodes;
}

ZtLyricNode _intervalNode(double start, double end) =>
    ZtLyricNode(kind: LyricNodeKind.interval, start: start, end: end, focusStart: start);

/// 原版 `findActiveNodeIndex`：二分找最后一个 `focusStart <= seconds` 的节点。
int ztFindActiveNodeIndex(List<ZtLyricNode> nodes, double seconds) {
  if (nodes.isEmpty) return -1;
  if (!seconds.isFinite) return 0;
  var low = 0;
  var high = nodes.length - 1;
  var found = -1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (nodes[mid].focusStart <= seconds) {
      found = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return found;
}

/// 间奏节点的展开窗口 + 末尾 600ms 的收拢透明度（原版 `intervalState`）。
({double presence, double progress}) ztIntervalState(ZtLyricNode node, double seconds) {
  if (node.kind != LyricNodeKind.interval || !seconds.isFinite) return (presence: 0.0, progress: 0.0);
  if (seconds < node.start || seconds >= node.end) return (presence: 0.0, progress: 0.0);
  final retractStart = math.max(node.start, node.end - _lyricRetractSeconds);
  final presence =
      seconds < retractStart ? 1.0 : _clamp01(1 - (seconds - retractStart) / _lyricRetractSeconds);
  final progress = _clamp01((seconds - node.start) / math.max(0.001, retractStart - node.start));
  return (presence: presence, progress: progress);
}

/// 原版 `intervalTargetExpanded`：间奏行是否该撑到完整高度。
bool ztIntervalTargetExpanded(ZtLyricNode node, double seconds) {
  if (node.kind != LyricNodeKind.interval || !seconds.isFinite) return false;
  return seconds >= node.start && seconds < node.end - _lyricRetractSeconds;
}

/// 单个间奏点的视觉（原版 `renderIntervalDots`）：
/// `lit = progress * 3 + 0.35 - j`，逐点点亮；`breathe` 周期 1.8s、相位差 0.9。
({double scale, double opacity}) ztIntervalDotVisual({
  required double presence,
  required double progress,
  required int dot,
  required double seconds,
}) {
  final lit = _clamp01(progress * 3 + 0.35 - dot);
  final breathe = 0.5 + 0.5 * math.sin(seconds * (math.pi * 2 / 1.8) - dot * 0.9);
  return (
    scale: presence * (0.72 + 0.28 * lit) * (1 + 0.07 * lit * breathe),
    opacity: presence * (0.24 + 0.76 * lit),
  );
}

const double _inactiveScale = 0.93;
const double _stiffness = 180;
const double _damping = 22;
const double _scaleStiffness = 220;
const double _scaleDamping = 26;
const double _pressStiffness = 320;
const double _pressDamping = 16;
const double _waveStaggerMs = 38;
const double _maxWaveDelayMs = 220;
const double _substep = 1 / 240;
const double _posEps = 0.06;
const double _velEps = 0.06;
const double _scaleEps = 0.0006;
const double _scaleVelEps = 0.002;
const double _pressEps = 0.0006;
const double _pressVelEps = 0.004;
const double _heightStiffness = 260;
const double _heightDamping = 26;
const double _heightEps = 0.08;
const double _heightVelEps = 0.08;
const double _touchSlop = 8;
const double _returnDelayMs = 2500;

const List<double> _rowOpacities = [1, 0.56, 0.36, 0.25, 0.18];
const List<double> _rowBlurDesktop = [0, 1, 2, 3.2, 3.2];

// 原版 `.lyric-dot`：10px 圆点、间距 12px、共 3 个。
const int _lyricDotCount = 3;
const double _lyricDotSize = 10;
const double _lyricDotGap = 12;

class _SpringRow {
  _SpringRow(this.kind);

  final LyricNodeKind kind;
  double y = 0;
  double vy = 0;
  double targetY = 0;
  double scale = 1;
  double vScale = 0;
  double press = 0;
  double vPress = 0;
  double lineHeight = 40;
  double delayUntil = 0;

  // 仅间奏行使用：高度由弹簧驱动，展开时占位、收拢时归零。
  double height = 0;
  double vHeight = 0;
  double targetHeight = 0;
}

double _rubberBand(double offset, double min, double max, [double softness = 140]) {
  if (!offset.isFinite || min > max) return 0;
  if (offset < min) {
    final excess = min - offset;
    return min - excess * softness / (softness + excess);
  }
  if (offset > max) {
    final excess = offset - max;
    return max + excess * softness / (softness + excess);
  }
  return offset;
}

/// 移植自原版 `lyric-spring.ts` 的弹簧引擎：歌词行走 `lineHeight`，间奏行的占位高度
/// 由弹簧在 0 与 [intervalHeight] 之间过渡（原版 `height` / `targetHeight`）。
class _LyricSpring {
  _LyricSpring({required this.anchorRatio, required this.rowGap, required this.intervalHeight});

  final double anchorRatio;
  final double rowGap;
  final double intervalHeight;

  List<_SpringRow> rows = [];
  double viewportHeight = 0;
  int activeIndex = -1;
  double lastTime = 0;
  bool idle = true;

  void reset(List<LyricNodeKind> kinds) {
    rows = List<_SpringRow>.generate(kinds.length, (index) => _SpringRow(kinds[index]));
    activeIndex = -1;
    lastTime = 0;
    idle = false;
  }

  void setViewportHeight(double height) {
    viewportHeight = height.isFinite ? math.max(0.0, height) : 0.0;
    recomputeTargets();
    idle = false;
  }

  void setLineHeights(List<double> heights) {
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].kind != LyricNodeKind.line) continue;
      final h = i < heights.length ? heights[i] : 0.0;
      if (h.isFinite && h > 0) rows[i].lineHeight = math.max(1.0, h);
    }
    recomputeTargets();
    idle = false;
  }

  /// 原版 `setIntervalTargetHeight`：只有间奏行有占位高度目标。
  void setIntervalTargetHeight(int index, double height) {
    if (index < 0 || index >= rows.length) return;
    final row = rows[index];
    if (row.kind != LyricNodeKind.interval) return;
    final next = height.isFinite ? math.max(0.0, height) : 0.0;
    if ((row.targetHeight - next).abs() < 0.001) return;
    row.targetHeight = next;
    idle = false;
  }

  void setActive(int index, double nowMs, bool immediate) {
    if (rows.isEmpty) return;
    final next = index.clamp(0, rows.length - 1).toInt();
    activeIndex = next;
    idle = false;
    if (immediate) {
      for (final row in rows) {
        if (row.kind != LyricNodeKind.interval) continue;
        row.height = row.targetHeight;
        row.vHeight = 0;
      }
    }
    recomputeTargets();
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final delay = math.min(_maxWaveDelayMs, (i - next).abs() * _waveStaggerMs);
      row.delayUntil = immediate ? 0 : nowMs + delay;
      if (!immediate) continue;
      row.y = row.targetY;
      row.vy = 0;
      row.scale = i == next ? 1 : _inactiveScale;
      row.vScale = 0;
      row.press = 0;
      row.vPress = 0;
    }
  }

  void press(int index) {
    if (index < 0 || index >= rows.length) return;
    final row = rows[index];
    row.press = math.max(row.press, 0.055);
    row.vPress = 0;
    idle = false;
  }

  void begin(double nowMs) {
    lastTime = nowMs;
  }

  /// 行在流式布局里占的高度：间奏行用弹簧高度，歌词行用测量高度。
  double rowFlowHeight(int index) =>
      rows[index].kind == LyricNodeKind.interval ? rows[index].height : rows[index].lineHeight;

  void recomputeTargets() {
    final count = rows.length;
    if (count == 0) return;
    final active = activeIndex < 0 ? 0 : activeIndex.clamp(0, count - 1).toInt();
    final heights = <double>[];
    final centers = <double>[];
    var cursor = 0.0;
    for (var i = 0; i < count; i++) {
      final height = rowFlowHeight(i);
      heights.add(height);
      centers.add(cursor + height / 2);
      cursor += height + (i < count - 1 ? rowGap : 0.0);
    }
    final activeCenter = centers[active];
    final anchor = viewportHeight * anchorRatio;
    for (var i = 0; i < count; i++) {
      rows[i].targetY = anchor + centers[i] - activeCenter - heights[i] / 2;
    }
  }

  ({double min, double max}) getManualBounds() {
    final count = rows.length;
    if (count == 0) return (min: 0.0, max: 0.0);
    final active = activeIndex < 0 ? 0 : activeIndex.clamp(0, count - 1).toInt();
    final centers = <double>[];
    var cursor = 0.0;
    for (var i = 0; i < count; i++) {
      final height = rowFlowHeight(i);
      centers.add(cursor + height / 2);
      cursor += height + (i < count - 1 ? rowGap : 0.0);
    }
    final activeCenter = centers[active];
    return (min: activeCenter - centers[count - 1], max: activeCenter - centers[0]);
  }

  static List<double> _integrate(double position, double velocity, double target, double stiffness, double damping, double h) {
    final nextVelocity = velocity + (-stiffness * (position - target) - damping * velocity) * h;
    final nextPosition = position + nextVelocity * h;
    return [nextPosition, nextVelocity];
  }

  bool step(double nowMs) {
    if (rows.isEmpty) return true;
    if (idle) {
      lastTime = nowMs;
      return true;
    }
    if (lastTime == 0) lastTime = nowMs;
    final rawDt = nowMs - lastTime;
    lastTime = nowMs;
    if (!rawDt.isFinite || rawDt <= 0) return isSettled(nowMs);
    final total = math.min(0.064, rawDt / 1000);
    final steps = math.max(1, (total / _substep).ceil());
    final h = total / steps;
    final start = nowMs - total * 1000;
    final active = activeIndex < 0 ? 0 : activeIndex.clamp(0, rows.length - 1).toInt();

    for (var s = 1; s <= steps; s++) {
      final t = start + s * h * 1000;
      var heightChanged = false;
      for (final row in rows) {
        if (row.kind != LyricNodeKind.interval) continue;
        if ((row.height - row.targetHeight).abs() < _heightEps && row.vHeight.abs() < _heightVelEps) {
          row.height = row.targetHeight;
          row.vHeight = 0;
          continue;
        }
        final next = _integrate(row.height, row.vHeight, row.targetHeight, _heightStiffness, _heightDamping, h);
        row.height = math.max(0.0, next[0]);
        row.vHeight = next[1];
        heightChanged = true;
      }
      if (heightChanged) recomputeTargets();

      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        if (t < row.delayUntil) continue;
        final targetScale = i == active ? 1.0 : _inactiveScale;
        if ((row.y - row.targetY).abs() < _posEps && row.vy.abs() < _velEps) {
          row.y = row.targetY;
          row.vy = 0;
        } else {
          final y = _integrate(row.y, row.vy, row.targetY, _stiffness, _damping, h);
          row.y = y[0];
          row.vy = y[1];
        }
        if ((row.scale - targetScale).abs() < _scaleEps && row.vScale.abs() < _scaleVelEps) {
          row.scale = targetScale;
          row.vScale = 0;
        } else {
          final sc = _integrate(row.scale, row.vScale, targetScale, _scaleStiffness, _scaleDamping, h);
          row.scale = sc[0].clamp(0.88, 1.06).toDouble();
          row.vScale = sc[1];
        }
        if (row.press.abs() < _pressEps && row.vPress.abs() < _pressVelEps) {
          row.press = 0;
          row.vPress = 0;
        } else {
          final pr = _integrate(row.press, row.vPress, 0, _pressStiffness, _pressDamping, h);
          row.press = pr[0].clamp(-0.04, 0.08).toDouble();
          row.vPress = pr[1];
        }
      }
    }
    final settled = isSettled(nowMs);
    if (settled) idle = true;
    return settled;
  }

  bool isSettled(double nowMs) {
    if (rows.isEmpty) return true;
    final active = activeIndex < 0 ? 0 : activeIndex.clamp(0, rows.length - 1).toInt();
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final targetScale = i == active ? 1.0 : _inactiveScale;
      if (nowMs < row.delayUntil && ((row.y - row.targetY).abs() > _posEps || (row.scale - targetScale).abs() > _scaleEps)) {
        return false;
      }
      if ((row.y - row.targetY).abs() > _posEps || row.vy.abs() > _velEps) return false;
      if ((row.scale - targetScale).abs() > _scaleEps || row.vScale.abs() > _scaleVelEps) return false;
      if (row.press.abs() > _pressEps || row.vPress.abs() > _pressVelEps) return false;
      if (row.kind == LyricNodeKind.interval &&
          ((row.height - row.targetHeight).abs() > _heightEps || row.vHeight.abs() > _heightVelEps)) {
        return false;
      }
    }
    return true;
  }
}

String _formatLyricClock(double seconds) {
  final total = seconds.isFinite ? math.max(0, seconds.floor()) : 0;
  final m = total ~/ 60;
  final s = total % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// 独立滚动的歌词区：对照原版 `PlayerLyrics.svelte` + `lyric-timeline.ts`。
///
/// - 激活行锚定在视口 31%（桌面）/ 30%（移动），行位置与缩放由弹簧驱动；
/// - 距激活行越远透明度越低（1 / .56 / .36 / .25 / .18），桌面端远行带轻微景深模糊；
/// - 首句前（≥6s）或相邻两句间隔 ≥7s 时插入间奏节点：行高在 0 ↔ 58/50px 之间弹簧过渡，
///   中点上画三点（10px、间距 12px），按间奏进度 `progress * 3 + 0.35 - j` 逐个点亮并呼吸；
///   间奏行不可点、不参与透明度/景深（原版 `pointer-events: none`）；
/// - 鼠标悬停去掉景深并显示时间标记；滚轮 / 触摸拖动可临时滚动（带橡皮筋与惯性），
///   2.5 秒后回到激活行；点击行 seek 到该行时间；
/// - 译文副行、空态、来源小字与顶部/底部渐隐遮罩与原文一致。
class PlayerLyricsView extends StatefulWidget {
  const PlayerLyricsView({
    super.key,
    required this.lines,
    required this.position,
    required this.layout,
    this.scale = 1.0,
    this.showTranslation = true,
    this.onSeek,
    this.loading = false,
    this.sourceLabel = '演示数据',
    this.manual = false,
    this.instrumental = false,
  });

  final List<ZtLyricLine> lines;

  /// 当前播放进度（秒）；只在激活行变化时驱动排版。
  final ValueListenable<double> position;

  final LyricLayout layout;

  /// 桌面端 `--pc-scale`，用于按原版 clamp() 换算字号与间距。
  final double scale;

  final bool showTranslation;
  final ValueChanged<double>? onSeek;
  final bool loading;
  final String? sourceLabel;

  /// 是否手动匹配的歌词：来源行尾追加「· 手动匹配」（原版 `PlayerLyrics`）。
  final bool manual;

  /// 纯音乐：空态显示「纯音乐，请欣赏」而不是「暂无歌词」。
  final bool instrumental;

  @override
  State<PlayerLyricsView> createState() => _PlayerLyricsViewState();
}

class _PlayerLyricsViewState extends State<PlayerLyricsView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final Stopwatch _clock = Stopwatch()..start();

  late _LyricSpring _engine;
  late bool _engineDesktop;
  List<ZtLyricNode> _nodes = const [];
  List<ZtLyricLine>? _nodesSource;
  List<double> _heights = const [];
  double _layoutWidth = -1;
  double _layoutHeight = -1;
  bool _layoutHasTranslation = true;
  int _activeIndex = 0;
  int _hoveredRow = -1;
  bool _viewportHovered = false;
  bool _scanning = false;
  bool _touching = false;
  bool _returning = false;
  bool _touchMoved = false;
  bool _intervalLive = false;
  int? _touchPointer;
  double _touchY = 0;
  double _touchAt = 0;
  double _lastTickMs = 0;
  double _manualOffset = 0;
  double _manualVelocity = 0;
  double _suppressClickUntil = 0;
  Timer? _returnTimer;
  bool _linesDirty = false;
  double _lastScale = -1;
  TextScaler? _lastScaler;

  // 由 _syncLayout 按当前布局写入的排版参数与测量样式。
  TextStyle _textStyle = const TextStyle();
  TextStyle _transStyle = const TextStyle();
  double _gap = 4;
  double _padV = 11;
  double _padL = 14;
  double _padR = 48;

  double get _nowMs => _clock.elapsedMilliseconds.toDouble();

  bool get _desktop => widget.layout == LyricLayout.desktop;

  @override
  void initState() {
    super.initState();
    _engineDesktop = _desktop;
    _engine = _makeEngine();
    _syncNodes();
    widget.position.addListener(_onPosition);
    _ticker = createTicker(_onTick);
    _activeIndex = _findActiveIndex(widget.position.value + _lyricLookaheadSeconds);
  }

  _LyricSpring _makeEngine() => _LyricSpring(
        anchorRatio: _desktop ? 0.31 : 0.30,
        rowGap: _desktop ? 14 : 10,
        // 原版 `new LyricSpringEngine({ intervalHeight: isDesktop ? 58 : 50 })`。
        intervalHeight: _desktop ? 58 : 50,
      );

  /// 行序列 → 时间轴节点；只在歌词数组换引用时重建（原版在 `$derived` 里做同一件事）。
  void _syncNodes() {
    if (identical(_nodesSource, widget.lines)) return;
    _nodesSource = widget.lines;
    _nodes = ztBuildLyricNodes(widget.lines);
  }

  @override
  void didUpdateWidget(covariant PlayerLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.position, widget.position)) {
      oldWidget.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
    if (!identical(oldWidget.lines, widget.lines)) {
      _syncNodes();
      _cancelReturnTimer();
      _manualOffset = 0;
      _manualVelocity = 0;
      _returning = false;
      _scanning = false;
      _touching = false;
      _touchPointer = null;
      _linesDirty = true;
      _activeIndex = _findActiveIndex(widget.position.value + _lyricLookaheadSeconds);
    }
    _syncActiveFromPosition();
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _cancelReturnTimer();
    _ticker.stop();
    _ticker.dispose();
    _clock.stop();
    super.dispose();
  }

  int _findActiveIndex(double seconds) {
    if (_nodes.isEmpty) return -1;
    final found = ztFindActiveNodeIndex(_nodes, seconds);
    return found < 0 ? 0 : found;
  }

  void _onPosition() {
    if (!mounted) return;
    final changed = _syncActiveFromPosition();
    final intervals = _syncIntervalTargets(widget.position.value);
    if (!changed && !intervals && !_intervalLive) return;
    // 间奏窗口内点位要跟着进度逐帧更新：目标高度一变就得唤醒弹簧，
    // 否则行高不会展开、点位也停在上一帧。
    if (intervals || _intervalLive) _wake();
    setState(() {});
  }

  /// 原版 `syncIntervalTargets`：把每个间奏节点的展开/收拢目标高度喂给弹簧。
  /// 返回是否出现了「屏上还在呼吸的」间奏点（原版 `renderIntervalDots` 的 live）。
  bool _syncIntervalTargets(double seconds) {
    if (_engine.rows.length != _nodes.length) return _intervalLive;
    var changed = false;
    var live = false;
    for (var i = 0; i < _nodes.length; i++) {
      final node = _nodes[i];
      if (node.kind != LyricNodeKind.interval) continue;
      final target = ztIntervalTargetExpanded(node, seconds) ? _engine.intervalHeight : 0.0;
      if ((target - _engine.rows[i].targetHeight).abs() > 0.001) {
        _engine.setIntervalTargetHeight(i, target);
        changed = true;
      }
      if (ztIntervalState(node, seconds).presence > 0) live = true;
    }
    _intervalLive = live;
    return changed;
  }

  bool _syncActiveFromPosition() {
    if (!mounted) return false;
    final next = _findActiveIndex(widget.position.value + _lyricLookaheadSeconds);
    if (next == _activeIndex) return false;
    _activeIndex = next;
    if (_engine.rows.length == _nodes.length && _nodes.isNotEmpty && next >= 0) {
      _engine.setActive(next, _nowMs, false);
      _wake();
    }
    return true;
  }

  void _wake() {
    if (_ticker.isActive) return;
    _engine.begin(_nowMs);
    _lastTickMs = 0;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final now = _nowMs;
    final dt = _lastTickMs <= 0 ? 0.0 : math.min(0.064, math.max(0.0, (now - _lastTickMs) / 1000));
    _lastTickMs = now;
    final seconds = widget.position.value;
    _syncIntervalTargets(seconds);
    _syncActiveFromPosition();
    _updateManual(dt);
    final settled = _engine.step(now);
    if (mounted) setState(() {});
    // 间奏点要逐帧呼吸（原版用 performance.now 做 1.8s 正弦），测试环境里退化成
    // 只在进度/布局变化时重绘，否则常驻 Ticker 会让 pumpAndSettle 永不收敛。
    final breathing = _intervalLive && !_lyricTestMode;
    if (settled && !breathing && !_touching && !_returning && _manualVelocity.abs() <= 0.01 && _manualOffset.abs() <= 0.01) {
      _ticker.stop();
      _lastTickMs = 0;
    }
  }

  void _updateManual(double dt) {
    if (_touching) return;
    if (_manualVelocity.abs() > 0.01) {
      final bounds = _engine.getManualBounds();
      final dtc = dt.clamp(0.0, 0.064).toDouble();
      var nextOffset = _manualOffset + _manualVelocity * dtc;
      var nextVelocity = _manualVelocity * math.exp(-5.5 * dtc);
      if (nextVelocity.abs() < 2) {
        nextOffset = 0;
        nextVelocity = 0;
      }
      _manualOffset = _rubberBand(nextOffset, bounds.min, bounds.max);
      _manualVelocity = nextVelocity;
    }
    if (_returning) {
      _manualOffset *= math.exp(-dt * 8);
      if (_manualOffset.abs() < 0.25) {
        _manualOffset = 0;
        _manualVelocity = 0;
        _returning = false;
        _scanning = false;
      }
    }
  }

  void _cancelReturnTimer() {
    _returnTimer?.cancel();
    _returnTimer = null;
  }

  void _scheduleReturn() {
    _cancelReturnTimer();
    _returnTimer = Timer(Duration(milliseconds: _returnDelayMs.toInt()), () {
      _returnTimer = null;
      if (!mounted || _touching) return;
      if (_manualOffset.abs() > 0.5 || _manualVelocity.abs() > 0.5) {
        _returning = true;
        _wake();
      } else {
        _manualOffset = 0;
        _manualVelocity = 0;
        _returning = false;
        _scanning = false;
        if (mounted) setState(() {});
      }
    });
  }

  void _beginManual() {
    _returning = false;
    _cancelReturnTimer();
    if (!_scanning) {
      _scanning = true;
      if (mounted) setState(() {});
    }
    _wake();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta.dy;
    if (!delta.isFinite || delta == 0) return;
    if (_nodes.isEmpty) return;
    _beginManual();
    final bounds = _engine.getManualBounds();
    _manualVelocity = 0;
    _manualOffset = _rubberBand(_manualOffset - delta, bounds.min, bounds.max);
    _scheduleReturn();
    _wake();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_touchPointer != null || _nodes.isEmpty) return;
    _touchPointer = event.pointer;
    _touchY = event.position.dy;
    _touchAt = _nowMs;
    _touchMoved = false;
    _touching = true;
    _manualVelocity = 0;
    _returning = false;
    _cancelReturnTimer();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_touching || _touchPointer != event.pointer) return;
    final now = _nowMs;
    final dy = event.position.dy - _touchY;
    if (!_touchMoved) {
      if (dy.abs() < _touchSlop) return;
      _touchMoved = true;
      _suppressClickUntil = now + 320;
      _beginManual();
    }
    final dt = math.max(0.001, (now - _touchAt) / 1000);
    final bounds = _engine.getManualBounds();
    _manualOffset = _rubberBand(_manualOffset + dy, bounds.min, bounds.max);
    _manualVelocity = dy / dt;
    _touchY = event.position.dy;
    _touchAt = now;
    _wake();
  }

  void _finishTouch(bool cancel) {
    if (!_touching) return;
    _touching = false;
    _touchPointer = null;
    final now = _nowMs;
    if (!_touchMoved) {
      _manualVelocity = 0;
      return;
    }
    if (cancel || now - _touchAt > 80 || _manualVelocity.abs() < 40) _manualVelocity = 0;
    if (_manualOffset == 0) _scanning = false;
    _scheduleReturn();
    _wake();
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_touchPointer == event.pointer) _finishTouch(false);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_touchPointer == event.pointer) _finishTouch(true);
  }

  void _jumpToNode(int index) {
    if (_nowMs < _suppressClickUntil) return;
    final node = _nodes[index];
    // 原版间奏行 pointer-events:none：只有歌词行可以点按 seek。
    if (node.kind != LyricNodeKind.line) return;
    final target = math.max(0.0, node.start);
    _manualOffset = 0;
    _manualVelocity = 0;
    _returning = false;
    _touching = false;
    _touchPointer = null;
    _scanning = false;
    _cancelReturnTimer();
    _activeIndex = index;
    final reduced = ZtMotion.reduced(context);
    if (_engine.rows.length == _nodes.length) {
      _engine.setActive(index, _nowMs, false);
      if (!reduced) _engine.press(index);
      _wake();
    }
    widget.onSeek?.call(target);
    setState(() {});
  }

  double _fontSizeDesktop(double base, double min, double max) => (base * widget.scale).clamp(min, max).toDouble();

  void _syncLayout(double width, double height, TextScaler textScaler) {
    if (width <= 0 || height <= 0) return;
    final desktop = _desktop;
    final scale = widget.scale;
    final nodes = _nodes;
    if (!_linesDirty &&
        _engineDesktop == desktop &&
        (_layoutWidth - width).abs() <= 0.5 &&
        (_layoutHeight - height).abs() <= 0.5 &&
        _layoutHasTranslation == widget.showTranslation &&
        _lastScale == scale &&
        _lastScaler == textScaler &&
        _engine.rows.length == nodes.length) {
      return;
    }
    _lastScale = scale;
    _lastScaler = textScaler;
    final mobileFont = (width * 0.076).clamp(28.0, 34.0).toDouble();

    _textStyle = TextStyle(
      fontSize: desktop ? _fontSizeDesktop(30, 24, 34) : mobileFont,
      fontWeight: FontWeight.w700,
      height: desktop ? 1.34 : 1.28,
      letterSpacing: 0,
      color: Colors.white.withValues(alpha: 0.92),
      shadows: [
        Shadow(
          color: Colors.black.withValues(alpha: 0.16),
          blurRadius: desktop ? 14 : 12,
          offset: const Offset(0, 1),
        ),
      ],
    );
    _transStyle = TextStyle(
      fontSize: desktop ? _fontSizeDesktop(17, 15, 20) : (width * 0.048).clamp(18.0, 21.0).toDouble(),
      fontWeight: FontWeight.w500,
      height: desktop ? 1.4 : 1.42,
      color: Colors.white.withValues(alpha: 0.68),
      shadows: [
        Shadow(
          color: Colors.black.withValues(alpha: 0.16),
          blurRadius: desktop ? 14 : 12,
          offset: const Offset(0, 1),
        ),
      ],
    );
    _gap = desktop ? (4 * scale).clamp(2.0, 6.0).toDouble() : 4;
    _padV = desktop ? (11 * scale).clamp(8.0, 14.0).toDouble() : 10;
    _padL = desktop ? (14 * scale).clamp(10.0, 16.0).toDouble() : 0;
    _padR = desktop ? (48 * scale).clamp(40.0, 58.0).toDouble() : 0;

    final contentWidth = math.max(0.0, width - _padL - _padR);
    final heights = <double>[];
    for (final node in nodes) {
      // 间奏行不占文本高度：它的占位由弹簧高度控制，测量值恒为 0。
      if (node.kind != LyricNodeKind.line) {
        heights.add(0.0);
        continue;
      }
      final textPainter = TextPainter(
        text: TextSpan(text: node.text.isEmpty ? '...' : node.text, style: _textStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: null,
      )..layout(maxWidth: contentWidth);
      var h = textPainter.height;
      final translation = node.translation;
      if (widget.showTranslation && translation.isNotEmpty) {
        final transPainter = TextPainter(
          text: TextSpan(text: translation, style: _transStyle),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
          maxLines: null,
        )..layout(maxWidth: contentWidth);
        h += _gap + transPainter.height;
      }
      heights.add(h + _padV * 2);
    }

    final linesDirty = _linesDirty;
    _linesDirty = false;
    final countChanged = _engine.rows.length != nodes.length || linesDirty;
    final layoutChanged = _engineDesktop != desktop;
    final widthChanged = (_layoutWidth - width).abs() > 0.5;
    final heightChanged = (_layoutHeight - height).abs() > 0.5;
    var heightsChanged = _heights.length != heights.length;
    if (!heightsChanged) {
      for (var i = 0; i < heights.length; i++) {
        if ((_heights[i] - heights[i]).abs() > 0.25) {
          heightsChanged = true;
          break;
        }
      }
    }
    final translationChanged = _layoutHasTranslation != widget.showTranslation;

    _layoutWidth = width;
    _layoutHeight = height;
    _layoutHasTranslation = widget.showTranslation;
    _heights = heights;

    if (nodes.isEmpty) {
      if (countChanged || layoutChanged) {
        _engineDesktop = desktop;
        _engine = _makeEngine();
        _engine.reset(const []);
        _activeIndex = -1;
        _intervalLive = false;
      }
      return;
    }

    if (countChanged || layoutChanged) {
      _engineDesktop = desktop;
      _engine = _makeEngine();
      _engine.reset([for (final node in nodes) node.kind]);
      _manualOffset = 0;
      _manualVelocity = 0;
      _returning = false;
      _scanning = false;
      _touching = false;
      _touchPointer = null;
      _cancelReturnTimer();
      _activeIndex = _findActiveIndex(widget.position.value + _lyricLookaheadSeconds);
      _engine.setLineHeights(heights);
      _engine.setViewportHeight(height);
      // 顺序与原版 applyTimeline 一致：先喂间奏目标高度，再立即定位（immediate 会把高度直接吸附）。
      _syncIntervalTargets(widget.position.value);
      _engine.setActive(_activeIndex < 0 ? 0 : _activeIndex, _nowMs, true);
      return;
    }

    if (!widthChanged && !heightChanged && !heightsChanged && !translationChanged) return;

    _engineDesktop = desktop;
    _engine.setLineHeights(heights);
    _engine.setViewportHeight(height);
    _syncIntervalTargets(widget.position.value);
    _engine.setActive(_activeIndex < 0 ? 0 : _activeIndex, _nowMs, true);
  }

  /// 间奏三点行（原版 `.lyric-row--interval` / `.lyric-dots`）：零高度的定位行，
  /// 点位锁在弹簧高度的中点上，按播放进度逐个点亮；不可点、不参与透明度/景深。
  Widget _buildIntervalNode(int index) {
    final row = _engine.rows[index];
    final state = ztIntervalState(_nodes[index], widget.position.value);
    final presence = state.presence;
    final top = row.y + row.height / 2 + _manualOffset;
    // 原版 `.lyric-dots` 的 left：桌面 clamp(10, 14*pc-scale, 16)（即 _padL），移动 0。
    final dotsLeft = _padL;
    // 呼吸相位用挂钟秒；测试模式给固定相位，避免为呼吸常驻 Ticker。
    final breatheAt = _lyricTestMode ? 0.0 : _nowMs / 1000.0;

    final List<Widget> dots = <Widget>[];
    if (presence > 0) {
      for (var j = 0; j < _lyricDotCount; j++) {
        if (j > 0) dots.add(SizedBox(width: _lyricDotGap));
        final visual = ztIntervalDotVisual(
          presence: presence,
          progress: state.progress,
          dot: j,
          seconds: breatheAt,
        );
        dots.add(
          SizedBox(
            width: _lyricDotSize,
            height: _lyricDotSize,
            child: Transform.scale(
              scale: visual.scale.clamp(0.0, 2.0).toDouble(),
              child: Opacity(
                opacity: visual.opacity.clamp(0.0, 1.0).toDouble(),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    return Positioned(
      left: 0,
      top: 0,
      width: _layoutWidth,
      child: Transform.translate(
        offset: Offset(0, top),
        child: SizedBox(
          height: 0,
          width: _layoutWidth,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: dotsLeft,
                top: -_lyricDotSize / 2,
                // 外层 Stack 高度为 0：必须给点行显式高度，否则 10px 圆点会被压成 0。
                height: _lyricDotSize,
                child: IgnorePointer(
                  child: ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: dots)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNode(
    int index,
    bool desktop,
    bool reduced,
    Duration textDuration,
    Duration fastDuration,
    Duration fadeDuration,
  ) {
    final node = _nodes[index];
    if (node.kind == LyricNodeKind.interval) return _buildIntervalNode(index);
    final active = index == _activeIndex;
    final distance = _activeIndex < 0 ? 4 : math.min(4, (index - _activeIndex).abs());
    final opacity = reduced ? 1.0 : _rowOpacities[distance];
    var blur = (!desktop || reduced) ? 0.0 : _rowBlurDesktop[distance];
    if (_viewportHovered || _scanning || _hoveredRow == index) blur = 0;

    final row = _engine.rows[index];
    // 原版 `.lyric-text`：默认 rgba(255,255,255,.92)，当前行与 hover 行提亮到 #fff。
    final hoveredRow = desktop && _hoveredRow == index;
    final textColor = (active || hoveredRow) ? Colors.white : Colors.white.withValues(alpha: 0.92);
    final transColor = active ? Colors.white.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.68);

    final translation = node.translation;
    Widget content = Padding(
      padding: EdgeInsets.fromLTRB(_padL, _padV, _padR, _padV),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedDefaultTextStyle(
            duration: textDuration,
            curve: Curves.easeOut,
            style: _textStyle.copyWith(color: textColor),
            child: Text(node.text.isEmpty ? '...' : node.text),
          ),
          if (widget.showTranslation && translation.isNotEmpty) ...[
            SizedBox(height: _gap),
            AnimatedDefaultTextStyle(
              duration: textDuration,
              curve: Curves.easeOut,
              style: _transStyle.copyWith(color: transColor),
              child: Text(translation),
            ),
          ],
        ],
      ),
    );

    if (desktop) {
      final hovered = hoveredRow;
      content = Stack(
        children: [
          content,
          Positioned(
            right: 14,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  opacity: hovered ? 0.85 : 0,
                  duration: fadeDuration,
                  child: Text(
                    _formatLyricClock(node.start),
                    style: TextStyle(
                      fontSize: 12,
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.35),
                      fontFeatures: const [FontFeature('tnum')],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget rowBody = AnimatedContainer(
      duration: fastDuration,
      curve: ZtMotion.standard,
      decoration: BoxDecoration(
        color: _hoveredRow == index ? Colors.white.withValues(alpha: 0.06) : Colors.transparent,
        borderRadius: BorderRadius.circular(desktop ? ZtRadii.md : 0),
      ),
      child: content,
    );

    rowBody = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (_hoveredRow != index) setState(() => _hoveredRow = index);
      },
      onExit: (_) {
        if (_hoveredRow == index) setState(() => _hoveredRow = -1);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _jumpToNode(index),
        child: rowBody,
      ),
    );

    rowBody = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: blur),
      duration: fadeDuration,
      curve: Curves.easeOut,
      builder: (context, radius, child) {
        if (radius <= 0.05) return child!;
        return ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: radius, sigmaY: radius),
          child: child,
        );
      },
      child: rowBody,
    );

    rowBody = AnimatedOpacity(
      opacity: opacity,
      duration: textDuration,
      curve: Curves.easeOut,
      child: rowBody,
    );

    final top = row.y + _manualOffset;
    final scale = (row.scale * (1 - row.press)).clamp(0.8, 1.1).toDouble();
    return Positioned(
      left: 0,
      top: 0,
      width: _layoutWidth,
      child: Transform.translate(
        offset: Offset(0, top),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: rowBody,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = _desktop;
    final reduced = ZtMotion.reduced(context);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final Duration textDuration = ZtMotion.effective(context, const Duration(milliseconds: 280));
    final Duration fastDuration = ZtMotion.effective(context, ZtMotion.fast);
    final Duration fadeDuration = ZtMotion.effective(context, const Duration(milliseconds: 200));
    final nodes = _nodes;
    final empty = widget.loading || nodes.isEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        final height = constraints.maxHeight.isFinite ? constraints.maxHeight : 0.0;
        _syncLayout(width, height, textScaler);

        final rows = <Widget>[
          if (_engine.rows.length == nodes.length)
            for (var i = 0; i < nodes.length; i++)
              _buildNode(i, desktop, reduced, textDuration, fastDuration, fadeDuration),
        ];

        Widget stage = empty
            ? Center(
                child: Text(
                  widget.loading
                      ? '歌词加载中…'
                      : widget.instrumental
                          ? '纯音乐，请欣赏'
                          : '暂无歌词',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: desktop ? _fontSizeDesktop(21, 18, 24) : 18,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                    color: Colors.white.withValues(alpha: 0.52),
                  ),
                ),
              )
            : Stack(clipBehavior: Clip.hardEdge, children: rows);

        final List<Color> maskColors;
        final List<double> maskStops;
        if (desktop) {
          final safe = height > 0 ? (54 / height).clamp(0.0, 0.5).toDouble() : 0.0;
          final blackStart = math.min(0.84, safe + 0.10);
          maskStops = [0, safe, blackStart, 0.84, 1];
          maskColors = [
            Colors.transparent,
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ];
        } else {
          maskStops = const [0, 0.10, 0.84, 1];
          maskColors = const [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ];
        }

        stage = ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: maskColors,
            stops: maskStops,
          ).createShader(rect),
          child: RepaintBoundary(child: stage),
        );

        final viewport = Positioned.fill(
          child: MouseRegion(
            onEnter: (_) {
              if (!_viewportHovered) setState(() => _viewportHovered = true);
            },
            onExit: (_) {
              if (_viewportHovered || _hoveredRow >= 0) {
                setState(() {
                  _viewportHovered = false;
                  _hoveredRow = -1;
                });
              }
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerSignal: _onPointerSignal,
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              child: stage,
            ),
          ),
        );

        final source = widget.sourceLabel;
        return Stack(
          children: [
            viewport,
            if (source != null && source.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 2,
                child: IgnorePointer(
                  child: Text(
                    '歌词来源：$source${widget.manual ? ' · 手动匹配' : ''}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.34),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
