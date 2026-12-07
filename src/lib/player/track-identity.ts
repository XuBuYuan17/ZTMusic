import type { SongId, TrackSource } from '../types/music.ts'

export interface TrackIdentity { id: SongId; source?: TrackSource }
export function trackIdentity(track: TrackIdentity | null | undefined): string | null {
  if (!track || track.id === '' || track.id === 0 || track.id === '0') return null
  return JSON.stringify([track.source ?? 'online', String(track.id)])
}
export function sameTrack(a: TrackIdentity | null | undefined, b: TrackIdentity | null | undefined): boolean {
  const key = trackIdentity(a)
  return key !== null && key === trackIdentity(b)
}
/** Prefer the saved occurrence, not the first duplicate ID. Old stores have no identity key. */
export function findRestoredTrack<T extends TrackIdentity>(
  queue: readonly T[], index: number, id: SongId, identity?: string | null,
): T | null {
  const matches = (track: T) => String(track.id) === String(id) && (!identity || trackIdentity(track) === identity)
  const selected = queue[index]
  if (selected && matches(selected)) return selected
  const candidates = queue.filter(matches)
  if (!candidates.length) return null
  // Legacy saves with conflicting providers and no matching index are ambiguous.
  return candidates.every(track => sameTrack(track, candidates[0])) ? candidates[0]! : null
}
