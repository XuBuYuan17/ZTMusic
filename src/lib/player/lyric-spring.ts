import type { LyricNodeKind } from './lyric-timeline.ts'

export type LyricSpringKind = LyricNodeKind

export interface LyricRowSpring {
  kind: LyricSpringKind
  y: number
  vy: number
  targetY: number
  scale: number
  vScale: number
  press: number
  vPress: number
  height: number
  vHeight: number
  targetHeight: number
  lineHeight: number
  delayUntil: number
}

export interface LyricSpringOptions {
  stiffness?: number
  damping?: number
  scaleStiffness?: number
  scaleDamping?: number
  pressStiffness?: number
  pressDamping?: number
  heightStiffness?: number
  heightDamping?: number
  waveStaggerMs?: number
  maxWaveDelayMs?: number
  anchorRatio?: number
  rowGap?: number
  intervalHeight?: number
}

const SUBSTEP = 1 / 240
const POS_EPS = 0.06
const VEL_EPS = 0.06
const SCALE_EPS = 0.0006
const SCALE_VEL_EPS = 0.002
const PRESS_EPS = 0.0006
const PRESS_VEL_EPS = 0.004
const HEIGHT_EPS = 0.08
const HEIGHT_VEL_EPS = 0.08
const INACTIVE_SCALE = 0.93

function springIntegrate(position: number, velocity: number, target: number, stiffness: number, damping: number, h: number): [number, number] {
  const nextVelocity = velocity + (-stiffness * (position - target) - damping * velocity) * h
  const nextPosition = position + nextVelocity * h
  return [nextPosition, nextVelocity]
}

/** Soft rubber band used when a manual lyric drag reaches the list edge. */
export function rubberBand(offset: number, min: number, max: number, softness = 140): number {
  if (!Number.isFinite(offset)) return 0
  if (min > max) return 0
  if (offset < min) {
    const excess = min - offset
    return min - excess * softness / (softness + excess)
  }
  if (offset > max) {
    const excess = offset - max
    return max + excess * softness / (softness + excess)
  }
  return offset
}

/** Friction decay for touch/wheel inertia, kept pure for cross-refresh-rate consistency. */
export function integrateInertia(offset: number, velocity: number, dtSeconds: number, friction = 5.5): [number, number] {
  if (!Number.isFinite(offset) || !Number.isFinite(velocity) || !Number.isFinite(dtSeconds)) return [0, 0]
  const dt = Math.max(0, Math.min(0.064, dtSeconds))
  const nextOffset = offset + velocity * dt
  const nextVelocity = velocity * Math.exp(-friction * dt)
  return [Math.abs(nextVelocity) < 2 ? 0 : nextOffset, Math.abs(nextVelocity) < 2 ? 0 : nextVelocity]
}

export class LyricSpringEngine {
  rows: LyricRowSpring[] = []
  viewportHeight = 0
  activeIndex = -1
  lastTime = 0
  private idle = true
  readonly stiffness: number
  readonly damping: number
  readonly scaleStiffness: number
  readonly scaleDamping: number
  readonly pressStiffness: number
  readonly pressDamping: number
  readonly heightStiffness: number
  readonly heightDamping: number
  readonly waveStaggerMs: number
  readonly maxWaveDelayMs: number
  readonly anchorRatio: number
  readonly rowGap: number
  readonly intervalHeight: number

  constructor(options: LyricSpringOptions = {}) {
    this.stiffness = options.stiffness ?? 180
    this.damping = options.damping ?? 22
    this.scaleStiffness = options.scaleStiffness ?? 220
    this.scaleDamping = options.scaleDamping ?? 26
    this.pressStiffness = options.pressStiffness ?? 320
    this.pressDamping = options.pressDamping ?? 16
    this.heightStiffness = options.heightStiffness ?? 260
    this.heightDamping = options.heightDamping ?? 26
    this.waveStaggerMs = options.waveStaggerMs ?? 38
    this.maxWaveDelayMs = options.maxWaveDelayMs ?? 220
    this.anchorRatio = options.anchorRatio ?? 0.31
    this.rowGap = options.rowGap ?? 14
    this.intervalHeight = options.intervalHeight ?? 54
  }

