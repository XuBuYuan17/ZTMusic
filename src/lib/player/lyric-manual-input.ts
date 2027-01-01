import { integrateInertia, rubberBand } from './lyric-spring.ts'

export const LYRIC_TOUCH_SLOP = 8
const TOUCH_CLICK_SUPPRESS_MS = 320
const RELEASE_CLICK_SUPPRESS_MS = 350
const RETURN_DELAY_MS = 2500
const OFFSET_EPS = 0.5
const VELOCITY_EPS = 0.01

export interface LyricManualHost {
  bounds(): { min: number; max: number }
  canInteract(): boolean
  isReduced(): boolean
  onWake(now: number): void
  onReturnStart(now: number, reduce: boolean): void
  onScanChange?(scanning: boolean): void
}

/**
 * 歌词手动浏览：滚轮/触摸拖动、惯性、松手后延时回弹到当前行。
 * DOM 与弹簧引擎留在组件里，这里只管输入状态，便于单测并保持组件体量。
 */
export class LyricManualScroll {
  offset = 0
  velocity = 0
  returning = false
  touching = false
  scanning = false
  private touchId: number | null = null
  private touchY = 0
  private touchAt = 0
  private touchMoved = false
  private suppressClickUntil = 0
  private returnTimer: ReturnType<typeof setTimeout> | null = null
  private host: LyricManualHost

  constructor(host: LyricManualHost) {
    this.host = host
  }

  clickAllowed(now = performance.now()): boolean {
    return now >= this.suppressClickUntil
  }

  clearReturnTimer(): void {
    if (this.returnTimer !== null) { clearTimeout(this.returnTimer); this.returnTimer = null }
  }

  private setScanning(value: boolean): void {
    if (this.scanning === value) return
    this.scanning = value
    this.host.onScanChange?.(value)
  }

  reset(): void {
    this.offset = 0
    this.velocity = 0
    this.returning = false
    this.touching = false
    this.setScanning(false)
    this.clearReturnTimer()
  }

  beginManual(now = performance.now()): void {
    this.returning = false
    this.clearReturnTimer()
    this.setScanning(true)
    this.host.onWake(now)
  }

  /** 点击某行跳转时调用：保留当前位移让回弹慢慢衰减，避免画面瞬间跳一下。 */
  jump(reduce: boolean): void {
    this.clearReturnTimer()
    this.velocity = 0
    this.touching = false
    this.setScanning(false)
    if (reduce) { this.offset = 0; this.returning = false }
    else this.returning = Math.abs(this.offset) > OFFSET_EPS
  }

  scheduleReturn(): void {
    this.clearReturnTimer()
    this.returnTimer = setTimeout(() => {
      this.returnTimer = null
      if (this.touching) return
      if (Math.abs(this.offset) > OFFSET_EPS || Math.abs(this.velocity) > OFFSET_EPS) {
        const now = performance.now()
        const reduce = this.host.isReduced()
        if (reduce) {
          this.offset = 0
          this.velocity = 0
          this.returning = false
          this.setScanning(false)
        } else {
          this.setScanning(false)
          this.returning = true
        }
        this.host.onReturnStart(now, reduce)
        this.host.onWake(now)
      } else {
        this.offset = 0
        this.velocity = 0
        this.returning = false
        this.setScanning(false)
      }
    }, RETURN_DELAY_MS)
  }

  update(dt: number): void {
    if (this.touching) return
    if (Math.abs(this.velocity) > VELOCITY_EPS) {
      const bounds = this.host.bounds()
      const [nextOffset, nextVelocity] = integrateInertia(this.offset, this.velocity, dt)
      this.offset = rubberBand(nextOffset, bounds.min, bounds.max)
      this.velocity = Math.abs(nextVelocity) < 2 ? 0 : nextVelocity
    }
    if (this.returning) {
      this.offset *= Math.exp(-dt * 8)
      if (Math.abs(this.offset) < 0.25) {
        this.offset = 0
        this.velocity = 0
        this.returning = false
        this.setScanning(false)
      }
    }
  }

