import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../theme/motion.dart';

/// 播放页环境背景：对照原版 `PlayerBackground.svelte` + `palette.ts`。
///
/// 由封面主色派生 5 个色场（三组径向渐变），在底层缓慢漂移；减少动态时静止，
/// 切换曲目时新旧配色 1100ms 交叉淡入。不依赖图片取色，颜色来自 `track.coverColors`。
///
/// 原版的 `paused` 表示「播放面没打开/正在做模式过渡」，与是否暂停播放无关；
/// Android（`html.mobile-runtime`）下渐变场直接 `animation: none`，所以手持端用 [drift] = false。
class PlayerBackground extends StatefulWidget {
  const PlayerBackground({
    super.key,
    required this.coverColors,
    this.paused = false,
    this.drift = true,
  });

  final List<Color> coverColors;
  final bool paused;

  /// 是否允许色场缓慢漂移（手持端关掉，对应原版的 `animation: none`）。
  final bool drift;

  @override
  State<PlayerBackground> createState() => _PlayerBackgroundState();
}

class _Rgb {
  const _Rgb(this.r, this.g, this.b);

  factory _Rgb.fromColor(Color c) =>
      _Rgb((c.r * 255).roundToDouble(), (c.g * 255).roundToDouble(), (c.b * 255).roundToDouble());

  final double r;
  final double g;
  final double b;

  static _Rgb lerp(_Rgb a, _Rgb b, double t) =>
      _Rgb(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t);

  int get ri => r.round().clamp(0, 255);
  int get gi => g.round().clamp(0, 255);
  int get bi => b.round().clamp(0, 255);

  Color withAlpha(double alpha) =>
      Color.fromARGB((alpha.clamp(0.0, 1.0) * 255).round(), ri, gi, bi);
}

class _FlowColors {
  const _FlowColors({required this.base, required this.fields});

  final _Rgb base;
  final List<_Rgb> fields;
}

const List<_Rgb> _defaultPalette = [
  _Rgb(52, 77, 101),
  _Rgb(110, 58, 83),
  _Rgb(65, 93, 88),
  _Rgb(35, 39, 54),
];

const List<double> _fieldStrengths = [126, 110, 140, 94, 120];

double _linear(double v) {
  final x = v / 255;
  return x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
}

double _luminance(_Rgb c) => 0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b);

/// 近似原版 `representativeColors` 的效果：真实封面在 48x48 缩放 + 分箱平均后，
/// 取出的代表色比渐变端点更灰（混入了暗部与环境色）。实验壳的 `coverColors`
/// 是纯渐变端点，这里先向自身亮度灰做少量混合，避免背景比原版更艳。
_Rgb _desaturate(_Rgb c, [double amount = 0.15]) {
  final gray = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
  return _Rgb(
    c.r + (gray - c.r) * amount,
    c.g + (gray - c.g) * amount,
    c.b + (gray - c.b) * amount,
  );
}

List<_Rgb> _paletteFromCover(List<Color> cover) {
  if (cover.isEmpty) return _defaultPalette;
  final a = _desaturate(_Rgb.fromColor(cover.first));
  final b = _desaturate(_Rgb.fromColor(cover.length > 1 ? cover[1] : cover.first));
  const shade = _Rgb(22, 22, 30);
  return [
    a,
    b,
    _Rgb.lerp(a, b, 0.5),
    _Rgb.lerp(a, shade, 0.42),
    _Rgb.lerp(b, shade, 0.3),
  ];
}

/// 对应原版 `flowColors`：保留封面色相与明暗差，并把每个色场的相对亮度压在 0.14 以内，
/// 保证白色歌词的对比度（≥ 5.5:1）。
_FlowColors _flowColors(List<_Rgb> colors) {
  final src = colors.isEmpty ? _defaultPalette : colors;
  var darkest = src.first;
  for (final c in src) {
    if (_luminance(c) <= _luminance(darkest)) darkest = c;
  }
  final base = _Rgb(12 + darkest.r * 0.095, 12 + darkest.g * 0.095, 12 + darkest.b * 0.095);
  final fields = <_Rgb>[];
  for (var i = 0; i < _fieldStrengths.length; i++) {
    final source = src[i % src.length];
    final peak = math.max(source.r, math.max(source.g, source.b));
    final mix = peak < 1
        ? const _Rgb(1, 1, 1)
        : _Rgb(source.r / peak, source.g / peak, source.b / peak);
    final target = _fieldStrengths[i] * (0.53 + 0.47 * math.sqrt(peak / 255));
    var rgb = _Rgb(13 + mix.r * target, 13 + mix.g * target, 13 + mix.b * target);
    final lum = _luminance(rgb);
    if (lum > 0.14) {
      final factor = math.sqrt(0.14 / lum);
      rgb = _Rgb(
        (rgb.r * factor).floorToDouble(),
        (rgb.g * factor).floorToDouble(),
        (rgb.b * factor).floorToDouble(),
      );
    }
    while (_luminance(rgb) > 0.14) {
      rgb = _Rgb((rgb.r * 0.98).floorToDouble(), (rgb.g * 0.98).floorToDouble(), (rgb.b * 0.98).floorToDouble());
    }
    fields.add(rgb);
  }
  return _FlowColors(base: base, fields: fields);
}

