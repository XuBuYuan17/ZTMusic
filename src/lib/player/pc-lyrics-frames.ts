/**
 * PC 全屏歌词页方案 A 的纯几何与时间线采样。
 * 不依赖 Svelte / DOM；组件层只把返回值写入 transform / opacity。
 */

export type StageState = 'closed' | 'entering' | 'open' | 'exiting'

export interface Rect {
  left: number
  top: number
  width: number
  height: number
}

export interface Viewport {
  width: number
  height: number
}

export interface StageFrame {
  flyerRect: Rect
  flyerOpacity: number
  sourceOpacity: number
  targetOpacity: number
  shellScale: number
  shellOpacity: number
  bgOpacity: number
  bgScale: number
  miniOpacity: number
  miniY: number
  miniScale: number
  metaOpacity: number
  metaY: number
  lyricsOpacity: number
  lyricsY: number
  topOpacity: number
  topY: number
}

export const PC_LYRICS_TIMING = {
  enterMs: 440,
  exitMs: 320,
  reducedMs: 160,
  staggerMs: 90,
  shellScale: 0.972,
  shellOpacity: 0.34,
} as const

export function clamp01(value: number): number {
  return Math.max(0, Math.min(1, value))
}

export function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t
}

/** 与 Demo 相同的牛顿迭代三次贝塞尔求值，输入输出均钳在 [0, 1]。 */
export function cubicBezier(p1x: number, p1y: number, p2x: number, p2y: number): (x: number) => number {
  const cx = 3 * p1x
  const bx = 3 * (p2x - p1x) - cx
  const ax = 1 - cx - bx
  const cy = 3 * p1y
  const by = 3 * (p2y - p1y) - cy
  const ay = 1 - cy - by
  const sampleX = (t: number): number => ((ax * t + bx) * t + cx) * t
  const sampleY = (t: number): number => ((ay * t + by) * t + cy) * t
  const sampleDX = (t: number): number => (3 * ax * t + 2 * bx) * t + cx
  return (x: number): number => {
    if (x <= 0) return 0
    if (x >= 1) return 1
    let t = x
    for (let i = 0; i < 6; i++) {
      const err = sampleX(t) - x
      if (Math.abs(err) < 1e-5) break
      const d = sampleDX(t)
      if (Math.abs(d) < 1e-6) break
      t -= err / d
    }
    return sampleY(Math.max(0, Math.min(1, t)))
  }
}

export const easeApple = cubicBezier(0.22, 1, 0.36, 1)
export const easeOutFast = cubicBezier(0.16, 1, 0.3, 1)

export function lerpRect(a: Rect, b: Rect, t: number): Rect {
  return {
    left: lerp(a.left, b.left, t),
    top: lerp(a.top, b.top, t),
    width: lerp(a.width, b.width, t),
    height: lerp(a.height, b.height, t),
  }
}

export function flyerScale(frame: StageFrame, base: Rect): { sx: number; sy: number } {
  return {
    sx: frame.flyerRect.width / Math.max(1, base.width),
    sy: frame.flyerRect.height / Math.max(1, base.height),
  }
}

/** 逆缩放坐标反算：把缩放后的视口矩形还原到 .app-shell scale=1 时的静止坐标。 */
export function measureLocalRect(
  rect: Rect,
  viewport: Viewport,
  unscaleShell = false,
  shellScale = 1,
): Rect {
  let { left, top, width, height } = rect
  if (unscaleShell && Number.isFinite(shellScale) && shellScale > 0.1 && shellScale !== 1) {
    const cx = viewport.width * 0.5
    const cy = viewport.height * 0.5
    width /= shellScale
    height /= shellScale
    left = cx + (left - cx) / shellScale
    top = cy + (top - cy) / shellScale
  }
  return { left, top, width, height }
}

export function closedStart(mini: Rect): StageFrame {
  return {
    flyerRect: { ...mini }, flyerOpacity: 0.35, sourceOpacity: 1, targetOpacity: 0,
    shellScale: 1, shellOpacity: 1, bgOpacity: 0, bgScale: 1.03,
    miniOpacity: 1, miniY: 0, miniScale: 1,
    metaOpacity: 0, metaY: 16, lyricsOpacity: 0, lyricsY: 22,
    topOpacity: 0, topY: -6,
  }
}

