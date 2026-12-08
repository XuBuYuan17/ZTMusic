/** Opt-in, bounded, in-memory playback observations. Never accept raw errors or media URLs. */
export type DiagnosticEvent = 'start' | 'resolved' | 'buffering' | 'ready' | 'playing' | 'source-failed' | 'fallback' | 'failed' | 'paused' | 'ended' | 'superseded' | 'native-dispatched' | 'native-ack' | 'native-buffering' | 'native-ready' | 'native-playing'
type Source = 'netease' | 'bilibili' | 'local' | 'webdav' | 'other'
type Route = Source | 'lx' | 'cross-source' | 'plugin'
export interface PlaybackObservation {
  attempt: number
  startedAtMs: number
  bvid?: string
  errorDetails: Array<{ elapsedMs: number; context: string; kind: string; code: number | null; readyState: number | null; networkState: number | null; reason?: string }>
  engine: 'web-audio' | 'android-native'
  source: Source
  route: Route | null
  resolveMs: number | null
  readyMs: number | null
  playingMs: number | null
  failures: number
  fallbacks: number
  events: Array<{ event: DiagnosticEvent; elapsedMs: number }>
}
export interface DiagnosticSnapshot { enabled: boolean; attempts: PlaybackObservation[] }
const EVENTS: readonly DiagnosticEvent[] = ['start', 'resolved', 'buffering', 'ready', 'playing', 'source-failed', 'fallback', 'failed', 'paused', 'ended', 'superseded', 'native-dispatched', 'native-ack', 'native-buffering', 'native-ready', 'native-playing']
const MAX_ATTEMPTS = 24
const MAX_EVENTS = 32
function sourceKind(value: unknown): Source {
  switch (value) {
    case 'netease': case 'bilibili': case 'local': case 'webdav': return value
    case undefined: return 'netease'
    default: return 'other'
  }
}
function routeKind(level: unknown): Route {
  if (typeof level !== 'string') return 'other'
  if (level.startsWith('cross:')) return 'cross-source'
  if (level.startsWith('lx-original:')) return 'netease'
  if (level.startsWith('lx:')) return 'lx'
  if (level.startsWith('plugin:')) return 'plugin'
  if (['standard', 'higher', 'exhigh', 'lossless'].some(x => level === x || level.startsWith(x + '+'))) return 'netease'
  return sourceKind(level)
}
export function createPlaybackDiagnostics(now = () => performance.now()) {
  let enabled = false
  let serial = 0
  let attempts: PlaybackObservation[] = []
  let active: { request: number; started: number; row: PlaybackObservation } | null = null
  const listeners = new Set<(value: DiagnosticSnapshot) => void>()
  function snapshot(): DiagnosticSnapshot {
    return { enabled, attempts: attempts.map(row => ({ ...row, events: row.events.map(event => ({ ...event })), errorDetails: row.errorDetails.map(detail => ({ ...detail })) })) }
  }
  function publish(): void {
    for (const listener of listeners) {
      try { listener(snapshot()) } catch { /* diagnostics must not affect playback */ }
    }
  }
  function mark(request: number, event: DiagnosticEvent, level?: unknown): void {
    if (!enabled || !active || active.request !== request || !EVENTS.includes(event) || event === 'start') return
    const row = active.row
    const elapsedMs = Math.max(0, Math.round(now() - active.started))
    if (!Number.isFinite(elapsedMs)) return
    if (event === 'resolved') {
      if (row.resolveMs !== null) return
      row.resolveMs = elapsedMs
      row.route = routeKind(level)
    }
    if ((event === 'ready' || event === 'native-ready') && row.readyMs === null) row.readyMs = elapsedMs
    if ((event === 'playing' || event === 'native-playing') && row.playingMs === null) row.playingMs = elapsedMs
    if (event === 'source-failed') row.failures++
    if (event === 'fallback') row.fallbacks++
    if (row.events.at(-1)?.event !== event || event === 'source-failed' || event === 'fallback') {
      row.events.push({ event, elapsedMs })
      if (row.events.length > MAX_EVENTS) row.events.splice(1, 1)
    } else return
    if (event === 'failed' || event === 'ended' || event === 'superseded') active = null
    publish()
  }
  return {
    snapshot,
    isEnabled(): boolean { return enabled },
    subscribe(listener: (value: DiagnosticSnapshot) => void): () => void {
      listeners.add(listener)
      listener(snapshot())
      return () => { listeners.delete(listener) }
    },
    setEnabled(value: boolean): void {
      if (enabled === value) return
      enabled = value
      if (!enabled) { active = null; attempts = []; serial = 0 }
      publish()
    },
    clear(): void { active = null; attempts = []; serial = 0; publish() },
    begin(request: number, source: unknown, native: boolean, id?: unknown): void {
      if (!enabled) return
      if (active) mark(active.request, 'superseded')
      const row: PlaybackObservation = {
        attempt: ++serial, startedAtMs: Date.now(), errorDetails: [],
        ...(source === 'bilibili' && typeof id === 'string' && /^BV[0-9A-Za-z]{10}$/.test(id) ? { bvid: id } : {}), engine: native ? 'android-native' : 'web-audio',
        source: sourceKind(source), route: null, resolveMs: null, readyMs: null, playingMs: null,
        failures: 0, fallbacks: 0, events: [{ event: 'start', elapsedMs: 0 }],
      }
      active = { request, started: now(), row }
      attempts.unshift(row)
      if (attempts.length > MAX_ATTEMPTS) attempts.pop()
      publish()
    },
    mark,
    recordFailure(request: number, context: string, err: unknown, kind: unknown = 'unknown'): void {
      if (!enabled || !active || active.request !== request) return
      const obj = err && typeof err === 'object' ? err as Record<string,unknown> : {}
      const message = typeof err === 'string' ? err : typeof obj.message === 'string' ? obj.message : ''
      // Only local Bilibili resolver messages and numeric API codes are allowed.
      const safeReason = /^(?:视频标识无效|B 站会话不可用|B 站账号已更改|获取视频信息失败(?:：-?\d{1,10})?|获取播放地址失败(?:：-?\d{1,10})?|视频信息不完整|当前视频没有可用音频|B 站请求失败: HTTP \d{3}(?: [A-Za-z ]{1,40})?|B 站响应过大|读取 B 站响应失败|B 站响应格式错误|B 站播放地址无效|播放加载超时)$/.test(message) ? message : undefined
      const number = (value: unknown, max: number) => typeof value === 'number' && Number.isInteger(value) && value >= 0 && value <= max ? value : null
      const rows = active.row.errorDetails
      rows.push({elapsedMs:Math.max(0,Math.round(now()-active.started)),context:/^[A-Za-z][A-Za-z0-9]{0,63}$/.test(context)?context:'unknown',
        kind:typeof kind === 'string' && ['unknown','no_url','network','timeout','auth','trial','media_not_supported','media_aborted','playback'].includes(kind)?kind:'unknown',
        code:number(obj.code,4),readyState:number(obj.readyState,4),networkState:number(obj.networkState,3),reason:safeReason})
      if(rows.length>12)rows.shift()
      publish()
    },
    finish(): void { if (active) mark(active.request, 'superseded') },
    report(): string {
      return JSON.stringify({ schemaVersion: 1, ...snapshot() }, null, 2)
    },
  }
}
export const playbackDiagnostics = createPlaybackDiagnostics()
