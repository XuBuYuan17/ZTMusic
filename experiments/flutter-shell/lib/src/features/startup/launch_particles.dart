import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 启动动画第 03 阶段「音刃」的纸屑粒子，对照
/// `origin/DEV:src/lib/components/launch/LaunchParticles.svelte`：
/// 每次 [burst] 递增时从画面中心喷出 24 颗纸屑（纸片 + 朱砂圆点），
/// 逐帧衰减、受轻微重力与阻尼，寿命耗尽自动移除。
class LaunchParticles extends StatefulWidget {
  const LaunchParticles({
    super.key,
    required this.burst,
    required this.accent,
    required this.paper,
    required this.enabled,
  });

  final int burst;
  final Color accent;
  final Color paper;
  final bool enabled;

  @override
  State<LaunchParticles> createState() => _LaunchParticlesState();
}

class _LaunchParticle {
  _LaunchParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.rot,
    required this.vRot,
    required this.decay,
    required this.paper,
  });

  double x;
  double y;
  double vx;
  double vy;
  double size;
  double rot;
  double vRot;
  double life = 1;
  final double decay;
  final bool paper;
}

class _LaunchParticlesState extends State<LaunchParticles>
    with SingleTickerProviderStateMixin {
  final List<_LaunchParticle> _particles = <_LaunchParticle>[];
  final math.Random _rng = math.Random();
  late final Ticker _ticker = createTicker(_onTick);
  Duration? _lastElapsed;
  int _lastBurst = 0;
  Size _size = Size.zero;

  @override
  void didUpdateWidget(covariant LaunchParticles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.burst > 0 && widget.burst != _lastBurst) {
      _lastBurst = widget.burst;
      if (widget.enabled) _spawn(24);
    }
  }

  void _spawn(int count) {
    final double w = _size.width;
    final double h = _size.height;
    if (w <= 0 || h <= 0) return;
    final double scale =
        math.min(1.7, math.max(1, math.min(w, h) / 390)).toDouble();
    final double cx = w / 2;
    final double cy = h / 2 - math.min(28, h * 0.035);
    for (int i = 0; i < count; i++) {
      final double angle = _rng.nextDouble() * math.pi * 2;
      final double speed = (0.6 + _rng.nextDouble() * 1.9) * scale;
      _particles.add(
        _LaunchParticle(
          x: cx + (_rng.nextDouble() - 0.5) * 18,
          y: cy + (_rng.nextDouble() - 0.5) * 18,
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed - 0.35,
          size: (2 + _rng.nextDouble() * 3.5) * scale,
          rot: _rng.nextDouble() * math.pi,
          vRot: (_rng.nextDouble() - 0.5) * 0.08,
          decay: 0.008 + _rng.nextDouble() * 0.01,
          paper: _rng.nextDouble() > 0.45,
        ),
      );
    }
    if (!_ticker.isActive) {
      _lastElapsed = null;
      _ticker.start();
    }
    setState(() {});
  }

  void _onTick(Duration elapsed) {
    final Duration? last = _lastElapsed;
    _lastElapsed = elapsed;
    // 原版按 requestAnimationFrame 逐帧推进（约 60fps），这里按真实帧间隔折算。
    final double steps =
        last == null ? 1.0 : ((elapsed - last).inMicroseconds / 16666.7)
            .clamp(0.25, 3.0)
            .toDouble();
    final double damping = math.pow(0.985, steps).toDouble();
    for (int i = _particles.length - 1; i >= 0; i--) {
      final _LaunchParticle p = _particles[i];
      p.x += p.vx * steps;
      p.y += p.vy * steps;
      p.vx *= damping;
      p.vy = p.vy * damping - 0.004 * steps;
      p.rot += p.vRot * steps;
      p.life -= p.decay * steps;
      if (p.life <= 0) _particles.removeAt(i);
    }
    if (_particles.isEmpty) {
      _ticker.stop();
      _lastElapsed = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _ParticlesPainter(
                particles: _particles,
                accent: widget.accent,
                paper: widget.paper,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ParticlesPainter extends CustomPainter {
  const _ParticlesPainter({
    required this.particles,
    required this.accent,
    required this.paper,
  });

  final List<_LaunchParticle> particles;
  final Color accent;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    if (particles.isEmpty) return;
    final Paint paint = Paint();
    for (final _LaunchParticle p in particles) {
      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.rot);
      final double alpha = math.max(0, p.life * 0.72).toDouble();
      if (p.paper) {
        final Rect rect = Rect.fromCenter(
          center: Offset.zero,
          width: p.size * 2,
          height: p.size * 0.9,
        );
        paint
          ..style = PaintingStyle.fill
          ..color = paper.withValues(alpha: alpha);
        canvas.drawRect(rect, paint);
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = accent.withValues(alpha: alpha);
        canvas.drawRect(rect, paint);
      } else {
        paint
          ..style = PaintingStyle.fill
          ..color = accent.withValues(alpha: alpha);
        canvas.drawCircle(Offset.zero, p.size * 0.45, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlesPainter oldDelegate) => true;
}
