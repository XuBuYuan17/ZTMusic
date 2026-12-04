import { biliCall } from './bilibili-transport.ts'

export interface BiliFolder { id: number; title: string; count: number; cover?: string }
export interface BiliItem { bvid: string; title: string; uploader: string; duration: number; cover?: string }
export type BiliLoad<T> = { status: 'ok'; value: T } | { status: 'loggedOut' } | { status: 'error'; message: string }

export async function loadBiliFolders(): Promise<BiliLoad<BiliFolder[]>> {
  try {
    const session = await biliCall<{ status: string }>('bili_session')
    if (session.status !== 'success') return { status: 'loggedOut' }
    return { status: 'ok', value: await biliCall<BiliFolder[]>('bili_favorites') }
  } catch (error) { return { status: 'error', message: error instanceof Error ? error.message : '加载收藏夹失败' } }
}

export async function loadBiliFolderItems(folder: number, page: number): Promise<BiliLoad<{ items: BiliItem[]; hasMore: boolean }>> {
  try { return { status: 'ok', value: await biliCall<{ items: BiliItem[]; hasMore: boolean }>('bili_favorite_items', { folder, page }) } }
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