  reset(kinds: readonly LyricSpringKind[]): void {
    this.rows = kinds.map(kind => ({
      kind,
      y: 0,
      vy: 0,
      targetY: 0,
      scale: 1,
      vScale: 0,
      press: 0,
      vPress: 0,
      height: 0,
      vHeight: 0,
      targetHeight: 0,
      lineHeight: 34,
      delayUntil: 0,
    }))
    this.activeIndex = -1
    this.lastTime = 0
    this.idle = false
  }

  setViewportHeight(height: number): void {
    this.viewportHeight = Number.isFinite(height) ? Math.max(0, height) : 0
    this.recomputeTargets()
    this.idle = false
  }

  setLineHeights(heights: readonly number[]): void {
    this.rows.forEach((row, index) => {
      if (row.kind !== 'line') return
      const height = Number(heights[index])
      if (Number.isFinite(height) && height > 0) row.lineHeight = Math.max(1, height)
    })
    this.recomputeTargets()
    this.idle = false
  }

  setIntervalTargetHeight(index: number, height: number): void {
    const row = this.rows[index]
    if (!row || row.kind !== 'interval') return
    const next = Number.isFinite(height) ? Math.max(0, height) : 0
    if (row.targetHeight === next) return
    row.targetHeight = next
    this.idle = false
  }

  setActive(index: number, nowMs: number, immediate = false): void {
    if (!this.rows.length) return
    const next = Math.max(0, Math.min(this.rows.length - 1, index))
    this.activeIndex = next
    this.idle = false
    if (immediate) {
      for (const row of this.rows) {
        if (row.kind !== 'interval') continue
        row.height = row.targetHeight
        row.vHeight = 0
      }
    }
    this.recomputeTargets()
    this.rows.forEach((row, i) => {
      const delay = Math.min(this.maxWaveDelayMs, Math.abs(i - next) * this.waveStaggerMs)
      row.delayUntil = immediate ? 0 : nowMs + delay
      if (!immediate) return
      row.y = row.targetY
      row.vy = 0
      row.scale = i === next ? 1 : INACTIVE_SCALE
      row.vScale = 0
      row.press = 0
      row.vPress = 0
    })
  }

  press(index: number): void {
    const row = this.rows[index]
    if (!row) return
    row.press = Math.max(row.press, 0.055)
    row.vPress = 0
    this.idle = false
  }

  begin(nowMs: number): void {
    this.lastTime = nowMs
  }

  recomputeTargets(): void {
    const count = this.rows.length
    if (!count) return
    const active = this.activeIndex < 0 ? 0 : Math.max(0, Math.min(count - 1, this.activeIndex))
    const heights: number[] = []
    const centers: number[] = []
    let cursor = 0
    for (let i = 0; i < count; i++) {
      const row = this.rows[i]!
      const height = row.kind === 'interval' ? row.height : row.lineHeight
      heights.push(height)
      centers.push(cursor + height / 2)
      cursor += height + (i < count - 1 ? this.rowGap : 0)
    }
    const activeCenter = centers[active]!
    const anchor = this.viewportHeight * this.anchorRatio
    for (let i = 0; i < count; i++) {
      this.rows[i]!.targetY = anchor + centers[i]! - activeCenter - heights[i]! / 2
    }
  }

  getManualBounds(): { min: number; max: number } {
    const count = this.rows.length
    if (!count) return { min: 0, max: 0 }
    const active = this.activeIndex < 0 ? 0 : Math.max(0, Math.min(count - 1, this.activeIndex))
    const centers: number[] = []
    let cursor = 0
    for (let i = 0; i < count; i++) {
      const row = this.rows[i]!
      const height = row.kind === 'interval' ? row.height : row.lineHeight
      centers.push(cursor + height / 2)
      cursor += height + (i < count - 1 ? this.rowGap : 0)
    }
    const activeCenter = centers[active]!
    return { min: activeCenter - centers[count - 1]!, max: activeCenter - centers[0]! }
  }

