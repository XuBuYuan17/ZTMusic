/**
 * 歌词匹配的纯函数层：标题清洗、元数据提取、相似度与置信度判定。
 * 算法思路移植自 Jmiao11/bili-music 的 matching.rs（MIT）与 cwuom/NeriPlayer 的时长容差规则，
 * 实现是重写的 TS 版本，没有复制 GPL 代码。
 */

import { parseLRC } from '../../utils/lyrics.ts'
import type { DisplayLyricLine } from './lyrics-types.ts'

export interface LyricMeta {
  title: string
  artists: string[]
  /** 秒 */
  duration: number
  /** live / cover / remix / instrumental / spedup / slowed */
  versions: string[]
  album: string
  instrumental: boolean
  /** 多 P 视频：按分 P 标题识别，AI 字幕只覆盖这一 P，可信 */
  multiPart: boolean
  /** 单 P 里塞了很多首（合集 / 循环歌单 / 串烧）：同视频字幕也难对齐，只认人工字幕 */
  collection: boolean
}

export interface ScoreTarget {
  title: string
  artists: string[]
  duration: number
  versions: string[]
  album?: string
  instrumental: boolean
}

export interface ScoreInput {
  title: string
  artists: string[]
  duration: number
  album?: string
  instrumental?: boolean
}

/** 只删宣传噪声；版本词必须保留，否则「晴天 Live」会匹配到录音室版 */
const NOISE_WORDS = [
  '4k', '8k', '60fps', '1080p', '2160p', '高清', '超清', '无损', 'hi-res', 'hires', '高音质',
  '完整版', '官方', 'mv', '字幕', '中文cc字幕', '动态歌词', '動態歌詞', '歌词版', '附歌词',
  '收藏级', '珍藏', '神级', '付费', '母带', '中字', '双语', 'lyrics', 'audio', '原画',
]

const VERSION_PATTERNS: Array<[RegExp, string]> = [
  [/现场|現場|演唱会|演唱會|ライブ|(?<![a-z])live(?![a-z])/i, 'live'],
  [/翻唱|翻填|填词|填詞|(?<![a-z])cover(?![a-z])|唱见|歌ってみた/i, 'cover'],
  [/remix|混音|(?<![a-z])dj版/i, 'remix'],
  [/伴奏|纯音乐|純音樂|无人声|無人聲|(?<![a-z])instrumental|off\s*vocal/i, 'instrumental'],
  [/sped\s*up|加速版/i, 'spedup'],
  [/slowed|减速版|減速版/i, 'slowed'],
]

const ARTIST_FIELDS = ['原唱', '歌手', '演唱', '翻唱', '作词', '作曲', '歌曲', '歌名', '曲名', 'BGM']

export const MATCH_HIGH = 0.82
export const MATCH_MEDIUM = 0.55
export const MATCH_HIGH_LEAD = 0.1

export function normalizeText(value: unknown): string {
  return String(value ?? '')
    .normalize('NFKC')
    .toLowerCase()
    .replace(/现场|現場|演唱会|演唱會|ライブ/g, ' live ')
    .replace(/&/g, ' and ')
    .replace(/\b(feat|ft|featuring)\.?/g, ' ')
    .replace(/[()[\]{}【】（）「」]/g, ' ')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim()
    .replace(/\s+/g, ' ')
}

/** 字符 bigram 的 Dice 系数（中文没有分词也能用） */
export function diceSimilarity(left: string, right: string): number {
  const a = normalizeText(left)
  const b = normalizeText(right)
  if (!a || !b) return 0
  if (a === b) return 1
  const grams = (text: string) => {
    const chars = [...text]
    if (chars.length < 2) return new Set(chars)
    const set = new Set<string>()
    for (let i = 0; i < chars.length - 1; i++) set.add(chars[i] + chars[i + 1]!)
    return set
  }
  const l = grams(a)
  const r = grams(b)
  let shared = 0
  for (const gram of l) if (r.has(gram)) shared++
  return (2 * shared) / (l.size + r.size)
}

function titleSimilarity(left: string, right: string): number {
  const a = normalizeText(left)
  const b = normalizeText(right)
  if (!a || !b) return 0
  if (a === b) return 1
  if (a.includes(b) || b.includes(a)) {
    // 包含关系只在两边长度接近时才算强匹配：'不存在的视频' vs '不存在的' 不该因此拿高分
    const ratio = Math.min(a.length, b.length) / Math.max(a.length, b.length)
    if (ratio >= 0.6) return 0.9
  }
  return diceSimilarity(a, b)
}

