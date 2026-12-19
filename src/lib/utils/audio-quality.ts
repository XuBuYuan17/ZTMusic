/**
 * 从接口真实字段推断音质标签，拿不到就返回空字符串——不按标题或猜测补标签。
 */

export type AudioQualityTag = 'Hi-Res' | 'FLAC' | 'SQ'

type Loose = Record<string, unknown>

function record(value: unknown): Loose | null {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Loose : null
}

function text(value: unknown): string {
  return typeof value === 'string' ? value : ''
}

function maxBrLevel(input: Loose): string {
  const privilege = record(input.privilege)
  return text(privilege?.maxBrLevel).toLowerCase()
}

/** 网易云歌曲对象（song/detail、cloudsearch、歌单曲目）的 hr / sq / h 字段 */
export function qualityTagFromSong(input: unknown): AudioQualityTag | '' {
  const root = record(input)
  if (!root) return ''
  const song = record(root.song) ?? root
  const level = maxBrLevel(song)
  if (song.hr || level === 'hires') return 'Hi-Res'
  if (song.sq || level === 'lossless') return 'FLAC'
  if (song.h || level === 'exhigh' || level === 'higher') return 'SQ'
  return ''
}

/** 本地文件只有扩展名 / MIME 能作依据：FLAC 明确标出，其余留空 */
export function qualityTagFromLocalFile(fileName = '', mime = ''): AudioQualityTag | '' {
  if (/\.flac$/i.test(fileName) || /^audio\/(x-)?flac$/i.test(mime)) return 'FLAC'
  return ''
}

export function qualityTagForEntry(input: unknown): AudioQualityTag | '' {
  const root = record(input)
  if (!root) return ''
  return qualityTagFromLocalFile(text(root.fileName), text(root.mime)) || qualityTagFromSong(root)
}

/** 播放中实际生效的等级（player._firstUrlLevel）→ 歌词页无框音质微标；未知就留空。 */
export function playbackQualityLabel(level: unknown, track?: { fileName?: unknown; mime?: unknown } | null): string {
  const local = qualityTagFromLocalFile(text(track?.fileName), text(track?.mime))
  if (local) return local
  const value = text(level).toLowerCase()
  if (!value) return ''
  if (value.includes('hires')) return 'Hi-Res'
  if (value.includes('lossless') || value.includes('flac')) return '无损音质'
  if (value.includes('exhigh') || value.includes('320k')) return '极高'
  if (value.includes('higher')) return '较高'
  if (value.includes('standard') || value.includes('128k')) return '标准'
  return ''
}
