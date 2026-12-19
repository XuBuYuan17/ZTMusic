import { ncm } from '../../api/client.ts'
import { normalizeSong } from '../../utils/normalize.ts'
import { parseLyricResponse } from '../../utils/lyrics.ts'
import { neteaseAttenuationDb } from '../../player/loudness.ts'
import { defineMusicProvider, type MusicProvider } from '../provider.ts'
import type {
  AlbumDetail,
  ArtistDetail,
  HotSearchItem,
  LegacyAlbumRef,
  LegacyArtistRef,
  LyricLine,
  PlayStream,
  PlaylistDetail,
  ProviderAlbum,
  ProviderArtist,
  ProviderPlaylist,
  SearchResult,
  Song,
  SongId,
  StreamOptions,
} from '../../types/music.ts'

// ── 外部 API 响应是宽松 JSON，统一在边界处收窄，不让 any 向内扩散 ──

type NcmRecord = Record<string, unknown>

function asRecord(value: unknown): NcmRecord {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
    ? value as NcmRecord
    : {}
}

function checkedResponse(value: unknown): NcmRecord {
  const response = asRecord(value)
  if (response.code !== undefined && Number(response.code) !== 200) {
    throw new Error(asString(response.message) || asString(response.msg) || `Netease API error: ${response.code}`)
  }
  return response
}

function asArray<T>(value: unknown): T[] {
  return Array.isArray(value) ? value as T[] : []
}

function asString(value: unknown): string {
  return typeof value === 'string' ? value : ''
}

function asNumber(value: unknown): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : 0
}

function isSong(value: Song | null): value is Song {
  return value !== null
}

function comparableLyric(text: string): string {
  return text.normalize('NFKC').replace(/[\s\p{P}\p{S}]/gu, '')
}

/** 网易云端点客户端：本 provider 实际用到的 ncm 方法子集 */
export interface NeteaseApi {
  cloudsearch(keyword: string, limit: number, offset: number): Promise<unknown>
  searchArtists(keyword: string, limit: number, offset: number): Promise<unknown>
  searchPlaylists(keyword: string, limit: number, offset: number): Promise<unknown>
  searchHot(): Promise<unknown>
  topSongs(category: number): Promise<unknown>
  lyric(id: SongId): Promise<unknown>
  lyricNew?(id: SongId): Promise<unknown>
  songUrl(id: SongId, level: string, unblock: boolean, signal?: AbortSignal): Promise<unknown>
  songUrlMatch(id: SongId, signal?: AbortSignal): Promise<unknown>
  songUrlOld(id: SongId, bitrate: number, signal?: AbortSignal): Promise<unknown>
  songDetail(ids: SongId[]): Promise<unknown>
  playlistDetail(id: SongId, options?: { refresh?: boolean }): Promise<unknown>
  album(id: SongId): Promise<unknown>
  artistDetail(id: SongId): Promise<unknown>
  artistSongs(id: SongId, limit: number): Promise<unknown>
  artistAlbums(id: SongId, limit: number): Promise<unknown>
}

// ── mapping layer：网易云原始结构 → ZTMusic 中立领域模型 ──

function mapSong(input: unknown): Song | null {
  const song = normalizeSong(input) as (NcmRecord & {
    id?: SongId
    dt?: number
    picUrl?: string
    ar?: unknown
    al?: unknown
  }) | null
  if (!song?.id) return null
  const rawArtists = asArray<NcmRecord>(song.ar)
  const album = asRecord(song.al)
  const artists = rawArtists.map((artist) => ({
    id: artist.id as SongId,
    name: asString(artist.name),
  }))
  const coverUrl = asString(song.picUrl)
  return {
    ...song,
    id: song.id,
    name: asString(song.name),
    providerId: 'netease',
    sourceId: song.id,
    artists,
    album: {
      id: album.id as SongId,
      name: asString(album.name),
      coverUrl: coverUrl || asString(album.picUrl),
    },
    durationMs: typeof song.dt === 'number' ? song.dt : 0,
    coverUrl,
    // 兼容字段：播放器/UI 过渡期仍在读 ar/al/dt/picUrl
    ar: asArray<LegacyArtistRef>(song.ar),
    al: (song.al ?? {}) as LegacyAlbumRef,
    dt: typeof song.dt === 'number' ? song.dt : 0,
    picUrl: coverUrl,
  }
}

function mapArtist(input: unknown): ProviderArtist | null {
  const artist = asRecord(input)
  if (!artist.id) return null
  const imageUrl = asString(artist.picUrl) || asString(artist.cover) || asString(artist.avatar)
    || asString(artist.img1v1Url) || asString(artist.img1Url)
  return {
    providerId: 'netease',
    sourceId: artist.id as SongId,
    id: artist.id as SongId,
    name: asString(artist.name),
    imageUrl,
    trackCount: asNumber(artist.musicSize),
    albumCount: asNumber(artist.albumSize),
    picUrl: imageUrl,
    musicSize: asNumber(artist.musicSize),
    albumSize: asNumber(artist.albumSize),
  }
}

