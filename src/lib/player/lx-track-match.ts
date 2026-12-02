import type { SongId } from '../types/music.ts'

export const LX_TRACK_MISMATCH = '音源重新搜索的结果不包含当前歌曲，已阻止播放其他歌曲'

export function restrictNeteaseSearchResults(url: URL, body: unknown, songId?: SongId): unknown {
  if (songId === undefined || url.searchParams.get('types')?.toLowerCase() !== 'search' ||
      url.searchParams.get('source')?.toLowerCase() !== 'netease' || !Array.isArray(body)) return body
  const exact = body.filter(item => item && typeof item === 'object' && !Array.isArray(item) &&
    (typeof item.id === 'string' || typeof item.id === 'number') && String(item.id) === String(songId) &&
    (item.source == null || item.source === 'netease' || item.source === 'wy'))
  if (!exact.length) throw new Error(LX_TRACK_MISMATCH)
  return exact
}
