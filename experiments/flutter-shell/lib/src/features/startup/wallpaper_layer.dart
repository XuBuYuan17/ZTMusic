import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/tokens.dart';

const double kWallpaperMinOpacity = 0.2;
const double kWallpaperMaxOpacity = 0.9;
const double kWallpaperMaxBlur = 20;

/// 柔和的圆形光斑，构成无壁纸图时的背景基调（模糊后仍看不出拼接痕迹）。
Widget _glow(Color color, double size, double alpha) {
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ],
      ),
    ),
  );
}

/// [WallpaperLayer] 向下暴露的壁纸状态，供控制滑条复用同一份数据。
class WallpaperScope {
  const WallpaperScope({
    required this.opacity,
    required this.blur,
    required this.onOpacityChanged,
    required this.onBlurChanged,
  });

  final double opacity;
  final double blur;
  final ValueChanged<double> onOpacityChanged;
  final ValueChanged<double> onBlurChanged;
}

class _WallpaperScope extends InheritedWidget {
  const _WallpaperScope({required this.data, required super.child});

  final WallpaperScope data;

  @override
  bool updateShouldNotify(_WallpaperScope oldWidget) {
    // 只比较数值：回调是 State 方法的 tear-off，每次 build 都是新对象，比它会次次重建。
    return oldWidget.data.opacity != data.opacity ||
        oldWidget.data.blur != data.blur;
  }
}

/// 壁纸层：背景媒体（演示态用当前曲目封面色的柔和渐变）+ 遮罩 + 前景内容。
///
/// 遮罩不透明度（[kWallpaperMinOpacity]–[kWallpaperMaxOpacity]）与模糊半径
/// （0–[kWallpaperMaxBlur]）集中在本组件的本地状态里，子树可通过
/// [WallpaperLayer.maybeOf] 读写；[child] 非空时叠在壁纸之上。
/// 接入真实壁纸图时只需替换 [_media] 的返回值。
class WallpaperLayer extends ConsumerStatefulWidget {
  const WallpaperLayer({super.key, this.child});

  final Widget? child;

  /// 返回最近的 [WallpaperLayer] 状态；不在其子树内时为 null。
  /// 会建立依赖，调用方随壁纸状态变化重建。
  static WallpaperScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_WallpaperScope>()?.data;
  }

  @override
  ConsumerState<WallpaperLayer> createState() => _WallpaperLayerState();
}

class _WallpaperLayerState extends ConsumerState<WallpaperLayer> {
  double _opacity = 0.55;
  double _blur = 12;

  void _setOpacity(double value) {
    final next =
        value.clamp(kWallpaperMinOpacity, kWallpaperMaxOpacity).toDouble();
    if (next == _opacity) return;
    setState(() => _opacity = next);
  }

  void _setBlur(double value) {
    final next = value.clamp(0.0, kWallpaperMaxBlur).toDouble();
    if (next == _blur) return;
    setState(() => _blur = next);
  }

  /// 演示背景：当前曲目封面色的渐变 + 两团光斑。真实壁纸接入后替换这里。
  Widget _media(ZtTrack track) {
    final List<Color> tones = track.coverColors.length >= 2
        ? track.coverColors
        : const [Color(0xFF2B2F45), Color(0xFF12141F)];
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: tones,
            ),
          ),
        ),
        Positioned(left: -70, top: -50, child: _glow(tones[1], 300, 0.55)),
        Positioned(right: -90, bottom: -70, child: _glow(tones[0], 360, 0.45)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = ref.watch(playerProvider).track;
    final child = widget.child;
    Widget background = _media(track);
    if (_blur > 0) {
      background = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: _blur, sigmaY: _blur),
        child: background,
      );
    }
    return _WallpaperScope(
      data: WallpaperScope(
        opacity: _opacity,
        blur: _blur,
        onOpacityChanged: _setOpacity,
        onBlurChanged: _setBlur,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          background,
          // 遮罩始终压暗，保证前景文字在任何壁纸上都可读。
          ColoredBox(color: Colors.black.withValues(alpha: _opacity)),
          if (child != null) Positioned.fill(child: child),
        ],
      ),
    );
  }
}

/// 壁纸控制滑条：遮罩浓度与背景模糊，纯回调驱动（状态可选地由父级托管）。
///
/// 外观设置页可直接用本地状态持有 [opacity] / [blur]；若放在 [WallpaperLayer]
/// 子树内，可用 `WallpaperLayer.maybeOf(context)` 把滑条接到实时壁纸层上。
class WallpaperControls extends StatefulWidget {
  const WallpaperControls({
    super.key,
    required this.opacity,
    required this.blur,
    required this.onOpacity,
    required this.onBlur,
  });

  final double opacity;
  final double blur;
  final ValueChanged<double> onOpacity;
  final ValueChanged<double> onBlur;

  @override
  State<WallpaperControls> createState() => _WallpaperControlsState();
}

class _WallpaperControlsState extends State<WallpaperControls> {
  late double _opacity;
  late double _blur;

  @override
  void initState() {
    super.initState();
    _opacity = _clampOpacity(widget.opacity);
    _blur = _clampBlur(widget.blur);
  }

  @override
  void didUpdateWidget(WallpaperControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.opacity != oldWidget.opacity) {
      _opacity = _clampOpacity(widget.opacity);
    }
    if (widget.blur != oldWidget.blur) {
      _blur = _clampBlur(widget.blur);
    }
  }

  static double _clampOpacity(double value) =>
      value.clamp(kWallpaperMinOpacity, kWallpaperMaxOpacity).toDouble();

  static double _clampBlur(double value) =>
      value.clamp(0.0, kWallpaperMaxBlur).toDouble();

  Widget _row({
    required String label,
    required String readout,
    required String minLabel,
    required String maxLabel,
    required double value,
    required double min,
    required double max,
    int? divisions,
    required ValueChanged<double> onChanged,
  }) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: TextStyle(fontSize: 14, color: c.text)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                readout,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: readout,
          onChanged: onChanged,
        ),
        Row(
          children: [
            Text(minLabel,
                style: TextStyle(fontSize: 11, color: c.textTertiary)),
            const Spacer(),
            Text(maxLabel,
                style: TextStyle(fontSize: 11, color: c.textTertiary)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: c.accent,
        inactiveTrackColor: c.active,
        thumbColor: c.accent,
        overlayColor: c.accentSoft,
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _row(
            label: '遮罩浓度',
            readout: '${(_opacity * 100).round()}%',
            minLabel: '${(kWallpaperMinOpacity * 100).round()}%',
            maxLabel: '${(kWallpaperMaxOpacity * 100).round()}%',
            value: _opacity,
            min: kWallpaperMinOpacity,
            max: kWallpaperMaxOpacity,
            onChanged: (v) {
              setState(() => _opacity = v);
              widget.onOpacity(v);
            },
          ),
          const SizedBox(height: 14),
          _row(
            label: '背景模糊',
            readout: '${_blur.round()} px',
            minLabel: '关闭',
            maxLabel: '${kWallpaperMaxBlur.round()} px',
            value: _blur,
            min: 0,
            max: kWallpaperMaxBlur,
            divisions: kWallpaperMaxBlur.round(),
            onChanged: (v) {
              setState(() => _blur = v);
              widget.onBlur(v);
            },
          ),
        ],
      ),
    );
  }
}
