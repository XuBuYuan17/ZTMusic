import 'package:flutter/animation.dart' show Curve, Cubic;

/// 启动动画时间线，逐项对照 `origin/DEV:src/lib/components/launch/launch-timeline.ts`
/// 与 `LaunchAnimation.svelte` 的 CSS 变量。
///
/// 01 拉弦 / 02 折纸 / 03 音刃 / 04 落位 的切换时刻（毫秒，相对挂载）。
const int kLaunchStage2At = 520;
const int kLaunchStage3At = 1250;
const int kLaunchStage4At = 1880;

/// 动画结束、开始淡出卸载的时刻。
const int kLaunchTotalMs = 2700;

/// 卸载时覆盖层淡出时长。
const int kLaunchOutroMs = 240;

/// 同一页面会话内二次挂载 / 热启动的秒进时长。
const int kLaunchQuickMs = 260;

const Curve kLaunchEaseOutExpo = Cubic(0.16, 1, 0.3, 1);
const Curve kLaunchEaseOutQuint = Cubic(0.22, 1, 0.36, 1);
const Curve kLaunchEaseSnap = Cubic(0.2, 0.9, 0.25, 1.08);

bool _played = false;

/// 只有同一个会话内再次挂载才秒进；刷新页面会重新完整播放。
bool hasPlayedLaunch() => _played;
void markLaunchPlayed() => _played = true;

/// 阶段判定（quick 恒为 4）。
int launchStageOf(double elapsedMs, {bool quick = false}) {
  if (quick || elapsedMs >= kLaunchStage4At) return 4;
  if (elapsedMs >= kLaunchStage3At) return 3;
  if (elapsedMs >= kLaunchStage2At) return 2;
  return 1;
}

/// 归一化进度：在 [start, start+duration] 区间内线性 0→1。
double launchPhase(num elapsedMs, num start, num duration) {
  if (duration <= 0) return elapsedMs >= start ? 1 : 0;
  return ((elapsedMs - start) / duration).clamp(0.0, 1.0);
}

/// CSS keyframes 的分段缓动：每个关键帧区间各自套用同一条 timing function。
/// [frames] 是 (位置 0..1, 值) 列表，按位置升序。
double launchKeyframes(
  double p,
  Curve curve,
  List<(double, double)> frames,
) {
  if (p <= 0) return frames.first.$2;
  if (p >= 1) return frames.last.$2;
  for (int i = 0; i < frames.length - 1; i++) {
    final (double aPos, double aVal) = frames[i];
    final (double bPos, double bVal) = frames[i + 1];
    if (p <= bPos) {
      final double local = ((p - aPos) / (bPos - aPos)).clamp(0.0, 1.0);
      final double eased = curve.transform(local);
      return aVal + (bVal - aVal) * eased;
    }
  }
  return frames.last.$2;
}
