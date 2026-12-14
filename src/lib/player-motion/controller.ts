import { animate, motionValue, type MotionValue } from 'motion'
import { reducedMotion } from '../app/motion-tokens.ts'
import { panToProgress, sampleVelocity, travelRange, type Sample } from '../app/morph-geometry.ts'

export type SurfacePhase = 'closed' | 'dragging' | 'animating' | 'open'
export interface SurfaceState { phase: SurfacePhase; target: 0 | 1 }
interface TransitionOptions {
  type: 'tween'
  duration: number
  ease: (progress: number) => number
  velocity: number
  onComplete: () => void
}
interface ControllerOptions {
  reducedMotion?: () => boolean
  viewportHeight?: () => number
  now?: () => number
  spring?: { stiffness: number; damping: number; mass: number }
  animate?: (value: MotionValue<number>, target: number, options: TransitionOptions) => { stop: () => void }
}

export function createPlayerSurfaceController(options: ControllerOptions = {}) {
  const sheetProgress = motionValue(0)
  const reduced = options.reducedMotion ?? reducedMotion
  const height = options.viewportHeight ?? (() => window.innerHeight)
  const now = options.now ?? (() => performance.now())
  const transition = options.animate ?? ((value: MotionValue<number>, target: number, settings: TransitionOptions) => (
    options.spring
      ? animate(value, target, {
          type: 'spring',
          ...options.spring,
          velocity: settings.velocity,
          onComplete: settings.onComplete,
        })
      : animate(value, target, {
          type: 'tween',
          duration: settings.duration,
          ease: settings.ease,
          onComplete: settings.onComplete,
        })
  ))
  const listeners = new Set<(state: SurfaceState) => void>()
  let phase: SurfacePhase = 'closed'
  let target: 0 | 1 = 0
  let generation = 0
  let disposed = false
  let animation: { stop: () => void } | undefined
  let startY = 0
  let startProgress = 0
  let dragProgress = 0
  let dragTarget: 0 | 1 = 0
  let travel = 1
  let samples: Sample[] = []

  function publish(next: SurfacePhase) {
    phase = next
    for (const listener of listeners) listener({ phase, target })
  }

  function stop() {
    const position = sheetProgress.get()
    generation++
    animation?.stop()
    animation = undefined
    sheetProgress.stop()
    // Motion may sample one final tick when stopped; preserve the last visible frame.
    sheetProgress.set(position)
  }

  function settle(next: 0 | 1, velocity = sheetProgress.getVelocity(), force = false, fromDrag = false) {
    if (disposed || (!force && ((phase === 'animating' && target === next) || phase === (next ? 'open' : 'closed')))) return
    stop()
    target = next
    const version = generation
    if (reduced()) {
      sheetProgress.jump(next)
      publish(next ? 'open' : 'closed')
      return
    }
    const distance = Math.abs(next - sheetProgress.get())
    const duration = fromDrag ? Math.max(.1, .32 * distance) : .3
    const ease = fromDrag ? (progress: number) => 1 - Math.pow(1 - progress, 3) : (progress: number) => progress
    publish('animating')
    animation = transition(sheetProgress, next, {
      type: 'tween',
      duration,
      ease,
      velocity: Math.max(-10, Math.min(10, velocity)),
      onComplete: () => {
        if (disposed || version !== generation) return
        animation = undefined
        sheetProgress.set(next)
        publish(next ? 'open' : 'closed')
      },
    })
  }

  const controller = {
    sheetProgress,
    get phase() { return phase },
    get target() { return target },
    subscribe(listener: (state: SurfaceState) => void) {
      listeners.add(listener)
      listener({ phase, target })
      return () => { listeners.delete(listener) }
    },
    open() { settle(1) },
    close() { settle(0) },
    reset() {
      if (disposed || phase === 'closed') return
      stop()
      target = 0
      sheetProgress.jump(0)
      publish('closed')
    },
    beginDrag(y: number, time = now(), travelOverride?: number) {
      if (disposed) return
      dragTarget = target
      stop()
      startY = y
      startProgress = sheetProgress.get()
      dragProgress = startProgress
      travel = travelOverride && Number.isFinite(travelOverride) && travelOverride > 0
        ? travelOverride
        : travelRange(height())
      samples = [{ y, t: time }]
      publish('dragging')
    },
    dragTo(y: number, time = now()) {
      if (disposed || phase !== 'dragging') return
      dragProgress = panToProgress(startProgress, y - startY, travel)
      if (!reduced()) sheetProgress.set(dragProgress)
      samples.push({ y, t: time })
      if (samples.length > 12) samples.shift()
    },
    release(time = now()) {
      if (disposed || phase !== 'dragging') return
      const velocityPxPerSecond = sampleVelocity(samples, time)
      const distanceUp = startY - (samples.at(-1)?.y ?? startY)
      // Match the pre-unification mobile sheet: an opening drag commits at 25%
      // or on a fast upward flick; an open sheet dismisses after 100px downward.
      const next: 0 | 1 = dragTarget === 0
        ? (dragProgress >= .25 || (velocityPxPerSecond >= 500 && distanceUp >= 48) ? 1 : 0)
        : (distanceUp <= -100 ? 0 : 1)
      const velocity = Math.max(-10, Math.min(10, velocityPxPerSecond / travel))
      settle(next, velocity, false, true)
    },
    cancelDrag() {
      if (phase === 'dragging') settle(dragTarget, 0, false, true)
    },
    refresh() {
      if (disposed || phase === 'closed') return
      if (phase === 'dragging') { controller.cancelDrag(); return }
      if (reduced()) {
        const destination = target
        stop()
        sheetProgress.jump(destination)
        publish(destination ? 'open' : 'closed')
      } else if (phase === 'animating') {
        settle(target, sheetProgress.getVelocity(), true)
      }
    },
    destroy() {
      if (disposed) return
      disposed = true
      stop()
      listeners.clear()
      sheetProgress.destroy()
    },
  }
  return controller
}

export type PlayerSurfaceController = ReturnType<typeof createPlayerSurfaceController>
