import { intervalState, type LyricNode } from './lyric-timeline.ts'
import type { LyricRowSpring } from './lyric-spring.ts'

const OPACITY = [1, 0.56, 0.36, 0.25, 0.18]
const BLUR_DESKTOP = [0, 1, 2, 3.2, 3.2]
const BLUR_MOBILE = [0, 0.55, 1, 1.35, 1.5]

export function applyRowVisualTargets(
  rowEls: readonly (HTMLElement | undefined)[],
  nodes: readonly LyricNode[],
  activeIndex: number,
  desktop: boolean,
  reduce = false,
  blur = true,
): void {
  const radii = desktop ? BLUR_DESKTOP : BLUR_MOBILE
  for (let i = 0; i < nodes.length; i++) {
    const el = rowEls[i]
    if (!el) continue
    if (nodes[i]!.kind === 'interval') {
      el.style.opacity = '1'
      el.style.setProperty('--ly-filter', 'none')
      continue
    }
    const distance = Math.min(4, Math.abs(i - activeIndex))
    el.style.opacity = String(reduce ? 1 : OPACITY[distance]!)
    const radius = reduce || !blur ? 0 : radii[distance]!
    // 半径为 0 时必须给 filter:none 而不是 blur(0px)：后者在 Blink 里照样建渲染表面
    el.style.setProperty('--ly-filter', radius > 0 ? `blur(${radius}px)` : 'none')
  }
}

/** 屏幕外超过一屏的行撤掉合成层。行是 position:absolute、位置完全由 transform 给出，
 *  所以只能改 visibility：display:none 会让 measureRows() 的 offsetHeight 归零、布局塌掉。
 *  撤层的行同时跳过 transform 写入（并清空缓存），重新进入视口时先补写再显示。 */
export function renderRowTransforms(
  rowEls: readonly (HTMLElement | undefined)[],
  rows: readonly LyricRowSpring[],
  nodes: readonly LyricNode[],
  manualOffset: number,
  cache: string[],
  viewportHeight = 0,
): void {
  for (let i = 0; i < nodes.length; i++) {
    const el = rowEls[i]
    const row = rows[i]
    const node = nodes[i]
    if (!el || !row || !node) continue
    if (viewportHeight > 0) {
      const height = node.kind === 'interval' ? row.height : row.lineHeight
      const top = row.y + manualOffset
      if (top + height < -viewportHeight || top > viewportHeight * 2) {
        if (el.style.visibility !== 'hidden') el.style.visibility = 'hidden'
        cache[i] = ''
        continue
      }
    }
    const transform = node.kind === 'interval'
      ? `translate3d(0, ${(row.y + row.height / 2 + manualOffset).toFixed(2)}px, 0)`
      : `translate3d(0, ${(row.y + manualOffset).toFixed(2)}px, 0) scale(${(row.scale * (1 - row.press)).toFixed(4)})`
    if (cache[i] !== transform) {
      cache[i] = transform
      el.style.transform = transform
    }
    if (el.style.visibility !== '') el.style.visibility = ''
  }
}

/** 返回屏上是否还有需要连续呼吸的间奏点，供调用方决定下一帧是否继续重写。 */
export function renderIntervalDots(
  dotEls: readonly (readonly (HTMLElement | undefined)[] | undefined)[],
  nodes: readonly LyricNode[],
  time: number,
  now: number,
): boolean {
  let live = false
  for (let i = 0; i < nodes.length; i++) {
    const node = nodes[i]!
    if (node.kind !== 'interval') continue
    const dots = dotEls[i]
    if (!dots) continue
    const state = intervalState(node, time)
    // presence 归零后点位已不可见，保留最后一次写入即可，不必再逐帧刷新
    if (state.presence <= 0) continue
    live = true
    for (let j = 0; j < 3; j++) {
      const el = dots[j]
      if (!el) continue
      const lit = Math.max(0, Math.min(1, state.progress * 3 + 0.35 - j))
      const breathe = 0.5 + 0.5 * Math.sin(now / 1000 * (Math.PI * 2 / 1.8) - j * 0.9)
      const scale = state.presence * (0.72 + 0.28 * lit) * (1 + 0.07 * lit * breathe)
      el.style.transform = `translate3d(0, 0, 0) scale(${scale.toFixed(3)})`
      el.style.opacity = (state.presence * (0.24 + 0.76 * lit)).toFixed(3)
    }
  }
  return live
}

export function formatLyricClock(value: number): string {
  const seconds = Number.isFinite(value) ? Math.max(0, Math.floor(value)) : 0
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`
}