export function openFrame(full: Rect, mini: Rect): StageFrame {
  void mini
  return {
    flyerRect: { ...full }, flyerOpacity: 0, sourceOpacity: 0, targetOpacity: 1,
    shellScale: PC_LYRICS_TIMING.shellScale, shellOpacity: PC_LYRICS_TIMING.shellOpacity,
    bgOpacity: 1, bgScale: 1,
    miniOpacity: 0, miniY: -10, miniScale: 0.972,
    metaOpacity: 1, metaY: 0, lyricsOpacity: 1, lyricsY: 0,
    topOpacity: 1, topY: 0,
  }
}

export function exitStart(full: Rect, mini: Rect): StageFrame {
  return { ...openFrame(full, mini), flyerRect: { ...full }, flyerOpacity: 1, sourceOpacity: 0, targetOpacity: 0 }
}

function coverVisibility(frame: StageFrame, hasCover: boolean): StageFrame {
  if (hasCover) return frame
  return { ...frame, flyerOpacity: 0, sourceOpacity: 1, targetOpacity: 1 }
}

export function sampleEnterFrame(
  rawT: number,
  start: StageFrame,
  full: Rect,
  durationMs: number = PC_LYRICS_TIMING.enterMs,
  hasCover = true,
): StageFrame {
  const t = clamp01(rawT)
  const miniT = easeOutFast(clamp01(t / 0.38))
  const bgT = easeOutFast(clamp01(t / 0.72))
  const shellT = easeApple(clamp01(t / 0.86))
  const stagger = clamp01(PC_LYRICS_TIMING.staggerMs / Math.max(1, durationMs))
  const metaT = easeApple(clamp01((t - stagger) / Math.max(0.15, 1 - stagger)))
  const lyricStart = Math.min(0.45, stagger + 0.07)
  const lyricsT = easeApple(clamp01((t - lyricStart) / Math.max(0.15, 1 - lyricStart)))
  const topT = easeOutFast(clamp01((t - 0.4) / 0.6))
  const handoff = clamp01(t / 0.14)
  const frame: StageFrame = {
    flyerRect: lerpRect(start.flyerRect, full, easeApple(t)),
    flyerOpacity: t >= 1 ? 0 : lerp(Math.max(start.flyerOpacity, 0.35), 1, handoff),
    sourceOpacity: lerp(start.sourceOpacity, 0, handoff),
    targetOpacity: t >= 1 ? 1 : 0,
    shellScale: lerp(start.shellScale, PC_LYRICS_TIMING.shellScale, shellT),
    shellOpacity: lerp(start.shellOpacity, PC_LYRICS_TIMING.shellOpacity, shellT),
    bgOpacity: lerp(start.bgOpacity, 1, bgT),
    bgScale: lerp(start.bgScale, 1, bgT),
    miniOpacity: lerp(start.miniOpacity, 0, miniT),
    miniY: lerp(start.miniY, -10, miniT),
    miniScale: lerp(start.miniScale, 0.972, miniT),
    metaOpacity: lerp(start.metaOpacity, 1, metaT),
    metaY: lerp(start.metaY, 0, metaT),
    lyricsOpacity: lerp(start.lyricsOpacity, 1, lyricsT),
    lyricsY: lerp(start.lyricsY, 0, lyricsT),
    topOpacity: lerp(start.topOpacity, 1, topT),
    topY: lerp(start.topY, 0, topT),
  }
  return coverVisibility(frame, hasCover)
}