  private wheel(event: WheelEvent, viewportHeight: number): void {
    if (!this.host.canInteract()) return
    event.preventDefault()
    const unit = event.deltaMode === 1 ? 18 : event.deltaMode === 2 ? viewportHeight : 1
    const delta = event.deltaY * unit
    if (!Number.isFinite(delta) || delta === 0) return
    this.beginManual()
    const bounds = this.host.bounds()
    this.velocity = 0
    this.offset = rubberBand(this.offset - delta, bounds.min, bounds.max)
    this.scheduleReturn()
    this.host.onWake(performance.now())
  }

  private findTouch(list: TouchList, id: number): Touch | null {
    for (let i = 0; i < list.length; i++) {
      const touch = list[i]
      if (touch && touch.identifier === id) return touch
    }
    return null
  }

  touchStart(event: TouchEvent): void {
    if (!this.host.canInteract() || event.touches.length !== 1) return
    const touch = event.touches[0]!
    this.touchId = touch.identifier; this.touchY = touch.clientY; this.touchAt = performance.now()
    this.touchMoved = false; this.touching = true; this.velocity = 0; this.returning = false; this.clearReturnTimer();
  }

  touchMove(event: TouchEvent): void {
    if (!this.touching || this.touchId === null) return
    const touch = this.findTouch(event.touches, this.touchId)
    if (!touch) return
    const now = performance.now()
    const dy = touch.clientY - this.touchY
    if (!this.touchMoved) {
      // 手指轻微抖动不算滚动；未过阈值前不能 preventDefault，否则会取消点击事件
      if (Math.abs(dy) < LYRIC_TOUCH_SLOP) return
      this.touchMoved = true
      this.suppressClickUntil = now + TOUCH_CLICK_SUPPRESS_MS
      this.beginManual()
    }
    event.preventDefault()
    const dt = Math.max(0.001, (now - this.touchAt) / 1000)
    const bounds = this.host.bounds()
    this.offset = rubberBand(this.offset + dy, bounds.min, bounds.max)
    this.velocity = dy / dt
    this.touchY = touch.clientY
    this.touchAt = now
    this.host.onWake(now)
  }

  private finishTouch(cancel: boolean): void {
    if (!this.touching) return
    this.touching = false
    this.touchId = null
    const now = performance.now()
    if (!this.touchMoved) {
      // 轻点：不进入回弹，但如果之前正停在手动浏览状态，要继续安排回到当前行
      this.velocity = 0
      if (this.scanning || Math.abs(this.offset) > OFFSET_EPS) this.scheduleReturn()
      this.host.onWake(now)
      return
    }
    // 长距离/长时间拖动后松手也会补发 click，抑制窗口必须在松手时重新计时
    this.suppressClickUntil = now + RELEASE_CLICK_SUPPRESS_MS
    if (cancel || now - this.touchAt > 80 || Math.abs(this.velocity) < 40) this.velocity = 0
    if (!this.offset) this.setScanning(false)
    this.scheduleReturn()
    this.host.onWake(now)
  }

  touchEnd(event: TouchEvent): void {
    if (this.touchId !== null && this.findTouch(event.touches, this.touchId)) return
    this.finishTouch(false)
  }

  touchCancel(): void {
    this.finishTouch(true)
  }

  attach(node: HTMLElement): () => void {
    const wheel = (event: WheelEvent) => this.wheel(event, node.clientHeight)
    const start = (event: TouchEvent) => this.touchStart(event)
    const move = (event: TouchEvent) => this.touchMove(event)
    const end = (event: TouchEvent) => this.touchEnd(event)
    const cancel = () => this.touchCancel()
    node.addEventListener('wheel', wheel, { passive: false })
    node.addEventListener('touchstart', start, { passive: true })
    node.addEventListener('touchmove', move, { passive: false })
    node.addEventListener('touchend', end, { passive: true })
    node.addEventListener('touchcancel', cancel, { passive: true })
    return () => {
      node.removeEventListener('wheel', wheel)
      node.removeEventListener('touchstart', start)
      node.removeEventListener('touchmove', move)
      node.removeEventListener('touchend', end)
      node.removeEventListener('touchcancel', cancel)
    }
  }
}

/** Svelte action：把滚轮/触摸输入挂到歌词视口上。 */
export function lyricManualGestures(node: HTMLElement, manual: LyricManualScroll) {
  const detach = manual.attach(node)
  return { destroy: detach }
}
