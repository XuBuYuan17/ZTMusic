import { dbCache } from '../../db/cache.ts'
import { dbSettings } from '../../db/settings.ts'
import { debugLog } from '../../utils/error.ts'
import {
  MATCH_HIGH, MATCH_HIGH_LEAD, extractBilibiliMeta, extractSongMeta, lyricSourcePolicy, normalizeText, parseImportedLyrics, type LyricMeta,
} from './lyrics-match.ts'
import { bilibiliDetail, bilibiliSubtitleCandidates, isBvid, type BiliDetail } from './bilibili-cc.ts'
import { loadNeteaseLyrics, searchNeteaseLyrics } from './netease-match.ts'
import { searchLrclib } from './lrclib.ts'
import type { DisplayLyricLine, LyricCandidate, LyricSourceId, LyricTrack, LyricsResult } from './lyrics-types.ts'

/**
 * 歌词解析：播放音源与歌词来源解耦。
 * 顺序 = 手动绑定 → 自动缓存 → 元数据 → 网易云 → LRCLIB → 同视频字幕。
 * 翻唱/Live/多 P/合集跳过「原曲匹配优先」，改走同视频字幕。
 */
const AUTO_TTL = 30 * 24 * 60 * 60 * 1000
const NEGATIVE_TTL = 6 * 60 * 60 * 1000
const DETAIL_TTL = 6 * 60 * 60 * 1000
const MANUAL_PREFIX = 'lyric:manual:'
const OFFSET_PREFIX = 'lyric:offset:'
const AUTO_PREFIX = 'lyric:auto:'

interface ManualBinding {
  source: LyricSourceId
  key: string
  title: string
  artist: string
  duration: number
  lines: DisplayLyricLine[]
  at: number
}

interface CachedResult {
  lines: DisplayLyricLine[]
  source: LyricSourceId | null
  confidence: number
  instrumental: boolean
}

const inflight = new Map<string, Promise<LyricsResult>>()

export function lyricTrackKey(track: LyricTrack): string {
  const source = track.source === 'bilibili' ? 'bilibili' : track.source === 'local' ? 'local' : track.source === 'webdav' ? 'webdav' : 'netease'
  return `${source}:${String(track.id)}`
}

function notifyLyricsChanged(track: LyricTrack): void {
  if (typeof window !== 'undefined') window.dispatchEvent(new CustomEvent('ztmusic:lyrics-changed', { detail: lyricTrackKey(track) }))
}

function parseArtists(artist: string): string[] {
  return String(artist ?? '').split(/\s*[/、,&]\s*/).map(name => name.trim()).filter(Boolean)
}

/** B 站详情（含 BGM 标签、分 P）走 dbCache，6 小时内不重复请求 */
async function bilibiliMeta(track: LyricTrack): Promise<{ meta: LyricMeta; cid: number }> {
  const bvid = String(track.id)
  const cacheKey = `lyric:detail:${bvid}`
  const fallback = extractSongMeta({ name: track.title, artists: parseArtists(track.artist), durationMs: track.durationMs })
  if (!isBvid(bvid)) return { cid: 0, meta: fallback }
  try {
    const stored = await dbCache.apiGet(cacheKey) as BiliDetail | null
    const detail = stored ?? await bilibiliDetail(bvid)
    if (!stored) await dbCache.apiSet(cacheKey, detail, DETAIL_TTL)
    const meta = extractBilibiliMeta({
      title: detail.title,
      part: detail.part,
      desc: detail.desc,
      duration: detail.duration || track.durationMs / 1000,
      pages: detail.pages,
      bgm: detail.bgm,
    })
    return { cid: Number(detail.cid) || 0, meta }
  } catch (error) {
    debugLog('lyrics', 'bili-detail-failed', { bvid, message: error instanceof Error ? error.message : String(error) })
    return { cid: 0, meta: fallback }
  }
}

async function trackMeta(track: LyricTrack): Promise<{ meta: LyricMeta; cid: number }> {
  if (track.source === 'bilibili') return bilibiliMeta(track)
  return { cid: 0, meta: extractSongMeta({ name: track.title, artists: parseArtists(track.artist), durationMs: track.durationMs }) }
}

async function candidateLines(candidate: LyricCandidate): Promise<DisplayLyricLine[]> {
  if (candidate.lines.length) return candidate.lines
  if (!candidate.fetchLines) return []
  try {
    return await candidate.fetchLines()
  } catch (error) {
    debugLog('lyrics', 'candidate-lines-failed', { source: candidate.source, key: candidate.key, message: error instanceof Error ? error.message : String(error) })
    return []
  }
}

function toResult(candidate: LyricCandidate, lines: DisplayLyricLine[], manual: boolean): LyricsResult {
  return { lines, source: candidate.source, confidence: candidate.confidence, manual, instrumental: false }
}

/**
 * 「高置信」要求领先对手；对手只算不同的歌（同名同歌手的重复结果不能互相压低）。
 * 目标没有歌手信息时，同名候选分不出原唱与翻唱，退回搜索相关度最高的那一条。
 */