export function sampleExitFrame(rawT: number, start: StageFrame, mini: Rect, hasCover = true): StageFrame {
  const t = clamp01(rawT)
  const clearT = easeOutFast(clamp01(t / 0.42))
  const shellT = easeApple(clamp01((t - 0.08) / 0.92))
  const bgT = easeOutFast(clamp01((t - 0.1) / 0.88))
  const miniT = easeOutFast(clamp01((t - 0.64) / 0.36))
  const handoff = clamp01((t - 0.84) / 0.16)
  const frame: StageFrame = {
    flyerRect: lerpRect(start.flyerRect, mini, easeApple(t)),
    flyerOpacity: t >= 1 ? 0 : start.flyerOpacity * (1 - handoff),
    sourceOpacity: lerp(start.sourceOpacity, 1, handoff),
    targetOpacity: 0,
    shellScale: lerp(start.shellScale, 1, shellT),
    shellOpacity: lerp(start.shellOpacity, 1, shellT),
    bgOpacity: lerp(start.bgOpacity, 0, bgT),
    bgScale: lerp(start.bgScale, 1.03, bgT),
    miniOpacity: lerp(start.miniOpacity, 1, miniT),
    miniY: lerp(start.miniY, 0, miniT),
    miniScale: lerp(start.miniScale, 1, miniT),
    metaOpacity: lerp(start.metaOpacity, 0, clearT),
    metaY: lerp(start.metaY, 10, clearT),
    lyricsOpacity: lerp(start.lyricsOpacity, 0, clearT),
    lyricsY: lerp(start.lyricsY, 14, clearT),
    topOpacity: lerp(start.topOpacity, 0, clearT),
    topY: lerp(start.topY, -6, clearT),
  }
  return coverVisibility(frame, hasCover)
}

/** 减弱动态效果：跳过位移与缩放，只保留透明度交叉。 */
export function sampleReducedFrame(
  rawT: number,
  direction: 'enter' | 'exit',
  start: StageFrame,
  full: Rect,
  mini: Rect,
): StageFrame {
  const t = clamp01(rawT)
  const enter = direction === 'enter'
  const fade = enter ? t : 1 - t
  return {
    flyerRect: { ...(enter ? full : mini) },
    flyerOpacity: 0,
    sourceOpacity: enter ? lerp(start.sourceOpacity, 0, t) : lerp(start.sourceOpacity, 1, t),
    targetOpacity: fade,
    shellScale: 1,
    shellOpacity: 1,
    bgOpacity: fade,
    bgScale: 1,
    miniOpacity: enter ? 1 - t : t,
    miniY: 0,
    miniScale: 1,
    metaOpacity: fade,
    metaY: 0,
    lyricsOpacity: fade,
    lyricsY: 0,
    topOpacity: fade,
    topY: 0,
  }
}

/** 拖拽跟手阶段：同一套舞台几何，使用线性进度。 */
export function sampleDragFrame(progress: number, mini: Rect, full: Rect, hasCover = true): StageFrame {
  const p = clamp01(progress)
  const handoff = clamp01(p / 0.14)
  const miniT = easeOutFast(clamp01(p / 0.38))
  const bgT = easeOutFast(clamp01(p / 0.72))
  const shellT = easeApple(clamp01(p / 0.86))
  const stagger = clamp01(PC_LYRICS_TIMING.staggerMs / PC_LYRICS_TIMING.enterMs)
  const metaT = easeApple(clamp01((p - stagger) / Math.max(0.15, 1 - stagger)))
  const lyricStart = Math.min(0.45, stagger + 0.07)
  const lyricT = easeApple(clamp01((p - lyricStart) / Math.max(0.15, 1 - lyricStart)))
  const topT = easeOutFast(clamp01((p - 0.4) / 0.6))
  const frame: StageFrame = {
    flyerRect: lerpRect(mini, full, p),
    flyerOpacity: p >= 1 ? 0 : Math.min(1, handoff * 1.4 + 0.35),
    sourceOpacity: 1 - handoff,
    targetOpacity: p >= 1 ? 1 : 0,
    shellScale: lerp(1, PC_LYRICS_TIMING.shellScale, shellT),
    shellOpacity: lerp(1, PC_LYRICS_TIMING.shellOpacity, shellT),
    bgOpacity: bgT,
    bgScale: lerp(1.03, 1, bgT),
    miniOpacity: 1 - miniT,
    miniY: -10 * miniT,
    miniScale: 1 - 0.028 * miniT,
    metaOpacity: metaT,
    metaY: 16 * (1 - metaT),
    lyricsOpacity: lyricT,
    lyricsY: 22 * (1 - lyricT),
    topOpacity: topT,
    topY: -6 * (1 - topT),
  }
  return coverVisibility(frame, hasCover)
}
