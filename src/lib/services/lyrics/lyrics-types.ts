import type { SongId } from '../../types/music.ts'

export type LyricSourceId = 'netease' | 'lrclib' | 'bili-cc' | 'bili-ai' | 'local'

/** 渲染契约：三个歌词组件只认这个形状，别改字段名 */
export interface DisplayLyricLine {
  time: unknown
  text: string
  translation: string
  words?: Array<{ time: number; duration: number; text: string }>
}

export interface LyricTrack {
  /** 播放链路给的值：online / bilibili / local / webdav */
  source: string
  id: SongId
  title: string
  artist: string
  durationMs: number
}

export interface LyricCandidate {
  source: LyricSourceId
  /** 来源内的稳定标识：网易云 songId / LRCLIB id / 字幕 lan */
  key: string
  title: string
  artist: string
  /** 秒 */
  duration: number
  /** 0..1 */
  confidence: number
  instrumental?: boolean
  hasWordSync?: boolean
  /** 已取到的歌词；为空时用 fetchLines 按需拉取（避免候选列表一次请求几十首） */
  lines: DisplayLyricLine[]
  fetchLines?: () => Promise<DisplayLyricLine[]>
}

export interface LyricsResult {
  lines: DisplayLyricLine[]
  source: LyricSourceId | null
  confidence: number
  manual: boolean
  instrumental: boolean
}

export const LYRIC_SOURCE_LABELS: Record<LyricSourceId, string> = {
  netease: '网易云音乐',
  lrclib: 'LRCLIB',
  'bili-cc': 'Bilibili 人工字幕',
  'bili-ai': 'Bilibili AI 字幕',
  local: '本地歌词',
}

export const EMPTY_RESULT: LyricsResult = { lines: [], source: null, confidence: 0, manual: false, instrumental: false }
