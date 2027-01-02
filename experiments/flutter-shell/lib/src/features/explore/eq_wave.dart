import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/motion.dart';
import '../../utils/platform_env.dart';

/// 播放中的三根均衡条，对照 DEV `.eq-wave` / `.djr-eq`：
/// 2.5px 宽、6/12/8px 高、间距 2px，0.8s 循环 `scaleY(.4 ↔ 1)`，依次延迟 0.18s。
/// 减少动态效果与测试环境（常驻动画会让 `pumpAndSettle` 不收敛）下显示静态条。
class ZtEqWave extends StatefulWidget {
  const ZtEqWave({super.key, this.color = const Color(0xFFFFFFFF)});

  final Color color;

  @override
  State<ZtEqWave> createState() => _ZtEqWaveState();
}

class _ZtEqWaveState extends State<ZtEqWave>
    with SingleTickerProviderStateMixin {
  static const List<double> _heights = <double>[6, 12, 8];
  static const double _delayFraction = 0.18 / 0.8;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool animate = !isFlutterTest && !ZtMotion.reduced(context);
    if (animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _scale(int index) {
    if (!_controller.isAnimating) return 1;
    final double phase = _controller.value - index * _delayFraction;
    return 0.4 + 0.6 * (0.5 - 0.5 * math.cos(2 * math.pi * phase));
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 12,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < _heights.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 2),
                Transform.scale(
                  scaleY: _scale(i),
                  child: Container(
                    width: 2.5,
                    height: _heights[i],
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
