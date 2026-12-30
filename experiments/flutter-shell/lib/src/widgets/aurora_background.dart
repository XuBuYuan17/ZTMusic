import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// 动画极光背景。
///
/// 对照 WebView 版的做法：每帧只用 3 个径向渐变圆（无 blur、无 backdrop-filter）
/// 直接画在同一个 canvas 上，成本应显著低于 web 的全屏动画渐变 + 合成层。
class AuroraBackground extends StatefulWidget {
  const AuroraBackground({super.key});

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 尊重系统「减少动态效果」：停掉循环动画，保留一个静止的渐变画面。
    if (ZtMotion.reduced(context)) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = ZtMotion.reduced(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _AuroraPainter(reduced ? 0.32 : _controller.value),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _Blob {
  const _Blob(this.color, this.radiusFactor, this.phaseOffset, this.orbitX,
      this.orbitY, this.centerX, this.centerY);

  final Color color;
  final double radiusFactor;
  final double phaseOffset;
  final double orbitX;
  final double orbitY;
  final double centerX;
  final double centerY;
}

const _blobs = [
  _Blob(Color(0xFF6C5CE7), 0.62, 0.0, 0.12, 0.08, 0.28, 0.30),
  _Blob(Color(0xFF00C2A8), 0.52, 0.33, 0.10, 0.10, 0.72, 0.44),
  _Blob(Color(0xFFFF7675), 0.42, 0.66, 0.14, 0.07, 0.50, 0.78),
];

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.phase);

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B0F1E), Color(0xFF131A2E)],
        ).createShader(rect),
    );

    final unit = size.shortestSide;
    for (final blob in _blobs) {
      final angle = 2 * math.pi * (phase + blob.phaseOffset);
      final center = Offset(
        size.width * (blob.centerX + blob.orbitX * math.sin(angle)),
        size.height * (blob.centerY + blob.orbitY * math.cos(angle)),
      );
      final radius = unit * blob.radiusFactor;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              blob.color.withValues(alpha: 0.55),
              blob.color.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
