import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';

/// 取 [value] 在 [begin]–[end] 区间内的归一化进度（0.0–1.0）。
double _phase(double value, double begin, double end) {
  if (end <= begin) return value >= end ? 1 : 0;
  return ((value - begin) / (end - begin)).clamp(0.0, 1.0).toDouble();
}

/// 启动动画：品牌方块 logo + 「哲听」标题 + 副标题依次渐显上移，随后整体淡出。
///
/// 用作全屏覆盖层（放在 `Stack` 顶层，App 主体在其下方），播完或点击任意位置后
/// 回调 [LaunchAnimation.onFinished]，由上层移除自己。系统开启「减少动态效果」时
/// 不播放动画，首帧后立即回调。
class LaunchAnimation extends ConsumerStatefulWidget {
  const LaunchAnimation({super.key, this.onFinished});

  /// 动画结束（或被跳过）时回调，只会触发一次。
  final VoidCallback? onFinished;

  @override
  ConsumerState<LaunchAnimation> createState() => _LaunchAnimationState();
}

class _LaunchAnimationState extends ConsumerState<LaunchAnimation>
    with SingleTickerProviderStateMixin {
  static const Duration _total = Duration(milliseconds: 1600);
  static const Duration _skipTail = Duration(milliseconds: 200);

  late final AnimationController _controller;
  bool _finished = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _total)
      ..addStatusListener(_onStatus);
    // 首帧之后再判断减少动态，避免在 initState 里读 MediaQuery。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ZtMotion.reduced(context)) {
        _reduced = true;
        _finish();
      } else if (!_controller.isAnimating) {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finish();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    widget.onFinished?.call();
  }

  /// 点击任意位置：补一段短淡出收尾，不硬切。animateTo 播完会触发 completed 回调。
  void _skip() {
    if (_finished || _reduced) return;
    _controller.animateTo(
      1.0,
      duration: _skipTail,
      curve: ZtMotion.standard,
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = ZtColors.of(context).accent;
    return RepaintBoundary(
      child: Semantics(
        label: '正在启动哲听',
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _skip,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final reduced = _reduced || ZtMotion.reduced(context);
                final t = reduced ? 1.0 : _controller.value;
                final mark =
                    ZtMotion.standard.transform(_phase(t, 0.0, 0.28));
                final title =
                    ZtMotion.standard.transform(_phase(t, 0.24, 0.52));
                final subtitle =
                    ZtMotion.standard.transform(_phase(t, 0.40, 0.66));
                final hint = ZtMotion.standard.transform(_phase(t, 0.62, 0.80));
                final note =
                    ZtMotion.emphasized.transform(_phase(t, 0.14, 0.44));
                final exit = reduced
                    ? 1.0
                    : 1.0 -
                        ZtMotion.emphasized.transform(_phase(t, 0.82, 1.0));

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF07090F),
                            Color(0xFF101528),
                            Color(0xFF1B1130),
                          ],
                          stops: [0.0, 0.55, 1.0],
                        ),
                      ),
                    ),
                    Center(
                      child: Opacity(
                        opacity: exit,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform.translate(
                              offset: const Offset(0, -6) * (1 - mark),
                              child: Transform.scale(
                                scale: 0.86 + 0.14 * mark,
                                child: _BrandMark(
                                  accent: accent,
                                  ring: mark,
                                  note: note,
                                ),
                              ),
                            ),
                            const SizedBox(height: 26),
                            Opacity(
                              opacity: title,
                              child: Transform.translate(
                                offset: const Offset(0, 8) * (1 - title),
                                child: const Padding(
                                  padding: EdgeInsets.only(left: 9),
                                  child: Text(
                                    '哲听',
                                    style: TextStyle(
                                      fontSize: 30,
                                      height: 1.1,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 9,
                                      color: Color(0xF2F5F6FF),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Opacity(
                              opacity: subtitle,
                              child: Transform.translate(
                                offset: const Offset(0, 6) * (1 - subtitle),
                                child: const Padding(
                                  padding: EdgeInsets.only(left: 1.6),
                                  child: Text(
                                    '一个安静的网易云音乐客户端',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      fontWeight: FontWeight.w400,
                                      letterSpacing: 1.6,
                                      color: Color(0x99E6E8F5),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 32,
                      child: Opacity(
                        opacity: exit * 0.72 * hint,
                        child: const Center(
                          child: Text(
                            '点击任意位置跳过',
                            style: TextStyle(
                              fontSize: 11.5,
                              letterSpacing: 0.6,
                              color: Color(0x8AE6E8F5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 品牌标记：渐变圆角方块 + 外圈细环，音符随 [note] 进度浮现。
class _BrandMark extends StatelessWidget {
  const _BrandMark({
    required this.accent,
    required this.ring,
    required this.note,
  });

  final Color accent;
  final double ring;
  final double note;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14 * ring),
            ),
          ),
        ),
        Container(
          width: 92,
          height: 92,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZtRadii.xl),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [accent, const Color(0xFF7A5CFF)],
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.34 * ring),
                blurRadius: 44,
                spreadRadius: 6,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Opacity(
            opacity: note,
            child: Icon(
              Icons.music_note_outlined,
              size: 42,
              color: Colors.white.withValues(alpha: 0.95),
            ),
          ),
        ),
      ],
    );
  }
}
