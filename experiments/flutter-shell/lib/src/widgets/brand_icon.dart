import 'package:flutter/material.dart';

/// 哲听 App 图标（`assets/app_icon.png`：白底圆角方形 + 朱砂折纸「音刃」标记）。
/// 用于侧栏品牌位、关于页头部、登录页、页头品牌行；圆角与阴影统一在这里处理。
class ZtBrandIcon extends StatelessWidget {
  const ZtBrandIcon({super.key, this.size = 32, this.radius});

  final double size;

  /// 圆角；省略时按图标内部圆角比例（约 20%）给出。
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final double r = radius ?? size * 0.2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: Image.asset(
        'assets/app_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (context, error, stackTrace) => _fallback(r),
      ),
    );
  }

  /// 资源缺失时的兜底（渐变方块 + 音符），不影响布局。
  Widget _fallback(double r) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFFE5484D), Color(0xFFC82528)],
        ),
      ),
      child: Icon(
        Icons.graphic_eq,
        size: size * 0.45,
        color: Colors.white,
      ),
    );
  }
}