class _AmbientData {
  _AmbientData({required this.from, required this.to, required this.time, required this.fade});

  _FlowColors from;
  _FlowColors to;
  double time;
  double fade;
}

class _PlayerBackgroundState extends State<PlayerBackground> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final Stopwatch _wall = Stopwatch()..start();
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  late final _AmbientData _data;
  double _tStart = 0;
  double _fadeStartMs = 0;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    final flow = _flowColors(_paletteFromCover(widget.coverColors));
    _data = _AmbientData(from: flow, to: flow, time: 0, fade: 1);
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = ZtMotion.reduced(context);
    if (_reduced && _data.fade < 1) {
      _data.fade = 1;
      _data.from = _data.to;
      _frame.value++;
    }
    _syncRun();
  }

  @override
  void didUpdateWidget(covariant PlayerBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.coverColors, widget.coverColors)) {
      final next = _flowColors(_paletteFromCover(widget.coverColors));
      _data.from = _data.to;
      _data.to = next;
      if (_reduced) {
        _data.from = next;
        _data.fade = 1;
      } else {
        _data.fade = 0;
        _fadeStartMs = _wall.elapsedMilliseconds.toDouble();
      }
      _frame.value++;
    }
    _syncRun();
  }

  void _syncRun() {
    final fadeRunning = _data.fade < 1;
    final drifting = widget.drift && !widget.paused && !_reduced;
    final animate = drifting || fadeRunning;
    if (animate && !_ticker.isActive) {
      _ticker.start();
    } else if (!animate && _ticker.isActive) {
      _ticker.stop();
      _tStart = _data.time;
    }
  }

  void _onTick(Duration elapsed) {
    final wallMs = _wall.elapsedMilliseconds.toDouble();
    final moving = widget.drift && !widget.paused && !_reduced;
    if (moving) {
      _data.time = _tStart + elapsed.inMicroseconds / 1e6;
    } else {
      _data.time = _tStart;
    }
    _data.fade = ((wallMs - _fadeStartMs) / 1100).clamp(0.0, 1.0).toDouble();
    _frame.value++;
    if (_data.fade >= 1 && !moving) {
      _tStart = _data.time;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.stop();
    _ticker.dispose();
    _frame.dispose();
    _wall.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _AmbientPainter(_data, _frame),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _FlowKey {
  const _FlowKey(this.tx, this.ty, this.rot, this.scale);

  final double tx;
  final double ty;
  final double rot;
  final double scale;
}

const List<_FlowKey> _flowAKeys = [
  _FlowKey(-0.13, -0.09, -7, 1.06),
  _FlowKey(0.02, 0.12, 2, 1.15),
  _FlowKey(0.15, -0.06, 9, 1.08),
];

const List<_FlowKey> _flowBKeys = [
  _FlowKey(0.13, 0.10, 8, 1.10),
  _FlowKey(-0.11, 0.02, -6, 1.18),
  _FlowKey(-0.04, -0.14, -9, 1.08),
];

const List<_FlowKey> _flowCKeys = [
  _FlowKey(-0.14, 0.12, 0, 1.12),
  _FlowKey(0.14, 0.05, 0, 0.98),
  _FlowKey(0.04, -0.13, 0, 1.18),
];

_FlowKey _lerpFlowKey(_FlowKey a, _FlowKey b, double t) => _FlowKey(
      a.tx + (b.tx - a.tx) * t,
      a.ty + (b.ty - a.ty) * t,
      a.rot + (b.rot - a.rot) * t,
      a.scale + (b.scale - a.scale) * t,
    );

/// 复刻 CSS `animation: flow-* Ns alternate infinite`（含负 delay）。
_FlowKey _sampleFlow(int layer, double tSeconds) {
  final double period;
  final double mid;
  final double phase;
  final List<_FlowKey> keys;
  if (layer == 0) {
    period = 18;
    mid = 0.48;
    phase = tSeconds;
    keys = _flowAKeys;
  } else if (layer == 1) {
    period = 23;
    mid = 0.54;
    phase = tSeconds + 8;
    keys = _flowBKeys;
  } else {
    period = 27;
    mid = 0.42;
    phase = tSeconds + 14;
    keys = _flowCKeys;
  }
  var u = ((phase / period) % 2.0).toDouble();
  if (u > 1) u = 2.0 - u;
  if (u <= mid) return _lerpFlowKey(keys[0], keys[1], u / mid);
  return _lerpFlowKey(keys[1], keys[2], (u - mid) / (1 - mid));
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.data, Listenable repaint) : super(repaint: repaint);

  final _AmbientData data;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final fade = data.fade.clamp(0.0, 1.0).toDouble();
    if (fade >= 1) {
      _paintFlow(canvas, size, data.to, data.time);
    } else {
      _paintFlow(canvas, size, data.from, data.time);
      canvas.saveLayer(rect, Paint()..color = Color.fromRGBO(0, 0, 0, fade));
      _paintFlow(canvas, size, data.to, data.time);
      canvas.restore();
    }
    _paintVeil(canvas, size);
  }

  void _paintFlow(Canvas canvas, Size size, _FlowColors flow, double t) {
    canvas.drawRect(Offset.zero & size, Paint()..color = flow.base.withAlpha(1));
    final box = Rect.fromLTWH(-0.24 * size.width, -0.24 * size.height, 1.48 * size.width, 1.48 * size.height);
    _paintField(canvas, size, box, flow, 0, t);
    _paintField(canvas, size, box, flow, 1, t);
    _paintField(canvas, size, box, flow, 2, t);
  }

  void _paintField(Canvas canvas, Size size, Rect box, _FlowColors flow, int layer, double t) {
    final k = _sampleFlow(layer, t);
    canvas.save();
    canvas.translate(size.width / 2 + k.tx * box.width, size.height / 2 + k.ty * box.height);
    canvas.rotate(k.rot * math.pi / 180);
    canvas.scale(k.scale, k.scale);
    canvas.translate(-size.width / 2, -size.height / 2);
    if (layer == 0) {
      _ellipse(canvas, box, 0.24, 0.29, 0.58, 0.64, flow.fields[0], const [0, 0.30, 1], const [0.98, 0.75, 0]);
      _ellipse(canvas, box, 0.79, 0.78, 0.53, 0.61, flow.fields[1], const [0, 0.34, 1], const [0.97, 0.60, 0]);
    } else if (layer == 1) {
      _ellipse(canvas, box, 0.71, 0.24, 0.55, 0.58, flow.fields[2], const [0, 0.27, 1], const [0.92, 0.65, 0]);
      _ellipse(canvas, box, 0.24, 0.78, 0.57, 0.61, flow.fields[3], const [0, 0.32, 1], const [0.88, 0.52, 0]);
    } else {
      _ellipse(canvas, box, 0.48, 0.52, 0.58, 0.49, flow.fields[4], const [0, 0.31, 1], const [0.70, 0.38, 0]);
    }
    canvas.restore();
  }

  void _ellipse(
    Canvas canvas,
    Rect box,
    double px,
    double py,
    double rw,
    double rh,
    _Rgb color,
    List<double> stops,
    List<double> alphas,
  ) {
    final cx = box.left + box.width * px;
    final cy = box.top + box.height * py;
    final rx = box.width * rw;
    final ry = box.height * rh;
    if (rx <= 0.5 || ry <= 0.5) return;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(rx / ry, 1);
    final rect = Rect.fromCircle(center: Offset.zero, radius: ry);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [for (var i = 0; i < alphas.length; i++) color.withAlpha(alphas[i])],
        stops: stops,
      ).createShader(rect);
    canvas.drawRect(rect, paint);
    canvas.restore();
  }

  /// 原版 `.ambient-veil`：径向暗角 + 120° 线性压暗，保证歌词可读。
  void _paintVeil(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width * 0.5, size.height * 0.44);
    var maxRadius = 0.0;
    for (final corner in [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ]) {
      final d = (corner - center).distance;
      if (d > maxRadius) maxRadius = d;
    }
    if (maxRadius > 0) {
      final radial = Paint()
        ..shader = RadialGradient(
          colors: const [Color(0x140A0A0F), Color(0x8A06060A)],
          stops: const [0.16, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: maxRadius));
      canvas.drawRect(rect, radial);
    }
    final linear = Paint()
      ..shader = const LinearGradient(
        begin: Alignment(-0.866, -0.5),
        end: Alignment(0.866, 0.5),
        colors: [
          Color(0x05000000),
          Color(0x14000000),
          Color(0x3B000000),
        ],
        stops: [0, 0.5, 1],
      ).createShader(rect);
    canvas.drawRect(rect, linear);
  }

  @override
  bool shouldRepaint(covariant _AmbientPainter oldDelegate) => true;
}
