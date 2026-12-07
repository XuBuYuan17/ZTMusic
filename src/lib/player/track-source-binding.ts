import type { CompactTrack } from './queue.ts'
import { QUALITY_ORDER } from './quality.ts'

export const TRACK_SOURCE_BINDINGS_KEY = 'track_source_bindings_v1'
const BV = /^BV[0-9A-Za-z]{10}$/
const NCM = /^[1-9][0-9]{0,18}$/
export type CrossSourceChoice = `bilibili:${string}` | `netease:${string}`
export interface TrackSourceBinding { choice: CrossSourceChoice; quality: string; title: string; artist: string }

export function trackSourceKey(track: Pick<CompactTrack, 'id' | 'source'> | null): string | null {
  if (!track || track.source === 'local' || track.source === 'webdav') return null
  const id = String(track.id)
  return track.source === 'bilibili' ? BV.test(id) ? 'bilibili:' + id : null : NCM.test(id) ? 'netease:' + id : null
}

export function crossSourceChoice(value: unknown): CrossSourceChoice | null {
  if (typeof value !== 'string') return null
  if (value.startsWith('bilibili:') && BV.test(value.slice(9))) return value as CrossSourceChoice
  if (value.startsWith('netease:') && NCM.test(value.slice(8))) return value as CrossSourceChoice
  return null
}
export function isCrossSourceFor(track: Pick<CompactTrack, 'id' | 'source'> | null, value: unknown): value is CrossSourceChoice {
  const key = trackSourceKey(track), choice = crossSourceChoice(value)
  return !!key && !!choice && key.split(':')[0] !== choice.split(':')[0]
}

function normalizeBinding(key: string, raw: unknown): TrackSourceBinding | null {
  if (!crossSourceChoice(key) || !raw || typeof raw !== 'object') return null
  const v = raw as Partial<TrackSourceBinding>
  const choice = crossSourceChoice(v.choice)
  if (!choice || key.split(':')[0] === choice.split(':')[0] || typeof v.quality !== 'string' || !QUALITY_ORDER.includes(v.quality)) return null
  return { choice, quality: v.quality, title: typeof v.title === 'string' ? v.title.slice(0, 180) : '', artist: typeof v.artist === 'string' ? v.artist.slice(0, 120) : '' }
}
function availableStorage(): Pick<Storage, 'getItem' | 'setItem'> | null {
  try { return typeof localStorage === 'undefined' ? null : localStorage } catch { return null }
}
type BindingStore = Pick<Storage, 'getItem' | 'setItem'>
export function readTrackSourceBindings(store: BindingStore | null = availableStorage()): Record<string, TrackSourceBinding> {
  try {
    const raw: unknown = JSON.parse(store?.getItem(TRACK_SOURCE_BINDINGS_KEY) ?? '{}')
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {}
    return Object.fromEntries(Object.entries(raw).slice(-512).flatMap(([key, value]) => {
      const binding = normalizeBinding(key, value)
      return binding ? [[key, binding]] : []
    }))
  } catch { return {} }
}
export function readTrackSourceBinding(track: Pick<CompactTrack, 'id' | 'source'> | null, store?: BindingStore | null): TrackSourceBinding | null {
  const key = trackSourceKey(track)
  return key ? readTrackSourceBindings(store)[key] ?? null : null
}
export function saveTrackSourceBinding(track: Pick<CompactTrack, 'id' | 'source'>, value: TrackSourceBinding | null, store: BindingStore | null = availableStorage()): void {
  const key = trackSourceKey(track)
  if (!key || !store) throw new Error('无法保存音源绑定')
  const all = readTrackSourceBindings(store)
  delete all[key]
  if (value) {
    const binding = normalizeBinding(key, value)
    if (!binding) throw new Error('音源绑定无效')
    all[key] = binding
  }
  store.setItem(TRACK_SOURCE_BINDINGS_KEY, JSON.stringify(Object.fromEntries(Object.entries(all).slice(-512))))
}
