import { createTimeoutSignal } from '../../utils/timeout-signal.ts'
import { parseLRC } from '../../utils/lyrics.ts'
import { MATCH_MEDIUM, scoreCandidate, type LyricMeta } from './lyrics-match.ts'
import type { DisplayLyricLine, LyricCandidate } from './lyrics-types.ts'

/**
 * LRCLIB：MIT 项目，接口 CORS 全开（实测 `access-control-allow-origin: *`），
 * 浏览器与桌面 WebView 都能直连，不用过代理。
 */
const ENDPOINT = 'https://lrclib.net/api/search'
const TIMEOUT_MS = 6000
const MIN_CANDIDATE = MATCH_MEDIUM - 0.15

interface LrclibItem {
  id?: number
  trackName?: string
  artistName?: string
  albumName?: string | null
  duration?: number
  instrumental?: boolean
  syncedLyrics?: string | null
  plainLyrics?: string | null
}

export function linesFromLrc(text: unknown): DisplayLyricLine[] {
  return parseLRC(text).map(line => ({ time: line.time, text: line.content, translation: '' }))
}

export async function searchLrclib(meta: LyricMeta, query?: string, signal?: AbortSignal): Promise<LyricCandidate[]> {
  const manual = query?.trim()
  if (!manual && !meta.title) return []
  const url = new URL(ENDPOINT)
  if (manual) {
    // 手动搜索以用户输入为准：结果不再拿当前曲目元数据过滤
    url.searchParams.set('q', manual)
  } else if (meta.artists[0]) {
    url.searchParams.set('track_name', meta.title)
    url.searchParams.set('artist_name', meta.artists[0])
  } else {
    url.searchParams.set('q', meta.title)
  }
  const timeout = createTimeoutSignal(TIMEOUT_MS, signal)
  try {
    const response = await fetch(url, {
      signal: timeout.signal,
      headers: { 'Lrclib-Client': 'ZTMusic (https://github.com/XuBuYuan17/ZTMusic)' },
    })
    if (!response.ok) throw new Error(`LRCLIB ${response.status}`)
    const items = await response.json()
    if (!Array.isArray(items)) return []

    return (items as LrclibItem[])
      .map((item): LyricCandidate | null => {
        const synced = typeof item.syncedLyrics === 'string' ? item.syncedLyrics : ''
        const plain = typeof item.plainLyrics === 'string' ? item.plainLyrics : ''
        if (!synced && !(item.instrumental && plain)) return null
        const title = String(item.trackName ?? '')
        const { score, rejected } = scoreCandidate(
          { title: meta.title, artists: meta.artists, duration: meta.duration, versions: meta.versions, album: meta.album, instrumental: meta.instrumental },
          { title, artists: [String(item.artistName ?? '')], duration: Number(item.duration) || 0, album: item.albumName ?? undefined, instrumental: item.instrumental },
        )
        if (!manual && (rejected || score < MIN_CANDIDATE)) return null
        return {
          source: 'lrclib',
          key: String(item.id ?? `${title}-${item.artistName ?? ''}`),
          title,
          artist: String(item.artistName ?? ''),
          duration: Number(item.duration) || 0,
          confidence: score,
          instrumental: Boolean(item.instrumental),
          lines: linesFromLrc(synced),
        }
      })
      .filter((item): item is LyricCandidate => item !== null && item.lines.length > 0)
      .sort((a, b) => b.confidence - a.confidence)
      .slice(0, 8)
  } finally {
    timeout.clear()
  }
}
