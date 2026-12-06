import { defineMusicProvider } from '../provider.ts'
import { searchBilibili, type BiliSearchResult } from '../../player/bilibili-search.ts'
import { biliTrack } from '../../player/bilibili-track.ts'
import type { CompactTrackInput } from '../../player/queue.ts'
import type { SearchOptions, SearchResult, Song } from '../../types/music.ts'

export const BILIBILI_PROVIDER_ID = 'bilibili'
export { bilibiliInput } from '../../player/bilibili-track.ts'

/**
 * B 站音源适配器。只实现 search：详情、歌词、歌单走它自己的接口，
 * 播放地址由播放器现有的 B 站解析链负责，不在这里重复一套。
 */
export function createBilibiliProvider() {
  return defineMusicProvider({
    id: BILIBILI_PROVIDER_ID,
    name: 'Bilibili',
    async search(query: string, _options?: SearchOptions): Promise<SearchResult> {
      const items = await searchBilibili(query)
      return { songs: items.map(toSong).filter((song): song is Song => song !== null), artists: [], playlists: [] }
    },
  })
}

/** biliTrack 已产出列表与播放所需的兼容字段（ar/al/dt/picUrl/source），这里只补类型 */
export function toSong(item: BiliSearchResult): Song | null {
  const track = biliTrack(item) as CompactTrackInput | null
  return track ? track as unknown as Song : null
}
