import type { Song, SongId } from '../types/music.ts'

export interface LxNeteaseMusicInfo {
  id: string
  source: 'wy'
  name: string
  singer: string
  interval: string | null
  songmid: SongId
  albumName: string
  albumId?: SongId
  img: string
  types: []
  _types: Record<string, never>
  meta: {
    songId: SongId
    albumName: string
    albumId?: SongId
    picUrl: string
    qualitys: []
    _qualitys: Record<string, never>
  }
}

export function adaptNeteaseMusicInfo(song: Song): { musicInfo: LxNeteaseMusicInfo; original: Song } {
  if (song.providerId !== 'netease' || (song.source && song.source !== 'online')) {
    throw new Error('当前歌曲不是网易云在线歌曲，无法转换为网易音源格式')
  }
  const songId = song.sourceId
  if ((typeof songId !== 'string' && typeof songId !== 'number') || !/^\d+$/.test(String(songId)) || String(songId) === '0') {
    throw new Error('歌曲缺少有效的网易云歌曲 ID')
  }
  const seconds = Number.isFinite(song.durationMs) && song.durationMs > 0 ? Math.floor(song.durationMs / 1000) : 0
  const interval = seconds ? `${Math.floor(seconds / 60).toString().padStart(2, '0')}:${(seconds % 60).toString().padStart(2, '0')}` : null
  const albumName = song.album?.name || ''
  const albumId = song.album?.id
  const picUrl = song.coverUrl || ''
  // ponytail: 队列不保留歌曲音质清单，因此留空；恢复平台音质元数据后再填入已知档位。
  return {
    original: song,
    musicInfo: {
      id: String(songId),
      source: 'wy',
      name: song.name,
      singer: song.artists.map(artist => artist.name).filter(Boolean).join('、'),
      interval,
      songmid: songId,
      albumName,
      albumId,
      img: picUrl,
      types: [],
      _types: {},
      meta: { songId, albumName, albumId, picUrl, qualitys: [], _qualitys: {} },
    },
  }
}
