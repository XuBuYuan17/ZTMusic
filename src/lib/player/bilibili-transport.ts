import { invoke } from '@tauri-apps/api/core'
import { isTauriRuntime } from '../utils/runtime.ts'

const routes: Record<string, string> = {
  bili_session: 'session', bili_profile: 'profile', bili_qr_start: 'start', bili_qr_poll: 'poll', bili_qr_cancel: 'cancel',
  bili_logout: 'logout', bili_wbi_keys: 'keys', bili_search: 'search', bili_favorites: 'favorites', bili_favorite_items: 'favorite-items', bili_resolve: 'resolve',
  bili_view_detail: 'view-detail', bili_subtitles: 'subtitles',
  bili_fav_create: 'fav-create', bili_fav_delete: 'fav-delete', bili_fav_deal: 'fav-deal', bili_fav_membership: 'fav-membership', bili_fav_info: 'fav-info', bili_fav_edit: 'fav-edit',
}

export function biliPreviewAvailable(): boolean {
  return isTauriRuntime() || (typeof window !== 'undefined' && ['localhost', '127.0.0.1'].includes(window.location.hostname))
}

export async function biliCall<T>(command: string, args: Record<string, unknown> = {}): Promise<T> {
  if (isTauriRuntime()) {
    try { return await invoke<T>(command, args) }
    catch (error) { throw typeof error === 'string' ? new Error(error) : error }
  }
  if (!biliPreviewAvailable() || !routes[command]) throw new Error('此环境不支持 B 站账号功能')
  const response = await fetch(`/__bili_preview/${routes[command]}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(args) })
  // 本地辅助服务未启动时是 502 空响应，直接 json() 会抛出浏览器内部错误文案
  const data = await response.json().catch(() => null)
  if (!response.ok) throw new Error(typeof data?.error === 'string' ? data.error : 'B 站请求失败')
  return data as T
}
