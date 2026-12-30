import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';

/// 细线条音量 / 进度滑块：本地维护数值，点按与横向拖拽都直接跟随指针，不做位置缓动；
/// 仅按压圆点的轻微放大走 [ZtMotion]，尊重「减少动态效果」。
/// 需要放在有界宽度容器内（如 `Expanded` 或 `SizedBox(width: ...)`）。
class ZtVolumeSlider extends StatefulWidget {
  const ZtVolumeSlider({
    super.key,
    this.initialValue = 0.7,
    this.onChanged,
    this.semanticLabel = '音量',
    this.activeColor,
  });

  /// 初始值，范围 0.0–1.0，超出会被钳制。
  final double initialValue;

  /// 数值变化回调，返回钳制后的 0.0–1.0 数值。
  final ValueChanged<double>? onChanged;

  final String semanticLabel;

  /// 已填充部分与圆点颜色，默认使用主题 accent。
  final Color? activeColor;

  @override
  State<ZtVolumeSlider> createState() => _ZtVolumeSliderState();
}

class _ZtVolumeSliderState extends State<ZtVolumeSlider> {
  static const double _height = 32;
  static const double _thumbSize = 14;

  late double _value;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _value = widget.initialValue.clamp(0.0, 1.0).toDouble();
  }

  void _setValue(double next) {
    final clamped = next.clamp(0.0, 1.0).toDouble();
    if (clamped == _value) return;
    setState(() => _value = clamped);
    widget.onChanged?.call(clamped);
  }

  void _setFromDx(double dx, double trackWidth) {
    final usable = trackWidth - _thumbSize;
    if (usable <= 0) return;
    _setValue((dx - _thumbSize / 2) / usable);
  }

  void _endDrag() {
    if (_dragging) setState(() => _dragging = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final active = widget.activeColor ?? c.accent;
    final duration = ZtMotion.effective(context, ZtMotion.fast);

    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: '${(_value * 100).round()}%',
      onIncrease: () => _setValue(_value + 0.05),
      onDecrease: () => _setValue(_value - 0.05),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final trackWidth =
              constraints.hasBoundedWidth ? constraints.maxWidth : 160.0;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) =>
                _setFromDx(details.localPosition.dx, trackWidth),
            onHorizontalDragStart: (details) {
              if (!_dragging) setState(() => _dragging = true);
              _setFromDx(details.localPosition.dx, trackWidth);
            },
            onHorizontalDragUpdate: (details) =>
                _setFromDx(details.localPosition.dx, trackWidth),
            onHorizontalDragEnd: (_) => _endDrag(),
            onHorizontalDragCancel: _endDrag,
            child: SizedBox(
              width: trackWidth,
              height: _height,
              child: Stack(
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: trackWidth,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.active,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Container(
                    width: trackWidth * _value,
                    height: 4,
                    decoration: BoxDecoration(
                      color: active,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Positioned(
                    left: (trackWidth - _thumbSize) * _value,
                    child: AnimatedScale(
                      scale: _dragging ? 1.2 : 1.0,
                      duration: duration,
                      curve: ZtMotion.standard,
                      child: Container(
                        width: _thumbSize,
                        height: _thumbSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: active,
                          border: Border.all(color: c.surface, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
