import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 毛玻璃面板。放在动画背景之上时每帧都要重模糊，是 WebView 版 GPU 的主要开销之一；
/// 这里原样保留用于对照测量，后续可改成离屏预模糊。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.blur = 18,
    this.radius = 24,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final double blur;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: child,
        ),
      ),
    );
  }
}
