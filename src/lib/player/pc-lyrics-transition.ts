/**
 * PC 全屏歌词页方案 A 的 rAF 状态机：只回调帧快照，不直接操作 DOM / Svelte。
 */
import {
  PC_LYRICS_TIMING,
  sampleEnterFrame,
  sampleExitFrame,
  sampleReducedFrame,
  type Rect,
  type StageFrame,
  type StageState,
  type Viewport,
} from './pc-lyrics-frames.ts'

export {
  PC_LYRICS_TIMING,
  clamp01,
  closedStart,
  cubicBezier,
  easeApple,
  easeOutFast,
  exitStart,
  flyerScale,
  lerp,
  lerpRect,
  measureLocalRect,
  openFrame,
  sampleDragFrame,
  sampleEnterFrame,
  sampleExitFrame,
  sampleReducedFrame,
  type Rect,
  type StageFrame,
  type StageState,
  type Viewport,
} from './pc-lyrics-frames.ts'

export interface TransitionScheduler {
  now: () => number
  request: (callback: (now: number) => void) => number
  cancel: (id: number) => void
}

export interface TransitionOptions {
  scheduler?: TransitionScheduler
  reducedMotion?: () => boolean
  onFrame?: (frame: StageFrame, rawT: number, state: StageState) => void
  onStateChange?: (state: StageState) => void
  onComplete?: (state: 'open' | 'closed') => void
}

export interface TransitionInput {
  start: StageFrame
  full: Rect
  mini: Rect
  hasCover?: boolean
  durationMs?: number
  force?: boolean
}

const defaultScheduler: TransitionScheduler = {
  now: () => performance.now(),
  request: callback => requestAnimationFrame(callback),
  cancel: id => cancelAnimationFrame(id),
}

export class PcLyricsTransition {
  state: StageState = 'closed'
  private readonly scheduler: TransitionScheduler
  private readonly options: TransitionOptions
  private rafId: number | null = null
  private direction: 'enter' | 'exit' = 'enter'
  private reduced = false
  private startTs = 0
  private durationMs: number = PC_LYRICS_TIMING.enterMs
  private input: TransitionInput | null = null

  constructor(options: TransitionOptions = {}) {
    this.scheduler = options.scheduler ?? defaultScheduler
    this.options = options
  }

  get active(): boolean {
    return this.state === 'entering' || this.state === 'exiting'
  }

  enter(input: TransitionInput): boolean {
    if (!input.force && (this.state === 'open' || this.state === 'entering')) return false
    this.start('enter', input)
    return true
  }

  exit(input: TransitionInput): boolean {
    if (!input.force && (this.state === 'closed' || this.state === 'exiting')) return false
    this.start('exit', input)
    return true
  }

  cancel(): void {
    this.cancelRaf()
    this.input = null
    this.setState('closed')
  }

  private setState(next: StageState): void {
    if (this.state === next) return
    this.state = next
    this.options.onStateChange?.(next)
  }

  private start(direction: 'enter' | 'exit', input: TransitionInput): void {
    this.cancelRaf()
    this.direction = direction
    this.input = input
    this.reduced = Boolean(this.options.reducedMotion?.())
    this.durationMs = Math.max(
      0,
      input.durationMs ?? (this.reduced
        ? PC_LYRICS_TIMING.reducedMs
        : direction === 'enter' ? PC_LYRICS_TIMING.enterMs : PC_LYRICS_TIMING.exitMs),
    )
    this.startTs = this.scheduler.now()
    this.setState(direction === 'enter' ? 'entering' : 'exiting')
    this.emit(0)
    if (this.durationMs <= 0) {
      this.finish()
      return
    }
    this.rafId = this.scheduler.request(this.tick)
  }

  private readonly tick = (now: number): void => {
    this.rafId = null
    if (!this.input) return
    const rawT = Math.max(0, Math.min(1, (now - this.startTs) / Math.max(1, this.durationMs)))
    this.emit(rawT)
    if (rawT >= 1) {
      this.finish()
      return
    }
    this.rafId = this.scheduler.request(this.tick)
  }

  private emit(rawT: number): void {
    const input = this.input
    if (!input) return
    const hasCover = input.hasCover !== false
    let frame: StageFrame
    if (this.reduced) {
      frame = sampleReducedFrame(rawT, this.direction, input.start, input.full, input.mini)
    } else if (this.direction === 'enter') {
      frame = sampleEnterFrame(rawT, input.start, input.full, this.durationMs, hasCover)
    } else {
      frame = sampleExitFrame(rawT, input.start, input.mini, hasCover)
    }
    this.options.onFrame?.(frame, rawT, this.state)
  }

  private finish(): void {
    this.cancelRaf()
    const next: 'open' | 'closed' = this.direction === 'enter' ? 'open' : 'closed'
    this.input = null
    this.setState(next)
    this.options.onComplete?.(next)
  }

  private cancelRaf(): void {
    if (this.rafId !== null) {
      this.scheduler.cancel(this.rafId)
      this.rafId = null
    }
  }
}