function bestFrom(list: LyricCandidate[], meta: LyricMeta): LyricCandidate | null {
  const sorted = [...list].sort((a, b) => b.confidence - a.confidence)
  const best = sorted[0]
  if (!best || best.confidence < MATCH_HIGH) return null
  const key = (item: LyricCandidate) => `${normalizeText(item.title)}|${normalizeText(item.artist)}`
  const bestKey = key(best)
  const rivals = sorted.filter(item => key(item) !== bestKey)
  const close = rivals.filter(item => best.confidence - item.confidence < MATCH_HIGH_LEAD)
  if (!close.length) return best
  const sameTitle = close.every(item => normalizeText(item.title) === normalizeText(best.title))
  return !meta.artists.length && sameTitle ? best : null
}

async function resolveFresh(track: LyricTrack, signal?: AbortSignal): Promise<LyricsResult> {
  const EMPTY: LyricsResult = { lines: [], source: null, confidence: 0, manual: false, instrumental: false }

  // 本地文件只恢复已导入的手动歌词，不把文件 ID 发送给在线服务。
  if (track.source === 'local' || track.source === 'webdav') return EMPTY
  // 网易云原始歌词优先；缺失时才尝试高置信 LRCLIB 候选。
  if (track.source !== 'bilibili') {
    const lines = await loadNeteaseLyrics(track.id)
    if (lines.length) return { lines, source: 'netease', confidence: 1, manual: false, instrumental: false }
    signal?.throwIfAborted()
    const { meta } = await trackMeta(track)
    if (meta.instrumental) return { ...EMPTY, instrumental: true }
    const candidate = bestFrom(await searchLrclib(meta, undefined, signal), meta)
    if (!candidate) return EMPTY
    const matched = await candidateLines(candidate)
    return matched.length ? toResult(candidate, matched, false) : EMPTY
  }

  const { meta, cid } = await trackMeta(track)
  if (meta.instrumental) return { ...EMPTY, instrumental: true }

  const bvid = String(track.id)
  let subtitles: LyricCandidate[] | null = null
  const loadSubtitles = async () => {
    if (!subtitles) {
      subtitles = cid > 0
        ? await bilibiliSubtitleCandidates(bvid, cid).catch(error => {
          debugLog('lyrics', 'bili-subtitle-failed', { bvid, message: error instanceof Error ? error.message : String(error) })
          return [] as LyricCandidate[]
        })
        : []
    }
    return subtitles
  }

  // 翻唱 / Live / 变速先看同视频字幕；AI 字幕只在没有现成歌词可匹配时才用
  const policy = lyricSourcePolicy(meta)
  if (policy.ownVersionFirst) {
    const list = await loadSubtitles()
    const human = list.find(item => item.source === 'bili-cc')
    if (human) return toResult(human, human.lines, false)
  }
  // 单 P 多曲（合集 / 循环歌单）：自动字幕按整段转写，只认人工字幕
  if (policy.humanSubtitleOnly) {
    const human = (await loadSubtitles()).find(item => item.source === 'bili-cc')
    return human ? toResult(human, human.lines, false) : EMPTY
  }

  const matches: LyricCandidate[] = []
  try {
    matches.push(...await searchNeteaseLyrics(meta))
  } catch (error) {
    debugLog('lyrics', 'netease-match-failed', { title: meta.title, message: error instanceof Error ? error.message : String(error) })
  }
  signal?.throwIfAborted()
  try {
    matches.push(...await searchLrclib(meta, undefined, signal))
  } catch (error) {
    debugLog('lyrics', 'lrclib-failed', { title: meta.title, message: error instanceof Error ? error.message : String(error) })
  }
  signal?.throwIfAborted()

  const matched = bestFrom(matches, meta)
  if (matched) {
    const lines = await candidateLines(matched)
    if (lines.length) return toResult(matched, lines, false)
  }

  const list = await loadSubtitles()
  const human = list.find(item => item.source === 'bili-cc')
  if (human) return toResult(human, human.lines, false)
  const ai = policy.allowAiSubtitle ? list.find(item => item.source === 'bili-ai') : undefined
  return ai ? toResult(ai, ai.lines, false) : EMPTY
}

