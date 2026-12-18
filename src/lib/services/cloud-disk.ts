/**
 * 网易云云盘（/user/cloud）条目 → 列表与播放器用的歌曲形状。
 *
 * 接口在不同版本下返回过两种条目：带 `simpleSong` 完整歌曲对象的，和只有
 * `songName` / `artist` / `album` 平铺字段的。这里统一成一份，缺什么就留空，
 * 不编造标题、歌手和时长。
 */
import type { SongId } from '../types/music.ts'
import { qualityTagFromSong, type AudioQualityTag } from '../utils/audio-quality.ts'

export interface CloudDiskTrack {
  id: SongId
  name: string
  ar: Array<{ id: SongId; name: string }>
  al: { name: string; picUrl?: string }
  /** 毫秒；接口没给就是 0，列表会显示占位 */
  dt: number
  addTime?: number
}

type Loose = Record<string, unknown>

function record(value: unknown): Loose | null {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Loose : null
}

function text(value: unknown): string {
  return typeof value === 'string' ? value : ''
}

export function cloudTracks(payload: unknown): CloudDiskTrack[] {
  const data = record(payload)?.data
  if (!Array.isArray(data)) return []
  const tracks: CloudDiskTrack[] = []
  for (const raw of data) {
    const item = record(raw)
    if (!item) continue
    const simple = record(item.simpleSong)
    const id = simple?.id ?? item.songId
    if (typeof id !== 'number' || !Number.isFinite(id) || id <= 0) continue
    const artists = Array.isArray(simple?.ar)
      ? (simple.ar as Loose[]).map(artist => ({ id: (record(artist)?.id as SongId) ?? '', name: text(record(artist)?.name) }))
      : text(item.artist) ? [{ id: '', name: text(item.artist) }] : []
    const album = record(simple?.al)
    const duration = Number(simple?.dt ?? item.duration ?? 0)
    const addTime = Number(item.addTime ?? 0)
    tracks.push({
      id,
      name: text(simple?.name) || text(item.songName),
      ar: artists,
      al: album ? { name: text(album.name), picUrl: text(album.picUrl) || undefined } : { name: text(item.album) },
      dt: Number.isFinite(duration) ? Math.max(0, duration) : 0,
      addTime: Number.isFinite(addTime) && addTime > 0 ? addTime : undefined,
    })
  }
  return tracks
}

/** 接口说还有下一页就继续翻；缺字段时按「本页不满」判断 */
export function cloudHasMore(payload: unknown, loaded: number, pageSize: number): boolean {
  const body = record(payload)
  if (typeof body?.hasMore === 'boolean') return body.hasMore
  return loaded >= pageSize
}

export interface CloudDiskSummary {
  count: number | null
  usedBytes: number
  totalBytes: number
  latest: { name: string; quality: AudioQualityTag | '' } | null
}

function finiteNonNegative(value: unknown): number {
  const number = Number(value)
  return Number.isFinite(number) && number >= 0 ? number : 0
}

function cloudItemQuality(item: Record<string, unknown>): AudioQualityTag | '' {
  const privateCloud = record(item.privateCloud)
  const fileName = text(privateCloud?.fileName) || text(item.fileName)
  if (/\.flac$/i.test(fileName)) return 'FLAC'
  if (/\.mp3$/i.test(fileName) && finiteNonNegative(privateCloud?.bitrate ?? item.bitrate) >= 320) return 'SQ'
  return qualityTagFromSong(item.simpleSong)
}

/** 资料库云盘卡用的真实容量与最近上传；缺字段保持 null / 0，不造数 */
export function cloudSummary(payload: unknown): CloudDiskSummary {
  const body = record(payload)
  const data = Array.isArray(body?.data) ? body.data : []
  let latest: { name: string; quality: AudioQualityTag | ''; addTime: number } | null = null
  for (const raw of data) {
    const item = record(raw)
    if (!item) continue
    const simple = record(item.simpleSong)
    const name = text(simple?.name) || text(item.songName)
    if (!name) continue
    const addTime = finiteNonNegative(item.addTime)
    if (!latest || addTime > latest.addTime) latest = { name, quality: cloudItemQuality(item), addTime }
  }
  const countValue = body?.count
  const count = countValue === undefined || countValue === null ? null : Math.floor(finiteNonNegative(countValue))
  return {
    count,
    usedBytes: finiteNonNegative(body?.size),
    totalBytes: finiteNonNegative(body?.maxSize),
    latest: latest ? { name: latest.name, quality: latest.quality } : null,
  }
}

export function formatCloudSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B'
  const units = ['B', 'KB', 'MB', 'GB', 'TB']
  let value = bytes
  let unit = 0
  while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit++ }
  const digits = value >= 100 || unit === 0 ? 0 : 1
  return `${value.toFixed(digits).replace(/\.0$/, '')} ${units[unit]}`
}

export function cloudCapacityLabel(usedBytes: number, totalBytes: number): string {
  if (!totalBytes) return ''
  const used = formatCloudSize(usedBytes)
  const total = formatCloudSize(totalBytes)
  const usedUnit = used.split(' ')[1]
  const totalUnit = total.split(' ')[1]
  return usedUnit === totalUnit ? `${used.split(' ')[0]} / ${total}` : `${used} / ${total}`
}
