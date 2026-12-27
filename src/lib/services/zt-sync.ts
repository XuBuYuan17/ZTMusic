/**
 * ZT 跨设备同步：第一阶段同步账号级偏好（主题、强调色、移动底栏）到 PocketBase account_prefs。
 * 本地/远端冲突按 originUpdated（本地内容修改时间）LWW；服务端 updated 只用于记录游标展示。
 */
import { ztApiRequest } from './zt-account.ts'
import { getStorage, getStorageJson, setStorage } from '../utils/storage.ts'
import { normalizeMobileDock, DEFAULT_MOBILE_DOCK, type MobileDockConfig } from '../settings/mobile-dock.ts'
import { normalizeAccentTheme } from '../theme/accent.ts'
import { REMOTE_SETTINGS_EVENT } from '../utils/setting-events.ts'

export const ZT_SYNC_SCHEMA_VERSION = 1
export const ZT_SYNC_META_KEY = 'zt_sync_meta'
export const ZT_SYNCED_SETTING_KEYS = ['theme', 'accent_theme', 'mobile_dock_config'] as const

export interface ZtSyncPrefs {
  theme: 'light' | 'dark'
  accentTheme: string
  mobileDock: MobileDockConfig
}

export interface ZtRemotePrefsRecord {
  id: string
  updated: string
  originUpdated?: string
  schemaVersion?: number
  payload?: unknown
}

export interface ZtSyncMeta {
  accountId: string
  localChangedAt: number
  lastSyncAt: number
  lastRemoteUpdated: string
  lastSnapshot: string
}

export type ZtSyncAction =
  | { kind: 'push-create'; originMs: number }
  | { kind: 'push-update'; recordId: string; originMs: number }
  | { kind: 'pull'; prefs: ZtSyncPrefs; remoteMs: number }
  | { kind: 'none'; remoteMs: number }

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null
}

export function normalizeSyncPrefs(value: unknown, fallback: ZtSyncPrefs): ZtSyncPrefs | null {
  const data = asRecord(value)
  if (!data) return null
  const theme = data.theme === 'light' || data.theme === 'dark' ? data.theme : fallback.theme
  const accentTheme = typeof data.accentTheme === 'string' ? normalizeAccentTheme(data.accentTheme) : fallback.accentTheme
  const mobileDock = data.mobileDock && typeof data.mobileDock === 'object'
    ? normalizeMobileDock(data.mobileDock)
    : fallback.mobileDock
  return { theme, accentTheme, mobileDock }
}

export function collectLocalSyncPrefs(): ZtSyncPrefs {
  const themeRaw = getStorage('zheting-theme', 'dark')
  let dockRaw: unknown = null
  try {
    const text = getStorage('mobile_dock_config', '')
    if (text) dockRaw = JSON.parse(text)
  } catch {}
  return {
    theme: themeRaw === 'light' ? 'light' : 'dark',
    accentTheme: normalizeAccentTheme(getStorage('accent_theme', 'red')),
    mobileDock: normalizeMobileDock(dockRaw ?? DEFAULT_MOBILE_DOCK),
  }
}

export function applyLocalSyncPrefs(prefs: ZtSyncPrefs): ZtSyncPrefs | null {
  const next = normalizeSyncPrefs(prefs, collectLocalSyncPrefs())
  if (!next) return null
  setStorage('zheting-theme', next.theme)
  setStorage('accent_theme', next.accentTheme)
  setStorage('mobile_dock_config', next.mobileDock)
  if (typeof window !== 'undefined' && typeof window.dispatchEvent === 'function' && typeof CustomEvent === 'function') {
    window.dispatchEvent(new CustomEvent(REMOTE_SETTINGS_EVENT, { detail: next }))
  }
  return next
}

export function snapshotKey(prefs: ZtSyncPrefs): string {
  return JSON.stringify({ theme: prefs.theme, accentTheme: prefs.accentTheme, mobileDock: prefs.mobileDock })
}

export function defaultSyncMeta(): ZtSyncMeta {
  return { accountId: '', localChangedAt: 0, lastSyncAt: 0, lastRemoteUpdated: '', lastSnapshot: '' }
}

export function loadSyncMeta(): ZtSyncMeta {
  const raw = asRecord(getStorageJson<unknown>(ZT_SYNC_META_KEY, null))
  const base = defaultSyncMeta()
  if (!raw) return base
  return {
    accountId: typeof raw.accountId === 'string' ? raw.accountId : '',
    localChangedAt: typeof raw.localChangedAt === 'number' && Number.isFinite(raw.localChangedAt) ? raw.localChangedAt : 0,
    lastSyncAt: typeof raw.lastSyncAt === 'number' && Number.isFinite(raw.lastSyncAt) ? raw.lastSyncAt : 0,
    lastRemoteUpdated: typeof raw.lastRemoteUpdated === 'string' ? raw.lastRemoteUpdated : '',
    lastSnapshot: typeof raw.lastSnapshot === 'string' ? raw.lastSnapshot : '',
  }
}

