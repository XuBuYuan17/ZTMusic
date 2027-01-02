import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../theme/motion.dart';

/// 只在首帧和跨过 1120px 时重置；同一档内调整窗口保留手动选择。
class SidebarController {
  static const double narrowShellWidth = 1120;
  static const double collapsedWidth = 68;
  static const double expandedWidth = 260;
  static const double narrowExpandedWidth = 236;

  bool? _narrow;
  bool _collapsed = false;
  bool get collapsed => _collapsed;

  void updateWidth(double width) {
    final narrow = width > 0 && width < narrowShellWidth;
    if (narrow == _narrow) return;
    _narrow = narrow;
    _collapsed = narrow;
  }

  void toggle() => _collapsed = !_collapsed;

  static double widthFor(
      {required bool collapsed, required double windowWidth}) {
    if (collapsed) return collapsedWidth;
    return windowWidth > 0 && windowWidth < 1280
        ? narrowExpandedWidth
        : expandedWidth;
  }
}

/// DEV 展开延迟 80ms 后 160ms 淡入，折叠 120ms 淡出。
double sidebarLabelOpacity(double progress, {required bool expanding}) {
  if (expanding) {
    return ZtMotion.standard
        .transform(((progress - 0.25) / 0.5).clamp(0.0, 1.0));
  }
  return (progress * 320 / 120).clamp(0.0, 1.0);
}

/// 宽度、图标间距和标签共用一条可中断的伸缩进度，内容仍按展开宽布局。
class SidebarTransition extends StatelessWidget {
  const SidebarTransition({
    super.key,
    required this.collapsed,
    required this.expandedWidth,
    required this.builder,
  });

  final bool collapsed;
  final double expandedWidth;
  final Widget Function(double progress, double labelOpacity) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: collapsed ? 0 : 1),
        duration: ZtMotion.effective(context, ZtMotion.slow),
        curve: ZtMotion.outExpo,
        builder: (context, progress, _) => SizedBox(
          width: lerpDouble(
              SidebarController.collapsedWidth, expandedWidth, progress),
          child: builder(
            progress,
            sidebarLabelOpacity(progress, expanding: !collapsed),
          ),
        ),
      );
}