export async function resolveLyrics(track: LyricTrack, options: { force?: boolean; signal?: AbortSignal } = {}): Promise<LyricsResult> {
  const key = lyricTrackKey(track)
  if (!track.id) return { lines: [], source: null, confidence: 0, manual: false, instrumental: false }
  options.signal?.throwIfAborted()

  if (!options.force) {
    const manual = await dbSettings.getJson<ManualBinding>(MANUAL_PREFIX + key)
    if (manual?.lines?.length) {
      return { lines: manual.lines, source: manual.source, confidence: 1, manual: true, instrumental: false }
    }
    const cached = await dbCache.apiGet(AUTO_PREFIX + key) as CachedResult | null
    if (cached && Array.isArray(cached.lines)) {
      return { lines: cached.lines, source: cached.source ?? null, confidence: Number(cached.confidence) || 0, manual: false, instrumental: Boolean(cached.instrumental) }
    }
    const active = inflight.get(key)
    if (active) {
      const result = await active
      options.signal?.throwIfAborted()
      return result
    }
  }

  // The shared request outlives any individual UI consumer's AbortSignal.
  const request: Promise<LyricsResult> = resolveFresh(track)
    .then(async (result) => {
      if (inflight.get(key) !== request) return result
      // 网络异常不会走到这里（抛出），所以能落到这的一定是「确定结果」
      const payload: CachedResult = { lines: result.lines, source: result.source, confidence: result.confidence, instrumental: result.instrumental }
      const ttl = result.lines.length ? AUTO_TTL : NEGATIVE_TTL
      await dbCache.apiSet(AUTO_PREFIX + key, payload, ttl)
      return result
    })
    .finally(() => { if (inflight.get(key) === request) inflight.delete(key) })

  inflight.set(key, request)
  const result = await request
  options.signal?.throwIfAborted()
  return result
}

export async function getLyricOffset(track: LyricTrack): Promise<number> {
  const raw = await dbSettings.get(OFFSET_PREFIX + lyricTrackKey(track), '0')
  const value = Number(raw)
  return Number.isFinite(value) ? value : 0
}

export async function setLyricOffset(track: LyricTrack, seconds: number): Promise<void> {
  const key = OFFSET_PREFIX + lyricTrackKey(track)
  const value = Math.max(-30, Math.min(30, Math.round(seconds * 10) / 10))
  if (!value) await dbSettings.remove(key)
  else await dbSettings.set(key, String(value))
  notifyLyricsChanged(track)
}

export async function adoptLyrics(track: LyricTrack, candidate: LyricCandidate): Promise<LyricsResult> {
  const lines = await candidateLines(candidate)
  if (!lines.length) throw new Error('该候选没有可用歌词')
  const binding: ManualBinding = {
    source: candidate.source,
    key: candidate.key,
    title: candidate.title,
    artist: candidate.artist,
    duration: candidate.duration,
    lines,
    at: Date.now(),
  }
  inflight.delete(lyricTrackKey(track))
  await dbSettings.setJson(MANUAL_PREFIX + lyricTrackKey(track), binding)
  notifyLyricsChanged(track)
  return { lines, source: candidate.source, confidence: 1, manual: true, instrumental: false }
}

/** 手动结果优先级最高，所以「恢复自动匹配」只清手动绑定和自动缓存，不动偏移 */
export async function resetLyrics(track: LyricTrack): Promise<void> {
  const key = lyricTrackKey(track)
  inflight.delete(key)
  await dbSettings.remove(MANUAL_PREFIX + key)
  await dbCache.apiSet(AUTO_PREFIX + key, { lines: [], source: null, confidence: 0, instrumental: false }, 1)
  notifyLyricsChanged(track)
}

export { parseImportedLyrics }

export async function importLyricsFile(track: LyricTrack, text: string): Promise<LyricsResult> {
  const lines = parseImportedLyrics(text)
  if (!lines.length) throw new Error('歌词文件里没有可用内容')
  const binding: ManualBinding = { source: 'local', key: 'import', title: track.title, artist: track.artist, duration: track.durationMs / 1000, lines, at: Date.now() }
  inflight.delete(lyricTrackKey(track))
  await dbSettings.setJson(MANUAL_PREFIX + lyricTrackKey(track), binding)
  notifyLyricsChanged(track)
  return { lines, source: 'local', confidence: 1, manual: true, instrumental: false }
}

async function cachedDetailMeta(track: LyricTrack): Promise<LyricMeta> {
  return (await trackMeta(track)).meta
}

export type LyricSourceFilter = 'all' | 'netease' | 'lrclib'

/**
 * 手动匹配面板用：并行搜索、分批回调（慢源不阻塞快的），
 * 结果不写缓存 —— 只有用户确认采用才落库。
 */
export async function searchLyricCandidates(
  track: LyricTrack,
  query: string | undefined,
  filter: LyricSourceFilter,
  onBatch: (batch: LyricCandidate[]) => void,
): Promise<void> {
  const meta = await cachedDetailMeta(track)
  const jobs: Array<Promise<void>> = []
  if (filter !== 'lrclib') {
    jobs.push(searchNeteaseLyrics(meta, query)
      .then(list => { if (list.length) onBatch(list) })
      .catch(error => { debugLog('lyrics', 'panel-netease-failed', { message: error instanceof Error ? error.message : String(error) }) }))
  }
  if (filter !== 'netease') {
    jobs.push(searchLrclib(meta, query)
      .then(list => { if (list.length) onBatch(list) })
      .catch(error => { debugLog('lyrics', 'panel-lrclib-failed', { message: error instanceof Error ? error.message : String(error) }) }))
  }
  await Promise.all(jobs)
}