  step(nowMs: number): boolean {
    if (!this.rows.length) return true
    if (this.idle) { this.lastTime = nowMs; return true }
    if (!this.lastTime) this.lastTime = nowMs
    const rawDt = nowMs - this.lastTime
    this.lastTime = nowMs
    if (!Number.isFinite(rawDt) || rawDt <= 0) return this.isSettled(nowMs)
    const total = Math.min(0.064, rawDt / 1000)
    const steps = Math.max(1, Math.ceil(total / SUBSTEP))
    const h = total / steps
    const start = nowMs - total * 1000
    const active = this.activeIndex < 0 ? 0 : Math.max(0, Math.min(this.rows.length - 1, this.activeIndex))

    for (let s = 1; s <= steps; s++) {
      const t = start + s * h * 1000
      let heightChanged = false
      for (const row of this.rows) {
        if (row.kind !== 'interval') continue
        if (Math.abs(row.height - row.targetHeight) < HEIGHT_EPS && Math.abs(row.vHeight) < HEIGHT_VEL_EPS) {
          row.height = row.targetHeight
          row.vHeight = 0
          continue
        }
        const [height, velocity] = springIntegrate(row.height, row.vHeight, row.targetHeight, this.heightStiffness, this.heightDamping, h)
        row.height = Math.max(0, height)
        row.vHeight = velocity
        heightChanged = true
      }
      if (heightChanged) this.recomputeTargets()

      for (let i = 0; i < this.rows.length; i++) {
        const row = this.rows[i]!
        if (t < row.delayUntil) continue
        const targetScale = i === active ? 1 : INACTIVE_SCALE
        if (Math.abs(row.y - row.targetY) < POS_EPS && Math.abs(row.vy) < VEL_EPS) {
          row.y = row.targetY
          row.vy = 0
        } else {
          const [y, vy] = springIntegrate(row.y, row.vy, row.targetY, this.stiffness, this.damping, h)
          row.y = y
          row.vy = vy
        }
        if (Math.abs(row.scale - targetScale) < SCALE_EPS && Math.abs(row.vScale) < SCALE_VEL_EPS) {
          row.scale = targetScale
          row.vScale = 0
        } else {
          const [scale, vScale] = springIntegrate(row.scale, row.vScale, targetScale, this.scaleStiffness, this.scaleDamping, h)
          row.scale = Math.max(0.88, Math.min(1.06, scale))
          row.vScale = vScale
        }
        if (Math.abs(row.press) < PRESS_EPS && Math.abs(row.vPress) < PRESS_VEL_EPS) {
          row.press = 0
          row.vPress = 0
        } else {
          const [press, vPress] = springIntegrate(row.press, row.vPress, 0, this.pressStiffness, this.pressDamping, h)
          row.press = Math.max(-0.04, Math.min(0.08, press))
          row.vPress = vPress
        }
      }
    }
    const settled = this.isSettled(nowMs)
    if (settled) this.idle = true
    return settled
  }

  isSettled(nowMs = this.lastTime): boolean {
    if (!this.rows.length) return true
    const active = this.activeIndex < 0 ? 0 : Math.max(0, Math.min(this.rows.length - 1, this.activeIndex))
    for (let i = 0; i < this.rows.length; i++) {
      const row = this.rows[i]!
      const targetScale = i === active ? 1 : INACTIVE_SCALE
      if (nowMs < row.delayUntil && (Math.abs(row.y - row.targetY) > POS_EPS || Math.abs(row.scale - targetScale) > SCALE_EPS)) return false
      if (Math.abs(row.y - row.targetY) > POS_EPS || Math.abs(row.vy) > VEL_EPS) return false
      if (Math.abs(row.scale - targetScale) > SCALE_EPS || Math.abs(row.vScale) > SCALE_VEL_EPS) return false
      if (Math.abs(row.press) > PRESS_EPS || Math.abs(row.vPress) > PRESS_VEL_EPS) return false
      if (row.kind === 'interval' && (Math.abs(row.height - row.targetHeight) > HEIGHT_EPS || Math.abs(row.vHeight) > HEIGHT_VEL_EPS)) return false
    }
    return true
  }
}