export function saveSyncMeta(meta: ZtSyncMeta): void {
  setStorage(ZT_SYNC_META_KEY, meta)
}

export function parsePbDate(value: unknown): number {
  if (typeof value !== 'string' || !value.trim()) return 0
  const normalized = value.trim().replace(' ', 'T')
  const withZone = /[zZ]|[+-]\d\d:?\d\d$/.test(normalized) ? normalized : `${normalized}Z`
  const ms = Date.parse(withZone)
  return Number.isFinite(ms) ? ms : 0
}

export function pbDateTime(ms: number): string {
  return new Date(ms).toISOString().replace('T', ' ').slice(0, 23)
}

export function readRemotePrefs(record: ZtRemotePrefsRecord, fallback: ZtSyncPrefs): ZtSyncPrefs | null {
  const payload = asRecord(record.payload)
  if (!payload) return null
  const prefsRaw = 'prefs' in payload ? payload.prefs : payload
  const raw = asRecord(prefsRaw)
  if (!raw || Object.keys(raw).length === 0) return null
  return normalizeSyncPrefs(raw, fallback)
}

export function remoteTimestampMs(record: ZtRemotePrefsRecord): number {
  const payload = asRecord(record.payload)
  const payloadUpdatedAt = typeof payload?.updatedAt === 'number' && Number.isFinite(payload.updatedAt) ? payload.updatedAt : 0
  return parsePbDate(record.originUpdated) || payloadUpdatedAt || parsePbDate(record.updated)
}

export function decideSyncAction(remote: ZtRemotePrefsRecord | null, local: ZtSyncPrefs, meta: ZtSyncMeta, now = Date.now()): ZtSyncAction {
  if (!remote) return { kind: 'push-create', originMs: meta.localChangedAt || now }
  const remoteMs = remoteTimestampMs(remote)
  const remotePrefs = readRemotePrefs(remote, local)
  if (!remotePrefs) return { kind: 'push-update', recordId: remote.id, originMs: meta.localChangedAt || now }
  const localKey = snapshotKey(local)
  const remoteKey = snapshotKey(remotePrefs)
  if (meta.localChangedAt > remoteMs) {
    return localKey === remoteKey
      ? { kind: 'none', remoteMs }
      : { kind: 'push-update', recordId: remote.id, originMs: meta.localChangedAt }
  }
  if (localKey !== remoteKey) return { kind: 'pull', prefs: remotePrefs, remoteMs }
  return { kind: 'none', remoteMs }
}

export function buildPrefsBody(prefs: ZtSyncPrefs, originMs: number): { schemaVersion: number; payload: { prefs: ZtSyncPrefs; updatedAt: number }; originUpdated: string } {
  return {
    schemaVersion: ZT_SYNC_SCHEMA_VERSION,
    payload: { prefs, updatedAt: originMs },
    originUpdated: pbDateTime(originMs),
  }
}

export async function fetchRemoteAccountPrefs(token: string, userId: string): Promise<ZtRemotePrefsRecord | null> {
  const escaped = userId.replace(/'/g, "\\'")
  const filter = encodeURIComponent(`(user='${escaped}')`)
  const res = await ztApiRequest<{ items?: Array<Partial<ZtRemotePrefsRecord>> }>('/api/collections/account_prefs/records', {
    method: 'GET',
    token,
    query: `filter=${filter}&sort=-updated&perPage=1`,
  })
  const item = Array.isArray(res.items) ? res.items[0] : null
  if (!item) return null
  return {
    id: typeof item.id === 'string' ? item.id : '',
    updated: typeof item.updated === 'string' ? item.updated : '',
    originUpdated: typeof item.originUpdated === 'string' ? item.originUpdated : undefined,
    schemaVersion: typeof item.schemaVersion === 'number' ? item.schemaVersion : undefined,
    payload: item.payload,
  }
}

export async function createRemoteAccountPrefs(token: string, userId: string, prefs: ZtSyncPrefs, originMs: number): Promise<Partial<ZtRemotePrefsRecord>> {
  return ztApiRequest('/api/collections/account_prefs/records', {
    method: 'POST',
    token,
    body: { user: userId, ...buildPrefsBody(prefs, originMs) },
  })
}

export async function updateRemoteAccountPrefs(token: string, recordId: string, prefs: ZtSyncPrefs, originMs: number): Promise<Partial<ZtRemotePrefsRecord>> {
  return ztApiRequest(`/api/collections/account_prefs/records/${encodeURIComponent(recordId)}`, {
    method: 'PATCH',
    token,
    body: buildPrefsBody(prefs, originMs),
  })
}