function mapPlaylist(input: unknown): ProviderPlaylist | null {
  const playlist = asRecord(input)
  if (!playlist.id) return null
  const coverUrl = asString(playlist.coverImgUrl) || asString(playlist.picUrl)
  const creatorName = asString(asRecord(playlist.creator).nickname) || asString(playlist.creatorName)
  return {
    providerId: 'netease',
    sourceId: playlist.id as SongId,
    id: playlist.id as SongId,
    name: asString(playlist.name),
    coverUrl,
    trackCount: asNumber(playlist.trackCount),
    creatorName,
    picUrl: coverUrl,
    creator: creatorName,
  }
}

function mapAlbum(input: unknown): ProviderAlbum | null {
  const album = asRecord(input)
  if (!album.id) return null
  const coverUrl = asString(album.picUrl) || asString(album.blurPicUrl) || asString(album.coverImgUrl)
  return {
    ...album,
    providerId: 'netease',
    sourceId: album.id as SongId,
    id: album.id as SongId,
    name: asString(album.name),
    coverUrl,
    picUrl: coverUrl,
  }
}

export function createNeteaseProvider(api: NeteaseApi = ncm as NeteaseApi): MusicProvider {
  return defineMusicProvider({
    id: 'netease',
    name: '网易云音乐',

    async search(query: string, { songLimit = 30, artistLimit = 16, playlistLimit = 16, offset = 0 } = {}): Promise<SearchResult> {
      const keyword = String(query || '').trim()
      if (!keyword) return { songs: [], artists: [], playlists: [] }
      const [songRes, artistRes, playlistRes] = await Promise.all([
        api.cloudsearch(keyword, songLimit, offset).catch(() => ({})),
        api.searchArtists(keyword, artistLimit, offset).catch(() => ({})),
        api.searchPlaylists(keyword, playlistLimit, offset).catch(() => ({})),
      ])
      return {
        songs: asArray<unknown>(asRecord(asRecord(songRes).result).songs).map(mapSong).filter(isSong),
        artists: asArray<unknown>(asRecord(asRecord(artistRes).result).artists).map(mapArtist).filter((a): a is ProviderArtist => a !== null),
        playlists: asArray<unknown>(asRecord(asRecord(playlistRes).result).playlists).map(mapPlaylist).filter((p): p is ProviderPlaylist => p !== null),
      }
    },

    async getHotSearch(): Promise<HotSearchItem[]> {
      const response = checkedResponse(await api.searchHot())
      const items = asArray<NcmRecord>(asRecord(response.result).hots || response.data)
      return items.map((item) => ({
        keyword: asString(item.searchWord) || asString(item.first),
        score: asNumber(item.score),
      })).filter((item) => item.keyword)
    },

    async getTopSongs(limit = 12): Promise<Song[]> {
      const response = checkedResponse(await api.topSongs(0))
      return asArray<unknown>(response.data).slice(0, limit).map(mapSong).filter(isSong)
    },

    async getLyrics(id: SongId): Promise<LyricLine[]> {
      let parsed: ReturnType<typeof parseLyricResponse> | undefined
      if (api.lyricNew) {
        try {
          const candidate = parseLyricResponse(checkedResponse(await api.lyricNew(id)))
          if (candidate.lines.length || candidate.yrcLines.some(line => line.text)) parsed = candidate
        } catch { /* 普通歌词接口仍可用 */ }
      }
      parsed ??= parseLyricResponse(checkedResponse(await api.lyric(id)))
      const lines: LyricLine[] = parsed.lines.map(line => ({
        time: line.time,
        text: line.content?.trim() || line.translation?.trim() || line.roman?.trim() || '',
        translation: line.translation?.trim() || '',
      })).filter((line: LyricLine) => line.text)
      if (!lines.length) return parsed.yrcLines.filter(line => line.text && line.words?.length).map(line => ({ time: line.time, text: line.text, translation: '', words: line.words }))
      for (const wordLine of parsed.yrcLines) {
        if (!wordLine.words?.length) continue
        const comparable = comparableLyric(wordLine.text)
        if (!comparable) continue
        const match = lines.filter(line => !line.words && Math.abs(line.time - wordLine.time) <= 2 && comparableLyric(line.text) === comparable)
          .sort((a, b) => Math.abs(a.time - wordLine.time) - Math.abs(b.time - wordLine.time))[0]
        if (match) { match.words = wordLine.words; match.time = wordLine.time }
      }
      return lines.sort((a, b) => a.time - b.time)
    },

    async getStream(id: SongId, { level = 'standard', unblock = false, signal } = {}): Promise<PlayStream> {
      const response = checkedResponse(await api.songUrl(id, level, unblock, signal))
      const item = asRecord(asArray<unknown>(response.data)[0])
      const code = typeof item.code === 'number' ? item.code
        : typeof response.code === 'number' ? response.code
        : undefined
      const attenuation = !unblock ? neteaseAttenuationDb(item.gain, item.peak, Boolean(item.freeTrialInfo)) : null
      return {
        url: asString(item.url),
        ...(attenuation !== null && item.url ? { loudnessAttenuationDb: attenuation } : {}),
        code,
        message: asString(item.message) || asString(response.message) || asString(response.msg),
        isTrial: Boolean(item.freeTrialInfo),
        // 用服务端返回的实际档位，不是请求的档位：非 VIP 请求 lossless 不会失败，
        // 而是静默降级成 exhigh（data[0].level 里如实标注）。填请求值会让上层以为
        // 拿到了无损，进而触发一次实际不存在的「音质升级」。
        level: asString(item.level) || level,
        source: unblock ? 'official-unblock' : 'official',
        cacheable: !item.freeTrialInfo,
      }
    },

    async getMatchedStream(id: SongId, signal?: AbortSignal): Promise<PlayStream> {
      const response = checkedResponse(await api.songUrlMatch(id, signal))
      const data = response.data
      const firstUrl = asString(asRecord(asArray<unknown>(data)[0]).url)
      const objectUrl = asString(asRecord(data).url)
      return { url: firstUrl || objectUrl || asString(response.url), source: 'match', cacheable: true }
    },

    async getLegacyStream(id: SongId, bitrate = 320000, signal?: AbortSignal): Promise<PlayStream> {
      const response = checkedResponse(await api.songUrlOld(id, bitrate, signal))
      return { url: asString(asRecord(asArray<unknown>(response.data)[0]).url), source: 'old-api', cacheable: false }
    },

    async getTracks(ids: SongId[]): Promise<Song[]> {
      const response = checkedResponse(await api.songDetail(ids))
      if (!Array.isArray(response.songs)) throw new Error('Netease song detail response is missing songs')
      return asArray<unknown>(response.songs).map(mapSong).filter(isSong)
    },

    async getPlaylist(id: SongId, options?: { refresh?: boolean }): Promise<PlaylistDetail | null> {
      const response = checkedResponse(await api.playlistDetail(id, options))
      const playlist = asRecord(response.playlist)
      if (!playlist.id) return null
      const coverUrl = asString(playlist.coverImgUrl) || asString(playlist.picUrl)
      return {
        ...playlist,
        providerId: 'netease',
        sourceId: (playlist.id ?? id) as SongId,
        id: playlist.id as SongId,
        name: asString(playlist.name),
        coverUrl,
        coverImgUrl: coverUrl,
        picUrl: coverUrl,
        tracks: asArray<unknown>(playlist.tracks).map(mapSong).filter(isSong),
      }
    },

    async getAlbum(id: SongId): Promise<AlbumDetail> {
      const response = checkedResponse(await api.album(id))
      const album = mapAlbum(response.album || { id })
      const songs = asArray<unknown>(response.songs || asRecord(response.album).songs)
      return { album, songs: songs.map(mapSong).filter(isSong) }
    },

    async getArtist(id: SongId, onProgress?: (partial: Partial<ArtistDetail>) => void): Promise<ArtistDetail> {
      function artistFrom(detailRes: unknown, albumsRes: unknown): ArtistDetail['artist'] {
        const detail = asRecord(detailRes)
        const detailData = asRecord(detail.data)
        const raw = asRecord(detailData.artist || detail.artist || asRecord(albumsRes).artist)
        const mapped = mapArtist({ ...raw, id: raw.id || id, name: raw.name || '未知歌手' })
        if (!mapped) throw new Error('Netease artist mapping produced no result')
        const identify = asRecord(detailData.identify)
        const artistUser = asRecord(detailData.user)
        const identities = asArray<string>(raw.identities)
        return { ...mapped, cover: asString(raw.cover) || asString(raw.picUrl), avatar: asString(raw.avatar) || asString(raw.img1v1Url) || asString(raw.picUrl),
          alias: asArray<unknown>(raw.alias || raw.transNames), identities: identities.length ? identities : typeof identify.imageDesc === 'string' ? identify.imageDesc.split('、') : [],
          briefDesc: asString(raw.briefDesc), followed: Boolean(raw.followed || artistUser.followed), accountUserId: artistUser.userId as SongId | undefined, identityLabel: asString(identify.imageDesc) }
      }
      const detailPromise = api.artistDetail(id).catch(() => null).then(detail => {
        const record = asRecord(detail)
        if (asRecord(record.data).artist || record.artist) onProgress?.({ artist: artistFrom(detail, null) })
        return detail
      })
      const songsPromise = api.artistSongs(id, 50).catch(() => ({ songs: [] })).then(response => {
        const data = asRecord(response)
        const songs = asArray<unknown>(data.songs || asRecord(data.data).songs).map(mapSong).filter(isSong)
        onProgress?.({ songs })
        return songs
      })
      const albumsPromise = api.artistAlbums(id, 30).catch(() => ({ hotAlbums: [] })).then(response => {
        const data = asRecord(response)
        const albums = asArray<unknown>(data.hotAlbums || asRecord(data.album).albums).map(mapAlbum).filter((a): a is ProviderAlbum => a !== null)
        onProgress?.({ albums })
        return { response, albums }
      })
      const [detail, songs, { response, albums }] = await Promise.all([detailPromise, songsPromise, albumsPromise])
      return { artist: artistFrom(detail, response), songs, albums }
    },
  } satisfies Omit<MusicProvider, 'capabilities'>)
}
