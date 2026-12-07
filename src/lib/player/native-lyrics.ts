import type { DisplayLyricLine } from '../services/lyrics/lyrics-types.ts'

export const NATIVE_LYRIC_MAX_BYTES = 192 * 1024

export function nativeLyricKey(source: string | undefined, id: string | number): string {
  const kind = source === 'bilibili' || source === 'local' || source === 'webdav' ? source : 'netease'
  return kind + ':' + String(id)
}

/** Native clocks use milliseconds; application lyrics and offset use seconds. */
export function nativeLyricPayload(key: string, input: readonly DisplayLyricLine[], offset: number, instrumental: boolean) {
  const correction = Number.isFinite(offset) ? Math.max(-30, Math.min(30, offset)) : 0
  const lines = input.slice(0, 6000).filter(line => typeof line.text === 'string' && line.text.trim() && Number.isFinite(Number(line.time))).map(line => ({
    at: Math.round((Number(line.time) + correction) * 1000),
    text: line.text.slice(0, 2000), translation: (line.translation ?? '').slice(0, 2000),
  })).filter(line => Number.isSafeInteger(line.at) && line.at >= -30000 && line.at <= 86400000).sort((a, b) => a.at - b.at)
  const data = { key, lines, instrumental }
  if (new TextEncoder().encode(JSON.stringify(data)).length > NATIVE_LYRIC_MAX_BYTES) throw new Error('Native lyric payload too large')
  return data
}
