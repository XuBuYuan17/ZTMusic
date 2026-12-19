/**
 * PlayerMorph — 桌面播放器「迷你条 ↔ 全屏」连续变形状态
 *
 * 单一进度 p（0=条，1=全屏）驱动所有几何；拖拽期直接写 p（跟手），
 * 松手后由 spring.ts 积分 rAF 驱动。几何/判定纯函数在 morph-geometry.ts。
 * 仅桌面使用：PlayerMorph.svelte 挂载，移动端不挂载。
 */

import { stepSpring } from '../app/spring.ts'
import {
  lerp, rectLerp, panToProgress, sampleVelocity, decideSnap, travelRange,
  type Rect, type Sample,
} from '../app/morph-geometry.ts'
import { reducedMotion } from '../app/desktop-motion.ts'

type Phase = 'closed' | 'dragging' | 'animating' | 'open'

export function elementRect(el: Element, radius: number): Rect {
  const r = el.getBoundingClientRect()
  return {
    top: r.top,
    left: r.left,
    right: window.innerWidth - r.right,
    bottom: window.innerHeight - r.bottom,
    width: r.width,
    height: r.height,
    radius: Math.min(radius, r.width / 2, r.height / 2),
  }
}

class PlayerMorphState {
  phase = $state<Phase>('closed')
  target = $state<0 | 1>(0)
  p = $state(0)
  /** 由 PC 方案 A 时间线接管视觉时，不再运行旧的弹簧 rAF 帧循环。 */
  stageDriven = false
  sourceBar = $state<Rect | null>(null)
  sourceCover = $state<Rect | null>(null)
  sourceTitle = $state<Rect | null>(null)
  targetCover = $state<Rect | null>(null)
  targetTitle = $state<Rect | null>(null)
  sourceFont = $state(14)
  targetFont = $state(24)
  sourceLineHeight = $state(20)
  targetLineHeight = $state(28)
  sourceWeight = $state(500)
  targetWeight = $state(700)
  viewport = $state({ width: window.innerWidth, height: window.innerHeight })

  private samples: Sample[] = []
  private dragStartY = 0
  private p0 = 0
  private rafId: number | null = null
  private springTarget: 0 | 1 = 0
  private springV = 0
  private lastT = 0

  get active(): boolean { return this.phase !== 'closed' }
  get isOpen(): boolean { return this.phase === 'open' }

  // 两个方向共用同一进度，两端无偏移，拖拽反向时沿同一条路径返回。
  private get stretch(): number { return 0.84 * this.p * (1 - this.p) }
  get horizontalProgress(): number { return this.p - this.stretch }

  get surfaceRect(): Rect {
    const src = this.sourceBar
    if (!src) return { top: 0, right: 0, bottom: 0, left: 0, width: 0, height: 0, radius: 0 }
    const horizontal = this.horizontalProgress
    const vertical = this.p + this.stretch
    return {
      top: lerp(src.top, 0, vertical),
      right: lerp(src.right, 0, horizontal),
      bottom: lerp(src.bottom, 0, vertical),
      left: lerp(src.left, 0, horizontal),
      width: lerp(src.width, this.viewport.width, horizontal),
      height: lerp(src.height, this.viewport.height, vertical),
      radius: lerp(src.radius, 0, this.p),
    }
  }

  // 共享封面：源 48px → 槽位大封面；目标未测到前恒驻源
  get coverRect(): Rect | null {
    if (!this.sourceCover) return null
    return rectLerp(this.sourceCover, this.targetCover ?? this.sourceCover, this.p)
  }

  // 共享标题同理
  get titleRect(): Rect | null {
    if (!this.sourceTitle) return null
    const target = this.targetTitle ?? this.sourceTitle
    const rect = rectLerp(this.sourceTitle, target, this.p)
    const left = lerp(this.sourceTitle.left, target.left, this.horizontalProgress)
    return { ...rect, left, right: rect.right + rect.left - left }
  }

  private measureSources(): void {
    const bar = document.querySelector('.player-bar')
    if (!bar) return
    this.sourceBar = elementRect(bar, parseFloat(getComputedStyle(bar).borderRadius) || 0)
    const cover = bar.querySelector('.lcd-artwork__img, .lcd-artwork--empty')
    this.sourceCover = cover ? elementRect(cover, parseFloat(getComputedStyle(cover).borderRadius) || 0) : null
    const title = bar.querySelector('.mini-player-title')
    this.sourceTitle = title ? elementRect(title, 0) : null
    if (title) {
      const style = getComputedStyle(title)
      this.sourceFont = parseFloat(style.fontSize)
      this.sourceLineHeight = parseFloat(style.lineHeight) || this.sourceFont * 1.2
      this.sourceWeight = parseFloat(style.fontWeight) || 500
    }
    this.viewport = { width: window.innerWidth, height: window.innerHeight }
  }

