import type { SongId } from '../types/music.ts'
/** Local preference only; this never writes to the provider or unlikes a song. */
export function excludedRecommendations<T extends { id?: SongId | null }>(tracks: readonly T[], excluded: ReadonlySet<string>): T[] {
  return tracks.filter(track => track.id != null && !excluded.has(String(track.id)))
}
export function normalizeExclusions(raw: unknown): string[] {
  return Array.isArray(raw) ? [...new Set(raw.filter((value): value is string => typeof value === 'string' && value.length > 0))].slice(-500) : []
}
