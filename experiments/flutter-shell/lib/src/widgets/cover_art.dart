import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 封面占位块：前端阶段没有网络封面，用双色渐变 + 首字代替。
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.colors,
    required this.label,
    this.size = 44,
    this.radius = ZtRadii.sm,
  });

  final List<Color> colors;
  final String label;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
          color: Colors.white.withValues(alpha: 0.92),
        ),
      ),
    );
  }
}