export function detectVersions(text: unknown): string[] {
  const value = String(text ?? '')
  return VERSION_PATTERNS.filter(([pattern]) => pattern.test(value)).map(([, tag]) => tag)
}

function stripNoise(value: string): string {
  let out = value
  for (const word of NOISE_WORDS) {
    out = out.replace(new RegExp(word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'gi'), ' ')
  }
  return out
}

/** 标题清洗：书名号优先 → 去宣传噪声 → 去序号前缀 */
export function cleanTitle(value: unknown): string {
  let text = String(value ?? '').normalize('NFKC')
  const quoted = text.match(/《(.+?)》/)
  if (quoted?.[1]) text = quoted[1]
  text = text.replace(/【[^】]*】|\[[^\]]*\]/g, ' ')
  text = stripNoise(text)
  // 序号前缀：01. / 1、 / 第三首 / P3 / #3
  text = text.replace(/^\s*(?:\d+\s*[.、)\-]|第\s*[一二三四五六七八九十百千\d]+\s*[首曲集话話][\s.、:：-]*|[Pp#]\s*\d+[\s.、:：-]*)/, '')
  return text.replace(/[\s_|/\\]+/g, ' ').replace(/^[\s\-–—·:：]+|[\s\-–—·:：]+$/g, '').trim()
}

/** 标题里带上了歌手名（'周杰伦-晴天'）时去掉那一段，剩下的才是歌名 */
function stripArtistSegment(title: string, artists: string[]): string {
  if (!artists.length || !/[-—|｜/]/.test(title)) return title
  const parts = title.split(/s*[-—|｜/]s*/).map(part => part.trim()).filter(Boolean)
  if (parts.length < 2) return title
  const keep = parts.filter(part => !artists.some(artist => {
    const a = normalizeText(part)
    const b = normalizeText(artist)
    return a && b && (a === b || a.includes(b) || b.includes(a))
  }))
  return keep.length && keep.length < parts.length ? keep.join(' ') : title
}

/** 简介里的「原唱：xxx」这类字段；UP 主名字不能当歌手 */
export function artistsFromDesc(desc: unknown): string[] {
  const lines = String(desc ?? '').split(/[\n\r;；]+/)
  const found: string[] = []
  for (const line of lines) {
    const match = line.match(/^\s*([^\s:：]{1,6})\s*[:：]\s*(.+)$/)
    if (!match) continue
    const field = match[1]!.replace(/\s/g, '')
    if (!ARTIST_FIELDS.includes(field)) continue
    if (field === '作词' || field === '作曲') continue
    const value = match[2]!.split(/[|/、,，]/)[0]!.trim()
    if (value && value.length <= 60 && !found.includes(value)) found.push(value)
  }
  return found
}

const COLLECTION_RE = /合集|collection|playlist|歌单|歌單|精选|精選|串烧|串燒|medley|连播|連續播放/i

export function extractBilibiliMeta(input: {
  title?: unknown
  part?: unknown
  desc?: unknown
  duration?: number
  pages?: number
  bgm?: unknown
}): LyricMeta {
  const title = String(input.title ?? '')
  const part = String(input.part ?? '')
  const desc = String(input.desc ?? '')
  const pages = Number(input.pages) || 1
  const versions = detectVersions(`${title} ${part}`)
  // 多 P 只认分 P 标题：整段 BGM 标签描述不了具体这一 P
  const base = pages > 1 ? (part || title) : (String(input.bgm ?? '') || title)
  const artists = artistsFromDesc(`${desc}\n${title}`)
  return {
    title: cleanTitle(stripArtistSegment(base, artists)),
    artists,
    duration: Number(input.duration) || 0,
    versions,
    album: '',
    instrumental: versions.includes('instrumental'),
    multiPart: pages > 1,
    // 循环歌单 / 合集这种单 P 多曲视频，自动字幕是按整段转写的，别当歌词用
    collection: COLLECTION_RE.test(title),
  }
}

export function extractSongMeta(input: { name?: unknown; artists?: string[]; durationMs?: number; album?: unknown }): LyricMeta {
  const title = cleanTitle(input.name)
  return {
    title,
    artists: (input.artists ?? []).map(name => String(name ?? '').trim()).filter(Boolean),
    duration: (Number(input.durationMs) || 0) / 1000,
    versions: detectVersions(String(input.name ?? '')),
    album: String(input.album ?? ''),
    instrumental: detectVersions(String(input.name ?? '')).includes('instrumental'),
    multiPart: false,
    collection: false,
  }
}

function durationScore(target: number, candidate: number): number | null {
  if (!(target > 0) || !(candidate > 0)) return null
  const tolerance = Math.min(15, Math.max(7, target * 0.06))
  const delta = Math.abs(target - candidate)
  if (delta <= tolerance) return 1
  if (delta <= tolerance * 2.5) return 0.4
  return 0
}

function versionConflict(target: string[], candidate: string[]): boolean {
  const pairs: Array<[string, string]> = [['live', 'live'], ['cover', 'cover'], ['remix', 'remix'], ['spedup', 'spedup'], ['slowed', 'slowed']]
  return pairs.some(([tag]) => target.includes(tag) !== candidate.includes(tag))
}

export interface ScoredCandidate {
  score: number
  rejected: boolean
}

/**
 * 五维加权：歌名 35 / 歌手 25 / 时长 20 / 版本 15 / 专辑 5。
 * 缺失字段不算匹配也不扣分 —— 按已覆盖权重归一化。
 */
export function scoreCandidate(target: ScoreTarget, candidate: ScoreInput): ScoredCandidate {
  const candidateVersions = detectVersions(candidate.title)
  const candidateInstrumental = Boolean(candidate.instrumental) || candidateVersions.includes('instrumental')
  if (candidateInstrumental !== target.instrumental) return { score: 0, rejected: true }

  const artistValues = candidate.artists.filter(Boolean)
  const artistScore = target.artists.length && artistValues.length
    ? Math.max(...target.artists.flatMap(want => artistValues.map(have => titleSimilarity(want, have))))
    : null

  const durationValue = durationScore(target.duration, candidate.duration)
  const titleValue = titleSimilarity(target.title, candidate.title)
  const dims: Array<{ weight: number; value: number | null }> = [
    { weight: 0.35, value: titleValue },
    { weight: 0.25, value: artistScore },
    { weight: 0.2, value: durationValue },
    { weight: 0.15, value: versionConflict(target.versions, candidateVersions) ? 0 : 1 },
    { weight: 0.05, value: target.album && candidate.album ? (normalizeText(target.album) === normalizeText(candidate.album) ? 1 : 0) : null },
  ]

  const present = dims.filter(dim => dim.value !== null)
  const totalWeight = present.reduce((sum, dim) => sum + dim.weight, 0)
  if (!totalWeight) return { score: 0, rejected: false }
  let raw = present.reduce((sum, dim) => sum + dim.weight * (dim.value as number), 0) / totalWeight
  // 只有歌名一条线索（既没歌手也没时长）不足以高置信：压低到候选档
  if (artistScore === null && durationValue === null) raw *= 0.6
  // 不知道歌手时，歌名必须是同一首（而不是「包含关系」）才允许自动采用，否则只进候选
  if (artistScore === null && titleValue < 0.999) raw = Math.min(raw, MATCH_MEDIUM - 0.01)
  const conflict = versionConflict(target.versions, candidateVersions)
  return { score: conflict ? raw * 0.7 : raw, rejected: false }
}

/** LRC 优先；没有时间轴的 TXT 只能估算（播放器要时间轴才能滚动/点击） */
export function parseImportedLyrics(text: string): DisplayLyricLine[] {
  const timed = parseLRC(text)
  if (timed.length) return timed.map(line => ({ time: line.time, text: line.content, translation: '' }))
  // ponytail: TXT 按固定 3.5 秒/行估算，上限是时间轴不准；要真对齐得用户自己打轴或给 LRC
  return text.split(/\r?\n/).map(line => line.trim()).filter(Boolean)
    .map((line, index) => ({ time: index * 3.5, text: line, translation: '' }))
}

export interface LyricSourcePolicy {
  /** 翻唱 / Live / Remix：原曲歌词不一定是这一版，先看同视频字幕 */
  ownVersionFirst: boolean
  /** AI 字幕是语音转写：只在「这一版本来就没有现成歌词」时才用 */
  allowAiSubtitle: boolean
  /** 单 P 多曲（合集 / 循环歌单）：只认人工字幕 */
  humanSubtitleOnly: boolean
}

export function lyricSourcePolicy(meta: LyricMeta): LyricSourcePolicy {
  const ownVersionFirst = meta.versions.some(tag => ['cover', 'live', 'remix', 'spedup', 'slowed'].includes(tag))
  return { ownVersionFirst, allowAiSubtitle: ownVersionFirst || meta.multiPart, humanSubtitleOnly: meta.collection }
}

export type MatchGrade = 'high' | 'medium' | 'low'

export function judgeConfidence(best: number, second = 0): MatchGrade {
  if (best >= MATCH_HIGH && best - second >= MATCH_HIGH_LEAD) return 'high'
  if (best >= MATCH_MEDIUM) return 'medium'
  return 'low'
}
