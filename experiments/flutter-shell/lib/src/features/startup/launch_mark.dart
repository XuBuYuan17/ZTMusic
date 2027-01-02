import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'launch_timeline.dart';

/// 启动动画主图形：筝线/琴弦/音刃/折纸（御币 + 播放键）。
/// 逐项对照 `origin/DEV:src/lib/components/launch/LaunchMark.svelte`
/// 的 SVG 几何、CSS 关键帧、缓动与延迟。
class LaunchMark extends StatelessWidget {
  const LaunchMark({
    super.key,
    required this.size,
    required this.elapsedMs,
    required this.quick,
    required this.accent,
    required this.line,
    required this.paperFill,
  });

  final double size;
  final double elapsedMs;
  final bool quick;
  final Color accent;
  final Color line;
  final Color paperFill;

  @override
  Widget build(BuildContext context) {
    final int stage = launchStageOf(elapsedMs, quick: quick);
    // `.logo-core-svg`：stage-3 回弹（launch-recoil 380ms snap both），
    // stage-4 过渡到 translateY(-16px) scale(0.92)（320ms expo-out）。
    double scale = 1.0;
    double ty = 0.0;
    if (quick) {
      scale = 0.92;
      ty = -16;
    } else if (stage == 3) {
      final double p = launchPhase(elapsedMs, kLaunchStage3At, 380);
      scale = launchKeyframes(
        p,
        kLaunchEaseSnap,
        const <(double, double)>[(0, 1), (0.35, 1.065), (1, 1)],
      );
    } else if (stage == 4) {
      final double t = kLaunchEaseOutExpo
          .transform(launchPhase(elapsedMs, kLaunchStage4At, 320));
      scale = 1 + (0.92 - 1) * t;
      ty = -16 * t;
    }
    final Matrix4 transform = Matrix4.translationValues(0, ty, 0)
      ..multiply(Matrix4.diagonal3Values(scale, scale, 1));
    return SizedBox(
      width: size,
      height: size,
      child: Transform(
        alignment: Alignment.center,
        transform: transform,
        child: CustomPaint(
          painter: _LaunchMarkPainter(
            elapsedMs: elapsedMs,
            quick: quick,
            accent: accent,
            line: line,
            paperFill: paperFill,
          ),
        ),
      ),
    );
  }
}

final Path _sparkPath = Path()
  ..moveTo(88, 45)
  ..lineTo(89.5, 55.5)
  ..lineTo(100, 57)
  ..lineTo(89.5, 58.5)
  ..lineTo(88, 69)
  ..lineTo(86.5, 58.5)
  ..lineTo(76, 57)
  ..lineTo(86.5, 55.5)
  ..close();

final Path _playSolidPath = Path()
  ..moveTo(76, 56)
  ..cubicTo(76, 49.2, 83.4, 45.2, 89.2, 48.6)
  ..lineTo(153, 93.2)
  ..cubicTo(158.4, 96.8, 158.4, 103.2, 153, 106.8)
  ..lineTo(89.2, 151.4)
  ..cubicTo(83.4, 154.8, 76, 150.8, 76, 144)
  ..close();

final Path _playCutoutPath = Path()
  ..moveTo(93.5, 84)
  ..cubicTo(93.5, 80.7, 97.1, 78.8, 99.9, 80.6)
  ..lineTo(122.5, 96.8)
  ..cubicTo(124.8, 98.5, 124.8, 101.5, 122.5, 103.2)
  ..lineTo(99.9, 119.4)
  ..cubicTo(97.1, 121.2, 93.5, 119.3, 93.5, 116)
  ..close();

final Path _knotLoop = Path()
  ..moveTo(88, 57)
  ..cubicTo(77.5, 49, 72.5, 59, 80, 62.5)
  ..cubicTo(83.5, 64, 86, 61, 88, 57);
final Path _knotUp = Path()
  ..moveTo(88, 57)
  ..cubicTo(85, 46, 81.5, 42.5, 78.5, 41);
final Path _knotRightUp = Path()
  ..moveTo(88, 57)
  ..cubicTo(95, 49.5, 102, 47, 107, 46.5);
final Path _knotRight = Path()
  ..moveTo(88, 57)
  ..cubicTo(95.5, 55.5, 101.5, 56.5, 106.5, 58.5);

class _AcousticBar {
  const _AcousticBar(this.rect, this.radius, this.delayMs);
  final Rect rect;
  final double radius;
  final int delayMs;
}