  // ── 底栏上滑发起；startY 是 pointerdown 的原始位置，锁轴前位移也计入进度 ──
  beginDrag(startY: number): void {
    this.measureSources()
    if (!this.sourceBar) return
    document.querySelector<HTMLElement>('.mini-player-open')?.focus({ preventScroll: true })
    this.cancelRaf()
    this.phase = 'dragging'
    this.p0 = this.p
    this.dragStartY = startY
    this.samples = [{ y: startY, t: performance.now() }]
  }

  // ── 下滑发起；动画途中接管时保留当前进度 ──
  beginCloseDrag(startY: number): void {
    this.measureSources()
    this.cancelRaf()
    this.phase = 'dragging'
    this.p0 = this.p
    this.dragStartY = startY
    this.samples = [{ y: startY, t: performance.now() }]
  }

  dragTo(clientY: number): void {
    if (this.phase !== 'dragging') return
    const travel = travelRange(window.innerHeight)
    this.p = panToProgress(this.p0, clientY - this.dragStartY, travel)
    this.samples.push({ y: clientY, t: performance.now() })
    if (this.samples.length > 6) this.samples.shift()
  }

  endDrag(): void {
    if (this.phase !== 'dragging') return
    const travel = travelRange(window.innerHeight)
    // 钳 ±10 p/s：真实甩动 <9；防同帧微 dt 算出荒谬速度把弹簧轰出远期
    const v = Math.max(-10, Math.min(10, sampleVelocity(this.samples, performance.now()) / travel))
    const target = decideSnap(this.p, v)
    this.target = target
    this.launch(target, v)
  }

  cancelDrag(): void {
    if (this.phase === 'dragging') {
      const target = this.p0 >= 0.5 ? 1 : 0
      this.target = target
      this.launch(target, 0)
    }
  }

  // ── 点击与程序化打开共用相同的弹簧 ──
  open(): void {
    if (this.phase === 'open') return
    this.measureSources()
    if (!this.sourceBar) return
    document.querySelector<HTMLElement>('.mini-player-open')?.focus({ preventScroll: true })
    this.target = 1
    this.launch(1, this.phase === 'animating' ? this.springV : 0)
  }

  close(): void {
    if (this.phase === 'closed') return
    this.measureSources()
    this.target = 0
    this.launch(0, this.phase === 'animating' ? this.springV : 0)
  }

  /** 方案 A 时间线完成后对齐弹簧状态，避免遗留帧或阶段滞后。 */
  completeOpen(): void {
    this.cancelRaf()
    this.p = 1
    this.target = 1
    this.phase = 'open'
  }

  completeClose(): void {
    this.cancelRaf()
    this.p = 0
    this.target = 0
    this.phase = 'closed'
  }

  /** Layout replacement has no outgoing animation target. */
  reset(): void {
    this.cancelRaf()
    this.p = 0
    this.target = 0
    this.targetCover = this.targetTitle = null
    this.phase = 'closed'
  }

  private launch(target: 0 | 1, v0: number): void {
    if (this.stageDriven) {
      this.cancelRaf()
      this.phase = 'animating'
      return
    }
    if (reducedMotion()) {
      this.cancelRaf()
      this.p = target
      this.phase = target === 1 ? 'open' : 'closed'
      return
    }
    this.springTarget = target
    this.springV = v0
    this.phase = 'animating'
    // 无条件重启：launch 必带新初速度，重设时间基线避免 dt 跳变；
    // 也保证「旧帧句柄悬空」时不会留下 rafId 非空但 loop 已死的状态
    this.startLoop()
  }

  private startLoop(): void {
    this.cancelRaf()
    this.lastT = performance.now()
    this.rafId = requestAnimationFrame(this.loop)
  }

  private loop = (now: number): void => {
    if (this.phase !== 'animating') { this.rafId = null; return }
    const dt = (now - this.lastT) / 1000
    this.lastT = now
    const next = stepSpring({ x: this.p, v: this.springV }, dt, this.springTarget, { stiffness: 420, damping: 38 })
    this.p = Math.max(0, Math.min(1, next.x))
    this.springV = next.v
    if (next.x === this.springTarget && next.v === 0) {
      this.rafId = null
      this.phase = this.springTarget === 1 ? 'open' : 'closed'
      return
    }
    this.rafId = requestAnimationFrame(this.loop)
  }

  private cancelRaf(): void {
    if (this.rafId !== null) { cancelAnimationFrame(this.rafId); this.rafId = null }
  }

  // resize：未激活无需处理；激活时重测源（目标槽位由组件 effect 重测）
  remeasure(): void {
    if (this.phase === 'closed') return
    this.measureSources()
  }

  // 可见性恢复后兜底：动画态且帧循环已断则以当前 p/v 续跑
  resumeStalled(): void {
    if (this.phase === 'animating' && this.rafId === null) this.startLoop()
  }
}

export const playerMorph = new PlayerMorphState()

window.addEventListener('resize', () => playerMorph.remeasure())

// 页面隐藏期间 rAF 不触发：回到可见时若句柄已悬空则补调度，杜绝动画冻结
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) playerMorph.resumeStalled()
})
