import { musicService } from '../../music/service.ts'
import type { Song, SongId } from '../../types/music.ts'
import { MATCH_MEDIUM, scoreCandidate, type LyricMeta } from './lyrics-match.ts'
import type { DisplayLyricLine, LyricCandidate } from './lyrics-types.ts'

/** 网易云：走 musicService（provider 门面），不碰 ncm，保持 provider 边界测试通过 */
const MIN_CANDIDATE = MATCH_MEDIUM - 0.15
const SEARCH_LIMIT = 10

export function toDisplayLines(lines: Array<{ time: number; text: string; translation?: string; words?: Array<{ time: number; duration: number; text: string }> }>): DisplayLyricLine[] {
  return lines
    .filter(line => Boolean(line.text))
    .map(line => ({ time: line.time, text: line.text, translation: line.translation ?? '', ...(line.words?.length ? { words: line.words } : {}) }))
}

export async function loadNeteaseLyrics(id: SongId): Promise<DisplayLyricLine[]> {
  return toDisplayLines(await musicService.getLyrics(id))
}

function candidateFromSong(song: Song, meta: LyricMeta, manual = false): LyricCandidate | null {
  const title = String(song.name ?? '')
  const { score, rejected } = scoreCandidate(
    { title: meta.title, artists: meta.artists, duration: meta.duration, versions: meta.versions, album: meta.album, instrumental: meta.instrumental },
    {
      title,
      artists: (song.artists ?? []).map(artist => String(artist.name ?? '')).filter(Boolean),
      duration: (Number(song.durationMs) || 0) / 1000,
      album: song.album?.name,
    },
  )
  // 手动搜索以用户输入为准：结果不按当前曲目元数据过滤，置信度只作为展示提示
  if (!manual && (rejected || score < MIN_CANDIDATE)) return null
  const id = song.id
  return {
    source: 'netease',
    key: String(id),
    title,
    artist: (song.artists ?? []).map(artist => artist.name).filter(Boolean).join(' / '),
    duration: (Number(song.durationMs) || 0) / 1000,
    confidence: score,
    lines: [],
    fetchLines: () => loadNeteaseLyrics(id),
  }
}

export async function searchNeteaseLyrics(meta: LyricMeta, keyword?: string): Promise<LyricCandidate[]> {
  const text = (keyword ?? [meta.title, meta.artists[0] ?? ''].filter(Boolean).join(' ')).trim()
  if (!text) return []
  const manual = Boolean(keyword?.trim())
  const result = await musicService.search(text, { songLimit: SEARCH_LIMIT, artistLimit: 0, playlistLimit: 0 })
  return (result.songs ?? [])
    .map(song => candidateFromSong(song, meta, manual))
    .filter((item): item is LyricCandidate => item !== null)
    .sort((a, b) => b.confidence - a.confidence)
    .slice(0, 8)
}
