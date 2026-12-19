import { biliCall } from './bilibili-transport.ts'

export const BILI_LIBRARY_CHANGE = 'bilibili-library-change'
export function notifyBiliLibraryChange(): void {
  if (typeof window !== 'undefined') window.dispatchEvent(new Event(BILI_LIBRARY_CHANGE))
}

export interface BiliFolder { id: number; title: string; count: number; cover?: string }
export interface BiliProfile { name: string; avatarUrl: string; level: number | null; signature: string; following: number | null; follower: number | null }
export interface BiliItem { bvid: string; title: string; uploader: string; duration: number; cover?: string }
export type BiliLoad<T> = { status: 'ok'; value: T } | { status: 'loggedOut' } | { status: 'error'; message: string }

export async function loadBiliFolders(): Promise<BiliLoad<BiliFolder[]>> {
  try {
    const session = await biliCall<{ status: string }>('bili_session')
    if (session.status !== 'success') return { status: 'loggedOut' }
    return { status: 'ok', value: await biliCall<BiliFolder[]>('bili_favorites') }
  } catch (error) { return { status: 'error', message: error instanceof Error ? error.message : '加载收藏夹失败' } }
}

export async function loadBiliProfile(): Promise<BiliLoad<BiliProfile>> {
  try {
    const raw = await biliCall<{ status?: string; name?: string | null; avatar?: string | null; level?: number | null; sign?: string | null; following?: number | null; follower?: number | null }>('bili_profile')
    if (raw.status !== 'success') return { status: 'loggedOut' }
    return {
      status: 'ok',
      value: {
        name: raw.name || 'B 站账号',
        avatarUrl: biliCover(raw.avatar || ''),
        level: Number.isFinite(Number(raw.level)) ? Number(raw.level) : null,
        signature: raw.sign || '',
        following: Number.isFinite(Number(raw.following)) ? Number(raw.following) : null,
        follower: Number.isFinite(Number(raw.follower)) ? Number(raw.follower) : null,
      },
    }
  } catch (error) { return { status: 'error', message: error instanceof Error ? error.message : '加载 B 站资料失败' } }
}

export async function loadBiliFolderItems(folder: number, page: number): Promise<BiliLoad<{ items: BiliItem[]; hasMore: boolean; count?: number | null; title?: string | null; intro?: string | null }>> {
  try { return { status: 'ok', value: await biliCall<{ items: BiliItem[]; hasMore: boolean; count?: number | null; title?: string | null; intro?: string | null }>('bili_favorite_items', { folder, page }) } }
  catch (error) { return { status: 'error', message: error instanceof Error ? error.message : '加载收藏内容失败' } }
}

/** 接口给的是 http://i0.hdslb.com/...，只放行 B 站图床的 https 地址 */
export function biliCover(value?: string): string {
  try {
    const url = new URL((value || '').replace(/^\/\//, 'https://').replace(/^http:/, 'https:'))
    return url.protocol === 'https:' && /^i[012]\.hdslb\.com$/.test(url.hostname) ? url.href : ''
  } catch { return '' }
}

export function visibleBiliFolders(folders: BiliFolder[], hidden: number[]): BiliFolder[] {
  return hidden.length ? folders.filter(folder => !hidden.includes(folder.id)) : folders
}

// ── 管理动作：写操作失败一律抛错，由调用方提示，避免界面误报成功 ──
type BiliWrite = { ok: true } | { ok: false; message: string }

async function write(action: () => Promise<unknown>, fallback: string): Promise<BiliWrite> {
  try {
    await action()
    notifyBiliLibraryChange()
    return { ok: true }
  } catch (error) { return { ok: false, message: error instanceof Error ? error.message : fallback } }
}

export function createBiliFolder(title: string, privacy = false): Promise<BiliWrite> {
  return write(() => biliCall('bili_fav_create', { title, privacy }), '新建收藏夹失败')
}

export function deleteBiliFolder(folder: number): Promise<BiliWrite> {
  return write(() => biliCall('bili_fav_delete', { folder }), '删除收藏夹失败')
}

/** 加入 / 移出 / 移动都是同一次请求：add 目标收藏夹，del 当前收藏夹 */
export function dealBiliVideo(bvid: string, add: number[] = [], del: number[] = []): Promise<BiliWrite> {
  return write(() => biliCall('bili_fav_deal', { bvid, add, del }), '收藏操作失败')
}

export interface BiliMembership extends BiliFolder { selected: boolean }

export async function loadBiliMembership(bvid: string): Promise<BiliLoad<BiliMembership[]>> {
  try {
    const session = await biliCall<{ status: string }>('bili_session')
    if (session.status !== 'success') return { status: 'loggedOut' }
    return { status: 'ok', value: await biliCall<BiliMembership[]>('bili_fav_membership', { bvid }) }
  } catch (error) { return { status: 'error', message: error instanceof Error ? error.message : '读取视频收藏状态失败' } }
}

export function biliFavoriteChanges(folders: readonly BiliMembership[], selected: ReadonlySet<number>, move?: { from: number; to: number }) {
  if (move) {
    const source = folders.find(folder => folder.id === move.from)
    const target = folders.find(folder => folder.id === move.to)
    if (!source?.selected || !target || source.id === target.id) return { add: [], del: [] }
    return { add: target.selected ? [] : [target.id], del: [source.id] }
  }
  return {
    add: folders.filter(folder => !folder.selected && selected.has(folder.id)).map(folder => folder.id),
    del: folders.filter(folder => folder.selected && !selected.has(folder.id)).map(folder => folder.id),
  }
}

export interface BiliFolderInfo { id: number; title: string; intro: string; privacy: boolean; cover: string }

export async function loadBiliFolderInfo(folder: number): Promise<BiliLoad<BiliFolderInfo>> {
  try { return { status: 'ok', value: await biliCall<BiliFolderInfo>('bili_fav_info', { folder }) } }
  catch (error) { return { status: 'error', message: error instanceof Error ? error.message : '读取收藏夹资料失败' } }
}

export function editBiliFolder(folder: number, title: string, intro: string, privacy: boolean): Promise<BiliWrite> {
  return write(() => biliCall('bili_fav_edit', { folder, title, intro, privacy }), '编辑收藏夹失败')
}
