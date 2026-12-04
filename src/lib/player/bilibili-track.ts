import type { CompactTrackInput } from './queue.ts'

export function biliTrack(item: { bvid: string; title: string; uploader: string; duration: string | number; cover?: string }): CompactTrackInput | null {
  if (!/^BV[0-9A-Za-z]{10}$/.test(item.bvid)) return null
  const seconds = typeof item.duration === 'number' ? item.duration : String(item.duration).split(':').reduce((total, part) => total * 60 + (Number(part) || 0), 0)
  const cover = /^(https?:)?\/\/(i[012]\.hdslb\.com)\//.test(item.cover || '') ? (item.cover || '').replace(/^\/\//, 'https://').replace(/^http:/, 'https:') : ''
  return { id: item.bvid, source: 'bilibili', name: String(item.title || '').replace(/<[^>]*>/g, ''), ar: [{ id: '', name: item.uploader || '' }], al: { name: 'B 站', picUrl: cover }, dt: Number.isFinite(seconds) ? Math.max(0, seconds) * 1000 : 0 }
}

const BVID = /^BV[0-9A-Za-z]{10}$/
const BILIBILI_LINK = /^(?:https?:\/\/)?(?:www\.|m\.)?bilibili\.com\/video\/(BV[0-9A-Za-z]{10})/

/**
 * 直接导入：BV 号或 B 站视频链接，只取标识。
 * 拿不到真实元数据时由调用方用 BV 号兜底，不编造标题/歌手。
 */
export function bilibiliInput(text: string): { bvid: string } | null {
  const value = String(text || '').trim()
  const fromLink = BILIBILI_LINK.exec(value)?.[1]
  const bvid = fromLink ?? (BVID.test(value) ? value : '')
  return bvid ? { bvid } : null
}
