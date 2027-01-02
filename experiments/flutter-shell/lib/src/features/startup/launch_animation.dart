import 'dart:async' show Timer;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import 'launch_mark.dart';
import 'launch_particles.dart';
import 'launch_timeline.dart';

/// 启动动画（冷启动首页覆盖层），1:1 对照
/// `origin/DEV:src/lib/components/LaunchAnimation.svelte` + `launch/*`：
/// 01 拉弦（0ms）→ 02 折纸（520ms）→ 03 音刃（1250ms，纸屑喷发）→ 04 落位（1880ms），
/// 2700ms 播完，随后 240ms 淡出卸载；同一会话二次挂载 / `?launch` 规则与 reduced-motion 同样对齐。
/// 点击任意位置或按 Enter / Space / Esc 跳过。
class LaunchAnimation extends ConsumerStatefulWidget {
  const LaunchAnimation({super.key, this.onFinished});

  /// 动画结束（或被跳过 / 淡出完成）时回调，只会触发一次。
  final VoidCallback? onFinished;

  @override
  ConsumerState<LaunchAnimation> createState() => _LaunchAnimationState();
}

class _LaunchAnimationState extends ConsumerState<LaunchAnimation>
    with TickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: kLaunchTotalMs),
  )
    ..addListener(_onTimelineTick)
    ..addStatusListener(_onTimelineStatus);
  late final AnimationController _outroController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: kLaunchOutroMs),
  )..addStatusListener(_onOutroStatus);
  late final CurvedAnimation _outroOpacity = CurvedAnimation(
    parent: _outroController,
    curve: Curves.easeInOutCubic,
  );
  late final Listenable _repaint =
      Listenable.merge(<Listenable>[_controller, _outroController]);

  bool _quick = false;
  bool _finishing = false;
  bool _completed = false;
  bool _burstFired = false;
  bool _motionFinishScheduled = false;
  int _burst = 0;
  Timer? _quickTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _quickTimer?.cancel();
    _controller.removeListener(_onTimelineTick);
    _controller.removeStatusListener(_onTimelineStatus);
    _outroController.removeStatusListener(_onOutroStatus);
    _outroOpacity.dispose();
    _controller.dispose();
    _outroController.dispose();
    super.dispose();
  }

  void _start() {
    if (!mounted || _completed) return;
    if (ZtMotion.reduced(context)) {
      _complete();
      return;
    }
    final bool force = Uri.base.queryParameters.containsKey('launch');
    if (!force && hasPlayedLaunch()) {
      setState(() => _quick = true);
      _quickTimer =
          Timer(const Duration(milliseconds: kLaunchQuickMs), _finish);
      return;
    }
    markLaunchPlayed();
    _controller.forward();
  }

  void _onTimelineTick() {
    final double elapsed = _controller.value * kLaunchTotalMs;
    if (!_burstFired && elapsed >= kLaunchStage3At) {
      _burstFired = true;
      setState(() => _burst += 1);
    }
  }

  void _onTimelineStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finish();
  }

  void _onOutroStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _complete();
  }

  /// 播完 / 跳过 / reduced-motion 切换：开始 240ms 淡出（reduced 下瞬切）。
  void _finish() {
    if (_finishing || _completed) return;
    if (!mounted || ZtMotion.reduced(context)) {
      _complete();
      return;
    }
    setState(() => _finishing = true);
    _outroController.forward(from: 0);
  }

  void _complete() {
    if (_completed) return;
    _completed = true;
    _quickTimer?.cancel();
    _controller.stop();
    widget.onFinished?.call();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // 按住不放的连发是 KeyRepeatEvent，不会命中这里。
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.escape) {
      _finish();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final bool reduced = ZtMotion.reduced(context);
    if (reduced && !_completed && !_motionFinishScheduled) {
      _motionFinishScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _finish();
      });
    }
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _finish,
          child: Semantics(
            label: '正在启动哲听',
            container: true,
            child: ExcludeSemantics(
              // 覆盖层在 Material 祖先之外，补一层透明 Material 避免文字落到默认错误样式（黄色下划线）。
              child: Material(
                type: MaterialType.transparency,
                child: AnimatedBuilder(
                  animation: _repaint,
                  builder: (context, _) {
                    final double fade =
                        _finishing ? 1 - _outroOpacity.value : 1.0;
                    final double elapsed = _quick
                        ? kLaunchTotalMs.toDouble()
                        : _controller.value * kLaunchTotalMs;
                    return Opacity(
                      opacity: fade,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final Size size = constraints.biggest;
                          final double gap =
                              (size.height * 0.014).clamp(6.0, 14.0);
                          final double markSize = math.min(
                            math.min(size.width * 0.72, size.height * 0.40),
                            300.0,
                          );
                          return Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              ColoredBox(color: c.bg),
                              RepaintBoundary(
                                child: CustomPaint(
                                  painter: _LaunchDotsPainter(
                                    color: dark
                                        ? const Color(0x06FFFFFF)
                                        : const Color(0x08000000),
                                  ),
                                ),
                              ),
                              LaunchParticles(
                                burst: _burst,
                                accent: c.accent,
                                paper: c.elevated,
                                enabled: !_quick && !reduced,
                              ),
                              if (!_quick)
                                RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _LaunchThreadsPainter(
                                      elapsedMs: elapsed,
                                      accent: c.accent,
                                    ),
                                  ),
                                ),
                              SafeArea(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24),
                                  child: Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        LaunchMark(
                                          size: markSize,
                                          elapsedMs: elapsed,
                                          quick: _quick,
                                          accent: c.accent,
                                          line: c.divider,
                                          paperFill: c.elevated,
                                        ),
                                        SizedBox(height: gap),
                                        _LaunchBrand(
                                          viewportWidth: size.width,
                                          elapsedMs: elapsed,
                                          quick: _quick,
                                          ink: c.text,
                                          accent: c.accent,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `LaunchBrand.svelte`：ZTMusic 斜掠入场 + 「哲听」+ 朱砂印章。
class _LaunchBrand extends StatelessWidget {
  const _LaunchBrand({
    required this.viewportWidth,
    required this.elapsedMs,
    required this.quick,
    required this.ink,
    required this.accent,
  });

  final double viewportWidth;
  final double elapsedMs;
  final bool quick;
  final Color ink;
  final Color accent;

  static const List<String> _serifFallback = <String>[
    'Noto Serif SC',
    'Songti SC',
    'STSong',
    'SimSun',
  ];

  @override
  Widget build(BuildContext context) {
    final double ztSize = (viewportWidth * 0.06).clamp(22.0, 26.0);
    final double ztEase = quick
        ? 1.0
        : kLaunchEaseOutExpo
            .transform(launchPhase(elapsedMs, kLaunchStage4At + 40, 440));
    final double cnEase = quick
        ? 1.0
        : kLaunchEaseOutQuint
            .transform(launchPhase(elapsedMs, kLaunchStage4At + 140, 380));
    final double sealEase = quick
        ? 1.0
        : kLaunchEaseSnap
            .transform(launchPhase(elapsedMs, kLaunchStage4At + 240, 340));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ClipRect(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: FractionalTranslation(
              translation: Offset(0, 1.05 * (1 - ztEase)),
              child: Transform.scale(
                scaleX: 1.45 + (1 - 1.45) * ztEase,
                alignment: Alignment.centerLeft,
                child: Opacity(
                  opacity: ztEase,
                  child: Padding(
                    padding: EdgeInsets.only(left: ztSize * 0.16),
                    child: Text(
                      'ZTMusic',
                      style: TextStyle(
                        fontSize: ztSize,
                        fontWeight: FontWeight.w500,
                        height: 1.15,
                        letterSpacing: ztSize * 0.16,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Opacity(
              opacity: cnEase,
              child: Transform.translate(
                offset: Offset(0, 10 * (1 - cnEase)),
                child: Padding(
                  padding: const EdgeInsets.only(left: 16 * 0.28),
                  child: Text(
                    '哲听',
                    style: TextStyle(
                      fontFamily: 'Noto Serif SC',
                      fontFamilyFallback: _serifFallback,
                      fontSize: 16,
                      height: 1.25,
                      letterSpacing: 16 * 0.28,
                      color: ink,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Opacity(
              opacity: sealEase,
              child: Transform.rotate(
                angle: -14 * (1 - sealEase) * math.pi / 180,
                child: Transform.scale(
                  scale: 1.7 + (1 - 1.7) * sealEase,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                    decoration: BoxDecoration(
                      border: Border.all(color: accent, width: 1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '哲',
                          style: TextStyle(
                            fontFamily: 'Noto Serif SC',
                            fontFamilyFallback: _serifFallback,
                            fontSize: 8,
                            height: 1,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '音',
                          style: TextStyle(
                            fontFamily: 'Noto Serif SC',
                            fontFamilyFallback: _serifFallback,
                            fontSize: 8,
                            height: 1,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 背景点阵：`::before` 的 radial-gradient 14px 网格（0.7px 圆点）。
class _LaunchDotsPainter extends CustomPainter {
  const _LaunchDotsPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = color;
    for (double y = 7; y < size.height; y += 14) {
      for (double x = 7; x < size.width; x += 14) {
        canvas.drawCircle(Offset(x, y), 0.7, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LaunchDotsPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// `.launch-threads`：stage-1 两条朱砂拉弦（viewBox 326x660 拉伸铺满）。
class _LaunchThreadsPainter extends CustomPainter {
  const _LaunchThreadsPainter({required this.elapsedMs, required this.accent});

  final double elapsedMs;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (elapsedMs >= kLaunchStage2At) return;
    canvas.save();
    canvas.scale(size.width / 326, size.height / 660);
    _line(
      canvas,
      origin: const Offset(-10, 70),
      end: const Offset(336, 540),
      delayMs: 0,
    );
    _line(
      canvas,
      origin: const Offset(336, 90),
      end: const Offset(-10, 520),
      delayMs: 40,
    );
    canvas.restore();
  }

  void _line(
    Canvas canvas, {
    required Offset origin,
    required Offset end,
    required int delayMs,
  }) {
    double opacity;
    double scale;
    if (elapsedMs < delayMs) {
      // 规则立即给 opacity: 1，动画延迟期间尚未开始。
      opacity = 1;
      scale = 1;
    } else {
      final double p = launchPhase(elapsedMs, delayMs.toDouble(), 520);
      opacity = launchKeyframes(
        p,
        kLaunchEaseOutExpo,
        const <(double, double)>[
          (0, 0.25),
          (0.55, 1),
          (0.8, 0.85),
          (1, 0.2),
        ],
      );
      scale = launchKeyframes(
        p,
        kLaunchEaseOutExpo,
        const <(double, double)>[
          (0, 0.04),
          (0.55, 1.02),
          (0.8, 1.04),
          (1, 1.18),
        ],
      );
    }
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);
    canvas.translate(-origin.dx, -origin.dy);
    canvas.drawLine(
      origin,
      end,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: accent.a * opacity),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LaunchThreadsPainter oldDelegate) =>
      oldDelegate.elapsedMs != elapsedMs || oldDelegate.accent != accent;
}