const List<_AcousticBar> _acousticBars = <_AcousticBar>[
  _AcousticBar(Rect.fromLTWH(148, 88, 22, 2), 1, 20),
  _AcousticBar(Rect.fromLTWH(158, 99, 28, 2.4), 1.2, 70),
  _AcousticBar(Rect.fromLTWH(148, 110, 18, 2), 1, 120),
  _AcousticBar(Rect.fromLTWH(18, 99, 20, 2), 1, 170),
];

class _LaunchMarkPainter extends CustomPainter {
  const _LaunchMarkPainter({
    required this.elapsedMs,
    required this.quick,
    required this.accent,
    required this.line,
    required this.paperFill,
  });

  final double elapsedMs;
  final bool quick;
  final Color accent;
  final Color line;
  final Color paperFill;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 200);
    final int stage = launchStageOf(elapsedMs, quick: quick);
    _paintSpark(canvas, stage);
    _paintStaffArcs(canvas, stage);
    _paintAcousticBars(canvas, stage);
    _paintPlay(canvas, stage);
    _paintShide(canvas, stage);
    _paintKnotTop(canvas, stage);
    canvas.restore();
  }

  /// `.knot-spark`：stage-1 的 280ms 星火（delay 230ms）。
  void _paintSpark(Canvas canvas, int stage) {
    if (quick || stage != 1) return;
    final double p = launchPhase(elapsedMs, 230, 280);
    if (p <= 0) return;
    final double opacity = launchKeyframes(
      p,
      kLaunchEaseOutExpo,
      const <(double, double)>[(0, 0), (0.35, 1), (1, 0)],
    );
    if (opacity <= 0) return;
    final double scale = launchKeyframes(
      p,
      kLaunchEaseOutExpo,
      const <(double, double)>[(0, 0.2), (0.35, 1.25), (1, 2.2)],
    );
    final double rot = launchKeyframes(
      p,
      kLaunchEaseOutExpo,
      const <(double, double)>[(0, 0), (0.35, 12), (1, 45)],
    );
    canvas.save();
    canvas.translate(88, 57);
    canvas.rotate(rot * math.pi / 180);
    canvas.scale(scale);
    canvas.translate(-88, -57);
    canvas.drawPath(
      _sparkPath,
      Paint()..color = accent.withValues(alpha: accent.a * opacity),
    );
    canvas.restore();
  }

  /// `.staff-arc`：stage-3 描线（620ms expo-out），stage-4 常驻自转（28s 线性）。
  void _paintStaffArcs(Canvas canvas, int stage) {
    double opacity = 0;
    double dashOffset = 260;
    double scale = 1;
    double rot = 0;
    if (quick) {
      opacity = 0.28;
      dashOffset = 0;
    } else if (stage == 3) {
      final double p = launchPhase(elapsedMs, kLaunchStage3At, 620);
      dashOffset = launchKeyframes(
        p,
        kLaunchEaseOutExpo,
        const <(double, double)>[(0, 260), (0.4, 90), (1, 0)],
      );
      opacity = launchKeyframes(
        p,
        kLaunchEaseOutExpo,
        const <(double, double)>[(0, 0), (0.4, 0.9), (1, 0.55)],
      );
      scale = launchKeyframes(
        p,
        kLaunchEaseOutExpo,
        const <(double, double)>[(0, 0.72), (0.4, 0.92), (1, 1)],
      );
      rot = launchKeyframes(
        p,
        kLaunchEaseOutExpo,
        const <(double, double)>[(0, -25), (0.4, -8), (1, 0)],
      );
    } else if (stage == 4) {
      opacity = 0.28;
      dashOffset = 0;
      rot = ((elapsedMs - kLaunchStage4At) / 28000) * 360;
    }
    if (opacity <= 0) return;
    canvas.save();
    canvas.translate(100, 100);
    canvas.rotate(rot * math.pi / 180);
    canvas.scale(scale);
    canvas.translate(-100, -100);
    _drawDashedCircle(
      canvas,
      radius: 82,
      dashOffset: dashOffset,
      paint: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: accent.a * opacity),
    );
    _drawDashedCircle(
      canvas,
      radius: 74,
      dashOffset: dashOffset,
      paint: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..strokeCap = StrokeCap.round
        ..color = line.withValues(alpha: line.a * opacity),
    );
    canvas.restore();
  }

  /// CSS `stroke-dasharray: 260; stroke-dashoffset: <offset>` 沿圆周的虚线弧。
  void _drawDashedCircle(
    Canvas canvas, {
    required double radius,
    required double dashOffset,
    required Paint paint,
  }) {
    const double dash = 260;
    const double period = 520;
    final Path circle = Path()
      ..addOval(Rect.fromCircle(center: const Offset(100, 100), radius: radius));
    final Iterator<ui.PathMetric> metrics = circle.computeMetrics().iterator;
    if (!metrics.moveNext()) return;
    final ui.PathMetric metric = metrics.current;
    final double total = metric.length;
    final int k0 = ((-dashOffset) / period).floor() - 1;
    for (int k = k0; k <= k0 + 5; k++) {
      final double s = -dashOffset + k * period;
      final double e = s + dash;
      if (e <= 0 || s >= total) continue;
      final double a = math.max(0, s);
      final double b = math.min(total, e);
      if (b > a) canvas.drawPath(metric.extractPath(a, b), paint);
    }
  }

  /// `.acoustic-bar`：stage-3 四根声波条依次弹出（460ms expo-out，延迟 20/70/120/170ms）；
  /// stage-4（非 quick）按原版 CSS 规则回到基础隐藏态，quick 秒进保持 0.38 静置态。
  void _paintAcousticBars(Canvas canvas, int stage) {
    double opacity = 0;
    double scaleX = 1;
    double tx = 0;
    if (quick) {
      opacity = 0.38;
    } else if (stage == 3) {
      for (final _AcousticBar bar in _acousticBars) {
        final double p =
            launchPhase(elapsedMs, kLaunchStage3At + bar.delayMs, 460);
        final double barOpacity = launchKeyframes(
          p,
          kLaunchEaseOutExpo,
          const <(double, double)>[(0, 0), (0.35, 1), (1, 0.38)],
        );
        if (barOpacity <= 0) continue;
        scaleX = launchKeyframes(
          p,
          kLaunchEaseOutExpo,
          const <(double, double)>[(0, 0.1), (0.35, 1.35), (1, 1)],
        );
        tx = launchKeyframes(
          p,
          kLaunchEaseOutExpo,
          const <(double, double)>[(0, -8), (0.35, 6), (1, 0)],
        );
        _drawBar(canvas, bar, barOpacity, scaleX, tx);
      }
      return;
    } else {
      return;
    }
    for (final _AcousticBar bar in _acousticBars) {
      _drawBar(canvas, bar, opacity, scaleX, tx);
    }
  }

  void _drawBar(
    Canvas canvas,
    _AcousticBar bar,
    double opacity,
    double scaleX,
    double tx,
  ) {
    final Rect r = bar.rect;
    canvas.save();
    canvas.translate(r.center.dx + tx, r.center.dy);
    canvas.scale(scaleX, 1);
    canvas.translate(-r.center.dx, -r.center.dy);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(bar.radius)),
      Paint()..color = accent.withValues(alpha: accent.a * opacity),
    );
    canvas.restore();
  }

  /// `.play-mask-group`：stage-2 斜切擦除揭示播放键（520ms expo-out，delay 30ms）。
  void _paintPlay(Canvas canvas, int stage) {
    if (quick || stage >= 3) {
      canvas.drawPath(_playSolidPath, Paint()..color = accent);
      canvas.drawPath(_playCutoutPath, Paint()..color = paperFill);
      return;
    }
    if (stage != 2) return;
    final double t = kLaunchEaseOutExpo
        .transform(launchPhase(elapsedMs, kLaunchStage2At + 30, 520));
    const List<(double, double)> from = <(double, double)>[
      (0, 0),
      (0.10, 0),
      (0, 1),
      (0, 1),
    ];
    const List<(double, double)> to = <(double, double)>[
      (-0.2, -0.2),
      (1.3, -0.2),
      (1.3, 1.3),
      (-0.2, 1.3),
    ];
    // clip-path 百分比相对 fill-box（播放键组包围盒）。
    const Rect box = Rect.fromLTRB(76, 48, 156, 153);
    final Path clip = Path();
    for (int i = 0; i < 4; i++) {
      final double nx = from[i].$1 + (to[i].$1 - from[i].$1) * t;
      final double ny = from[i].$2 + (to[i].$2 - from[i].$2) * t;
      final double x = box.left + nx * box.width;
      final double y = box.top + ny * box.height;
      if (i == 0) {
        clip.moveTo(x, y);
      } else {
        clip.lineTo(x, y);
      }
    }
    clip.close();
    canvas.save();
    canvas.translate(-10 * (1 - t), 6 * (1 - t));
    canvas.clipPath(clip);
    canvas.drawPath(_playSolidPath, Paint()..color = accent);
    canvas.drawPath(_playCutoutPath, Paint()..color = paperFill);
    canvas.restore();
  }

  /// `.shide-layer`：stage-2 三张御币折纸依次翻出（500ms snap，延迟 70/150/230ms）。
  void _paintShide(Canvas canvas, int stage) {
    const List<(double centerY, int delayMs)> layers = <(double, int)>[
      (123, 230),
      (100.5, 150),
      (78, 70),
    ];
    for (final (double centerY, int delayMs) in layers) {
      double opacity = 1;
      double rotY = 0;
      double rotX = 0;
      double tx = 0;
      double scale = 1;
      if (quick || stage >= 3) {
        opacity = 1;
      } else if (stage == 2) {
        final double p =
            launchPhase(elapsedMs, kLaunchStage2At + delayMs, 500);
        if (p <= 0) continue;
        opacity = launchKeyframes(
          p,
          kLaunchEaseSnap,
          const <(double, double)>[(0, 0), (0.6, 1), (1, 1)],
        );
        rotY = launchKeyframes(
          p,
          kLaunchEaseSnap,
          const <(double, double)>[(0, -82), (0.6, 14), (1, 0)],
        );
        rotX = launchKeyframes(
          p,
          kLaunchEaseSnap,
          const <(double, double)>[(0, 24), (0.6, -6), (1, 0)],
        );
        tx = launchKeyframes(
          p,
          kLaunchEaseSnap,
          const <(double, double)>[(0, 8), (0.6, -2), (1, 0)],
        );
        scale = launchKeyframes(
          p,
          kLaunchEaseSnap,
          const <(double, double)>[(0, 0.86), (0.6, 1.03), (1, 1)],
        );
      } else {
        continue;
      }
      if (opacity <= 0) continue;
      // transform-origin: fill-box 78% 15%（包围盒中心相对偏移约 +11.97, -13.52）。
      final double ox = 84.97;
      final double oy = centerY - 13.52;
      final Matrix4 m = Matrix4.translationValues(ox, oy, 0)
        ..multiply(Matrix4.identity()..setEntry(3, 2, 1 / 600))
        ..multiply(Matrix4.rotationY(rotY * math.pi / 180))
        ..multiply(Matrix4.rotationX(rotX * math.pi / 180))
        ..multiply(Matrix4.translationValues(tx, 0, 0))
        ..multiply(Matrix4.diagonal3Values(scale, scale, 1))
        ..multiply(Matrix4.translationValues(-ox, -oy, 0));
      canvas.save();
      canvas.transform(m.storage);
      canvas.translate(73, centerY);
      canvas.rotate(-38 * math.pi / 180);
      final RRect rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 41, height: 17),
        const Radius.circular(3.8),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = paperFill.withValues(alpha: paperFill.a * opacity),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round
          ..color = accent.withValues(alpha: accent.a * opacity),
      );
      canvas.restore();
    }
  }

  /// `.knot-top`：stage-1 绳结弹出（260ms snap，delay 240ms），stage-2 起保持。
  void _paintKnotTop(Canvas canvas, int stage) {
    double opacity = 1;
    double scale = 1;
    double rot = 0;
    if (quick || stage >= 2) {
      opacity = 1;
    } else {
      final double p = launchPhase(elapsedMs, 240, 260);
      opacity = launchKeyframes(
        p,
        kLaunchEaseSnap,
        const <(double, double)>[(0, 0), (1, 1)],
      );
      scale = launchKeyframes(
        p,
        kLaunchEaseSnap,
        const <(double, double)>[(0, 0.4), (1, 1)],
      );
      rot = launchKeyframes(
        p,
        kLaunchEaseSnap,
        const <(double, double)>[(0, -18), (1, 0)],
      );
    }
    if (opacity <= 0) return;
    canvas.save();
    canvas.translate(88, 57);
    canvas.rotate(rot * math.pi / 180);
    canvas.scale(scale);
    canvas.translate(-88, -57);
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = accent.withValues(alpha: accent.a * opacity);
    canvas.drawLine(
      const Offset(88, 57),
      const Offset(81.5, 71.5),
      stroke..strokeWidth = 2.3,
    );
    canvas.drawPath(_knotLoop, stroke..strokeWidth = 2.1);
    canvas.drawPath(_knotUp, stroke..strokeWidth = 2.0);
    canvas.drawPath(_knotRightUp, stroke..strokeWidth = 2.0);
    canvas.drawPath(_knotRight, stroke..strokeWidth = 2.0);
    canvas.drawCircle(
      const Offset(88, 57),
      2.7,
      Paint()..color = accent.withValues(alpha: accent.a * opacity),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LaunchMarkPainter oldDelegate) =>
      oldDelegate.elapsedMs != elapsedMs ||
      oldDelegate.quick != quick ||
      oldDelegate.accent != accent ||
      oldDelegate.line != line ||
      oldDelegate.paperFill != paperFill;
}
