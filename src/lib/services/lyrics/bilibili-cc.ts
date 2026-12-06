import { biliCall } from '../../player/bilibili-transport.ts'
import { signWbi, wbiMixin } from '../../player/bilibili-search.ts'
import type { DisplayLyricLine, LyricCandidate } from './lyrics-types.ts'

/**
 * B 站字幕：`x/player/wbi/v2` 需要 WBI 签名 + 登录态，接口本身不带 CORS，
 * 所以签名在前端做（复用搜索那套），请求走自有代理（dev 辅助服务 / Tauri 命令）。
 * 人工字幕与 AI 字幕都当「当前视频」的候选，不参与歌曲关键词匹配。
 */
export interface BiliDetail {
  cid: number
  title: string
  part: string
  desc: string
  /** 秒 */
  duration: number
  pages: number
  /** BGM 标签解析出来的歌名，形如「发现《晴天》」→ 晴天 */
  bgm: string
}

interface SubtitleTrack {
  lan?: string
  lanDoc?: string
  ai?: boolean
  lines?: Array<{ from: number; to: number; content: string }>
}

const BVID_RE = /^BV[0-9A-Za-z]{10}$/
const detailCache = new Map<string, BiliDetail>()
const subtitleCache = new Map<string, { at: number; tracks: SubtitleTrack[] }>()
/** AI 字幕的 auth_key 约 10 分钟失效，缓存不能比它活得久 */
const SUBTITLE_TTL_MS = 8 * 60 * 1000
const NOISE_LINE = /^(?:[♪♫♬🎵🎶\s]*|.*(?:纯音乐|純音樂|instrumental|无歌词|無歌詞|暂无歌词|請開啟字幕|请开启字幕).*)$/i

export function isBvid(value: unknown): boolean {
  return BVID_RE.test(String(value ?? ''))
}

export async function bilibiliDetail(bvid: string): Promise<BiliDetail> {
  if (!isBvid(bvid)) throw new Error('视频标识无效')
  const cached = detailCache.get(bvid)
  if (cached) return cached
  const detail = await biliCall<BiliDetail>('bili_view_detail', { bvid })
  if (!detail || !Number(detail.cid)) throw new Error('视频信息不完整')
  if (detailCache.size > 40) detailCache.clear()
  detailCache.set(bvid, detail)
  return detail
}

export function clearBilibiliDetailCache(): void {
  detailCache.clear()
  subtitleCache.clear()
}

export function subtitleLines(track: SubtitleTrack): DisplayLyricLine[] {
  const seen = new Set<string>()
  const lines: DisplayLyricLine[] = []
  for (const cue of track.lines ?? []) {
    const text = String(cue.content ?? '').replace(/^[\s♪♫♬🎵🎶]+|[\s♪♫♬🎵🎶]+$/g, '').trim()
    if (!text || NOISE_LINE.test(text)) continue
    const from = Number(cue.from)
    const to = Number(cue.to)
    if (!(from >= 0) || !(to > from)) continue
    const key = `${from.toFixed(2)}|${text}`
    if (seen.has(key)) continue
    seen.add(key)
    lines.push({ time: from, text, translation: '' })
  }
  return lines.sort((a, b) => Number(a.time) - Number(b.time))
}

export async function bilibiliSubtitleCandidates(bvid: string, cid: number): Promise<LyricCandidate[]> {
  if (!isBvid(bvid) || !(cid > 0)) return []
  const cacheKey = `${bvid}:${cid}`
  const cached = subtitleCache.get(cacheKey)
  let tracks = cached && Date.now() - cached.at < SUBTITLE_TTL_MS ? cached.tracks : null
  if (!tracks) {
    const keys = await biliCall<{ image: string; sub: string }>('bili_wbi_keys')
    const query = signWbi({ bvid, cid: String(cid) }, wbiMixin(keys.image, keys.sub), Math.floor(Date.now() / 1000))
    tracks = await biliCall<SubtitleTrack[]>('bili_subtitles', { query })
    if (subtitleCache.size > 20) subtitleCache.clear()
    subtitleCache.set(cacheKey, { at: Date.now(), tracks })
  }

  return (tracks ?? [])
    .map((track): LyricCandidate | null => {
      const lines = subtitleLines(track)
      if (lines.length < 4) return null
      return {
        source: track.ai ? 'bili-ai' : 'bili-cc',
        key: String(track.lan ?? ''),
        title: track.lanDoc || track.lan || '视频字幕',
        artist: '',
        duration: 0,
        // 同视频字幕对应的一定是当前播放版本，唯一不可靠的是 AI 识别质量
        confidence: track.ai ? 0.7 : 1,
        lines,
      }
    })
    .filter((item): item is LyricCandidate => item !== null)
}
