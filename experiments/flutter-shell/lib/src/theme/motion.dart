import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// apple-design 动效参数：工具性动效起步克制、无明显过冲；惯性 / 选择类交互可用适度弹性。
/// 所有时长经过 [effective] 换算，尊重系统「减少动态效果」。
class ZtMotion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 420);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  /// 临界阻尼弹簧（ζ = 1），位置类交接不起跳。
  static final SpringDescription gentleSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 225, ratio: 1.0);

  /// 轻微过冲，用于有明确目的的选择态切换（如选中指示块）。
  static final SpringDescription selectionSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 260,
    ratio: 0.86,
  );

  static Duration effective(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }

  static bool reduced(BuildContext context) => MediaQuery.disableAnimationsOf(context);
}
