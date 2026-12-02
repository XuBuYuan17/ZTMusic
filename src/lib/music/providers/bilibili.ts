/**
 * Bilibili 音源 Provider
 *
 * 通过 Rust 后端的游客取流功能提供 B 站音频资源。
 *
 * 能力：
 * - search: 搜索视频
 * - getStream: 获取音频流（游客取流）
 * - getTracks: 批量获取视频信息
 *
 * 不支持：
 * - 歌词（调用网易云歌词）
 * - 收藏、歌单等账号功能
 */

import { defineMusicProvider } from '../provider.ts'
import { isTauriRuntime } from '../../utils/runtime.ts'
import { debugLog } from '../../utils/logging.ts'
import type {
  Song,
  SearchResult,
  PlayStream,
  StreamOptions,
  SearchOptions,
  SongId,
} from '../../types/music.ts'

// Tauri IPC 类型
interface BilibiliVideoInfo {
  bvid: string
  title: string
  cid: number
  duration: number
}

interface BilibiliPlayurlResult {
  url: string
}

/**
 * 调用 Rust 后端的 bilibili_search
 */
async function invokeSearch(keyword: string): Promise<BilibiliVideoInfo[]> {
  if (!isTauriRuntime()) {
    throw new Error('Bilibili provider only works in Tauri runtime')
  }

  try {
    const { invoke } = await import('@tauri-apps/api/core')
    const result = await invoke<BilibiliVideoInfo[]>('bilibili_search', { keyword })
    return result
  } catch (error) {
    debugLog('bilibili', 'search failed', { error })
    throw error
  }
}

/**
 * 调用 Rust 后端的 bilibili_playurl
 */
async function invokePlayurl(
  bvid: string,
  cid: number,
  quality: string
): Promise<BilibiliPlayurlResult> {
  if (!isTauriRuntime()) {
    throw new Error('Bilibili provider only works in Tauri runtime')
  }

  try {
    const { invoke } = await import('@tauri-apps/api/core')
    const result = await invoke<BilibiliPlayurlResult>('bilibili_playurl', {
      bvid,
      cid,
      quality,
    })
    return result
  } catch (error) {
    debugLog('bilibili', 'playurl failed', { error })
    throw error
  }
}

/**
 * 调用 Rust 后端的 bilibili_video_info
 */
async function invokeVideoInfo(bvid: string): Promise<BilibiliVideoInfo> {
  if (!isTauriRuntime()) {
    throw new Error('Bilibili provider only works in Tauri runtime')
  }

  try {
    const { invoke } = await import('@tauri-apps/api/core')
    const result = await invoke<BilibiliVideoInfo>('bilibili_video_info', { bvid })
    return result
  } catch (error) {
    debugLog('bilibili', 'video_info failed', { error })
    throw error
  }
}

/**
 * 将 B 站视频信息映射为 Song 模型
 */
function mapVideoToSong(video: BilibiliVideoInfo): Song {
  // 从标题中提取歌手信息（如果有）
  // 常见格式："歌名 - 歌手" 或 "【歌手】歌名"
  let songName = video.title
  let artistName = 'Bilibili UP主'

  // 尝试提取 "歌名 - 歌手" 格式
  const dashMatch = video.title.match(/^(.+?)\s*[-—]\s*(.+)$/)
  if (dashMatch && dashMatch[1] && dashMatch[2]) {
    songName = dashMatch[1].trim()
    artistName = dashMatch[2].trim()
  } else {
    // 尝试提取 "【歌手】歌名" 格式
    const bracketMatch = video.title.match(/^【(.+?)】(.+)$/)
    if (bracketMatch && bracketMatch[1] && bracketMatch[2]) {
      artistName = bracketMatch[1].trim()
      songName = bracketMatch[2].trim()
    }
  }

  // 移除常见装饰词
  songName = songName
    .replace(/【.*?】/g, '')
    .replace(/\(.*?\)/g, '')
    .trim()

  return {
    id: video.bvid,
    providerId: 'bilibili',
    sourceId: video.bvid,
    name: songName,
    artists: [
      {
        id: 0,
        name: artistName,
      },
    ],
    album: {
      id: 0,
      name: '',
    },
    durationMs: video.duration * 1000,
    coverUrl: `https://i0.hdslb.com/bfs/archive/${video.bvid}.jpg`, // B 站封面（可能需要调整）

    // 兼容字段
    ar: [{ id: 0, name: artistName }],
    al: { id: 0, name: '' },
    dt: video.duration * 1000,
    picUrl: `https://i0.hdslb.com/bfs/archive/${video.bvid}.jpg`,
  }
}

/**
 * 质量档位映射
 * ZTMusic → Bilibili
 */
function mapQualityLevel(level?: string): string {
  switch (level?.toLowerCase()) {
    case 'exhigh':
    case 'lossless':
    case 'hires':
      return 'highest' // 192k
    case 'higher':
      return 'high' // 132k
    case 'standard':
    default:
      return 'standard' // 64k
  }
}

/**
 * 创建 Bilibili Provider
 */
export function createBilibiliProvider() {
  return defineMusicProvider({
    id: 'bilibili',
    name: '哔哩哔哩',

    /**
     * 搜索视频
     */
    async search(query: string, options?: SearchOptions): Promise<SearchResult> {
      if (!isTauriRuntime()) {
        return { songs: [], playlists: [], artists: [] }
      }

      try {
        const videos = await invokeSearch(query)

        // 限制返回数量
        const limit = options?.songLimit || 10
        const limitedVideos = videos.slice(0, limit)

        const songs = limitedVideos.map(mapVideoToSong)

        debugLog('bilibili', 'search success', {
          query,
          count: songs.length,
        })

        return {
          songs,
          playlists: [],
          artists: [],
        }
      } catch (error) {
        debugLog('bilibili', 'search error', { error })
        return { songs: [], playlists: [], albums: [], artists: [] }
      }
    },

    /**
     * 获取音频流（游客取流）
     */
    async getStream(id: SongId, options?: StreamOptions): Promise<PlayStream> {
      if (!isTauriRuntime()) {
        throw new Error('Bilibili provider only works in Tauri runtime')
      }

      const bvid = String(id)

      try {
        // 1. 获取视频信息（需要 cid）
        const videoInfo = await invokeVideoInfo(bvid)

        // 2. 获取播放 URL
        const quality = mapQualityLevel(options?.level)
        const result = await invokePlayurl(bvid, videoInfo.cid, quality)

        debugLog('bilibili', 'getStream success', {
          bvid,
          quality,
          url: result.url.substring(0, 50),
        })

        return {
          url: result.url,
          level: quality,
        }
      } catch (error) {
        debugLog('bilibili', 'getStream error', { error })
        throw error
      }
    },

    /**
     * 批量获取视频信息
     */
    async getTracks(ids: SongId[]): Promise<Song[]> {
      if (!isTauriRuntime()) {
        return []
      }

      const songs: Song[] = []

      for (const id of ids) {
        try {
          const videoInfo = await invokeVideoInfo(String(id))
          songs.push(mapVideoToSong(videoInfo))
        } catch (error) {
          debugLog('bilibili', 'getTracks error for id', { id, error })
          // 继续处理其他 ID
        }
      }

      return songs
    },

    /**
     * 不支持的能力
     *
     * Bilibili Provider 只提供音源，以下功能由网易云 Provider 提供：
     * - 歌词（getLyrics）
     * - 热搜（getHotSearch）
     * - 推荐（getTopSongs）
     * - 歌单、专辑、歌手详情
     */
  })
}
