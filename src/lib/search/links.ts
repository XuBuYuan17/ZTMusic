export type ImportTarget =
  | { kind: 'bilibili'; bvid: string }
  | { kind: 'netease-song'; id: string }
  | { kind: 'netease-playlist'; id: string }
  | { kind: 'unsupported'; reason: string }

const BVID = /^BV[0-9A-Za-z]{10}$/
const BILI_VIDEO = /^(?:https?:\/\/)?(?:www\.|m\.)?bilibili\.com\/video\/(BV[0-9A-Za-z]{10})/i
const BILI_SHORT = /^(?:https?:\/\/)?b23\.tv\/[A-Za-z0-9]+/i
const NETEASE_HOST = /^(?:https?:\/\/)?(?:y\.)?music\.163\.com\//
const NETEASE_PATH = /\/(song|playlist)\/?(?:\?|$)/i
const NETEASE_HASH = /#\/(song|playlist)\?id=(\d+)/i

/**
 * 把搜索框里的输入识别成可导入的目标；识别不了就返回 null（按普通关键词处理）。
 * 只做纯解析，不联网、不改状态。
 */
export function parseMusicLink(input: string): ImportTarget | null {
  const value = String(input || '').trim()
  if (!value) return null
  if (BVID.test(value)) return { kind: 'bilibili', bvid: value }
  const video = BILI_VIDEO.exec(value)
  if (video) return { kind: 'bilibili', bvid: video[1]! }
  if (BILI_SHORT.test(value)) return { kind: 'unsupported', reason: '短链接请展开为完整视频链接，或直接填写 BV 号' }
  if (!NETEASE_HOST.test(value)) return null

  const hash = NETEASE_HASH.exec(value)
  const kind = hash?.[1] ?? NETEASE_PATH.exec(value)?.[1]
  let id = hash?.[2] ?? ''
  if (!id) {
    try { id = new URL(/^https?:/i.test(value) ? value : `https://${value}`).searchParams.get('id') ?? '' }
    catch { return { kind: 'unsupported', reason: '链接格式不正确' } }
  }
  if (!kind || !/^\d+$/.test(id)) return { kind: 'unsupported', reason: '无法从链接里识别出歌曲或歌单 ID' }
  return kind === 'song' ? { kind: 'netease-song', id } : { kind: 'netease-playlist', id }
}
