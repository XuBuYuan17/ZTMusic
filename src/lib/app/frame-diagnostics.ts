/** Foreground-only, explicitly started rAF cadence sampling. Not GPU/presentation timing. */
export const SAMPLE_MS = 20000
/** 仅开发构建或显式开启 localStorage.debug_diagnostics='true' 时采集；发布构建下 start/mark 均为空操作。 */
function diagnosticsEnabledByDefault(): boolean {
  try {
    if (import.meta.env?.DEV) return true
    return typeof localStorage !== 'undefined' && localStorage.getItem('debug_diagnostics') === 'true'
  } catch { return Boolean(import.meta.env?.DEV) }
}
const MAX_INTERVALS = 6000
const MAX_MARKERS = 80
const LABELS = ['lyrics-open', 'lyrics-close', 'navigation-push', 'navigation-pop', 'navigation-tab', 'playlist-drag'] as const
export type MotionLabel = typeof LABELS[number]
export type StopReason = 'completed' | 'manual' | 'hidden' | 'limit'
export interface FrameMarker { label: MotionLabel; elapsedMs: number }
export interface FrameStats {
  intervals: number; meanHz: number | null; medianMs: number | null; p95Ms: number | null; maxMs: number | null
  over25Ms: number; over50Ms: number; over100Ms: number
}
export interface InteractionFrameStats { label: MotionLabel; elapsedMs: number; durationMs: number; stats: FrameStats }
export interface FrameReport {
  schemaVersion: 2; reason: StopReason; durationMs: number; stats: FrameStats
  interactions: InteractionFrameStats[]; markers: FrameMarker[]; slowIntervals: Array<{ elapsedMs: number; intervalMs: number }>
}
export interface FrameSnapshot { running: boolean; report: FrameReport | null }
const round = (n: number) => Math.round(n * 10) / 10
export function frameStats(intervals: readonly number[]): FrameStats {
  const sorted = intervals.filter(n => Number.isFinite(n) && n > 0).sort((a,b) => a-b)
  const count = sorted.length
  const quantile = (q: number) => count ? round(sorted[Math.ceil(count * q) - 1]!) : null
  const total = sorted.reduce((a,b) => a+b, 0)
  return {
    intervals: count, meanHz: count ? round(1000 * count / total) : null,
    medianMs: quantile(.5), p95Ms: quantile(.95), maxMs: quantile(1),
    over25Ms: sorted.filter(n => n > 25).length, over50Ms: sorted.filter(n => n > 50).length,
    over100Ms: sorted.filter(n => n > 100).length,
  }
}
interface FrameHost {
  now(): number
  request(fn: (timestamp: number) => void): number
  cancel(id: number): void
  timeout(fn: () => void, ms: number): ReturnType<typeof setTimeout>
  clearTimeout(id: ReturnType<typeof setTimeout>): void
  hidden(): boolean
  watchVisibility(fn: () => void): () => void
}
const browserHost: FrameHost = {
  now: () => performance.now(),
  request: fn => requestAnimationFrame(fn),
  cancel: id => cancelAnimationFrame(id),
  timeout: (fn, ms) => setTimeout(fn, ms),
  clearTimeout: id => clearTimeout(id),
  hidden: () => typeof document === 'undefined' || document.hidden,
  watchVisibility(fn) {
    document.addEventListener('visibilitychange', fn)
    return () => document.removeEventListener('visibilitychange', fn)
  },
}
interface SamplingSession { started: number; previous: number | null; intervals: number[]; intervalEnds: number[]; markers: FrameMarker[]; slow: FrameReport['slowIntervals']; frame: number | null; timer: ReturnType<typeof setTimeout> | null; unwatch: (() => void) | null }
export function createFrameDiagnostics(host: FrameHost = browserHost, enabled: boolean = diagnosticsEnabledByDefault()) {
  let active: SamplingSession | null = null
  let report: FrameReport | null = null
  const listeners = new Set<(snapshot: FrameSnapshot) => void>()
  function snapshot(): FrameSnapshot {
    return { running: active !== null, report: report ? { ...report, stats: { ...report.stats }, interactions: report.interactions.map(x => ({...x, stats: {...x.stats}})), markers: report.markers.map(x => ({...x})), slowIntervals: report.slowIntervals.map(x => ({...x})) } : null }
  }
  function publish(): void {
    for (const listener of listeners) { try { listener(snapshot()) } catch { /* keep sampling independent of UI */ } }
  }
  function cleanup(): void {
    const session = active
    if (!session) return
    active = null
    if (session.frame !== null) host.cancel(session.frame)
    if (session.timer !== null) host.clearTimeout(session.timer)
    session.unwatch?.()
  }
  function stop(reason: StopReason = 'manual'): void {
    const session = active
    if (!session) return
    cleanup()
    const durationMs = round(Math.max(0, host.now() - session.started))
    // Each marker opens an observation window of up to 800 ms, truncated
    // by the next marker or the end of sampling. This is not an animation duration.
    const interactions = session.markers.map((mark, i) => {
      const end = Math.min(durationMs, mark.elapsedMs + 800, session.markers[i+1]?.elapsedMs ?? Infinity)
      const values = session.intervals.filter((_, index) => session.intervalEnds[index]! > mark.elapsedMs && session.intervalEnds[index]! <= end)
      return {...mark, durationMs: round(Math.max(0,end-mark.elapsedMs)), stats: frameStats(values)}
    })
    report = { schemaVersion: 2, reason, durationMs, stats: frameStats(session.intervals), interactions, markers: session.markers, slowIntervals: session.slow }
    publish()
  }
  function start(): boolean {
    if (!enabled || active || host.hidden()) return false
    report = null
    const session: SamplingSession = { started: host.now(), previous: null, intervals: [], intervalEnds: [], markers: [], slow: [], frame: null, timer: null, unwatch: null }
    active = session
    function frame(timestamp: number): void {
      if (active !== session) return
      session.frame = null
      if (host.hidden()) { stop('hidden'); return }
      if (Number.isFinite(timestamp)) {
        const previous = session.previous
        if (previous === null || timestamp > previous) {
          session.previous = timestamp
          if (previous !== null) {
            const delta = timestamp - previous
            session.intervals.push(delta)
            session.intervalEnds.push(Math.max(0, timestamp - session.started))
            if (delta > 25 && session.slow.length < 100) session.slow.push({ elapsedMs: round(Math.max(0, timestamp - session.started)), intervalMs: round(delta) })
          }
        }
      }
      if (session.intervals.length >= MAX_INTERVALS) { stop('limit'); return }
      if (host.now() - session.started >= SAMPLE_MS) { stop('completed'); return }
      session.frame = host.request(frame)
    }
    try {
      session.unwatch = host.watchVisibility(() => { if (active === session && host.hidden()) stop('hidden') })
      session.timer = host.timeout(() => { if (active === session) stop(host.hidden() ? 'hidden' : 'completed') }, SAMPLE_MS)
      session.frame = host.request(frame)
    } catch { cleanup(); publish(); return false }
    publish()
    return true
  }
  return {
    snapshot, start, stop,
    get enabled(): boolean { return enabled },
    clear(): void { cleanup(); report = null; publish() },
    mark(label: MotionLabel): void {
      if (!enabled) return
      const session = active
      if (!session || !LABELS.includes(label) || session.markers.length >= MAX_MARKERS) return
      session.markers.push({ label, elapsedMs: round(Math.max(0, host.now() - session.started)) })
    },
    subscribe(listener: (value: FrameSnapshot) => void): () => void {
      listeners.add(listener); listener(snapshot())
      return () => { listeners.delete(listener) }
    },
  }
}
export const frameDiagnostics = createFrameDiagnostics()
