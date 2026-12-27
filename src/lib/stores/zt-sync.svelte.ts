import { ztAccount } from './zt-account.svelte.ts'
import {
  ZT_SYNCED_SETTING_KEYS,
  applyLocalSyncPrefs,
  collectLocalSyncPrefs,
  createRemoteAccountPrefs,
  decideSyncAction,
  fetchRemoteAccountPrefs,
  loadSyncMeta,
  saveSyncMeta,
  snapshotKey,
  updateRemoteAccountPrefs,
  type ZtSyncMeta,
} from '../services/zt-sync.ts'
import { SETTING_CHANGED_EVENT } from '../utils/setting-events.ts'

export type ZtSyncStatus = 'logged-out' | 'disabled' | 'idle' | 'pending' | 'syncing' | 'synced' | 'error'

let status = $state<ZtSyncStatus>('logged-out')
let lastSyncAt = $state(0)
let error = $state('')
let syncing = false
let initialized = false
let applyingRemote = false
let pendingAgain = false
let timer: ReturnType<typeof setTimeout> | undefined
let lastForegroundSync = 0

function hasAccount(): boolean {
  return ztAccount.isLoggedIn && Boolean(ztAccount.userId)
}

function isSyncedKey(key: string): boolean {
  return (ZT_SYNCED_SETTING_KEYS as readonly string[]).includes(key)
}

function clearTimer(): void {
  if (timer !== undefined) { clearTimeout(timer); timer = undefined }
}

function schedule(ms: number): void {
  clearTimer()
  timer = setTimeout(() => { timer = undefined; void syncNow() }, ms)
}

function seedMetaIfNeeded(): ZtSyncMeta {
  const meta = loadSyncMeta()
  if (meta.lastSnapshot) return meta
  const seeded = { ...meta, lastSnapshot: snapshotKey(collectLocalSyncPrefs()) }
  saveSyncMeta(seeded)
  return seeded
}

function accountMeta(): ZtSyncMeta {
  const meta = loadSyncMeta()
  const id = ztAccount.userId
  if (meta.accountId === id) return meta
  const next: ZtSyncMeta = {
    accountId: id,
    localChangedAt: meta.accountId ? 0 : meta.localChangedAt,
    lastSyncAt: 0,
    lastRemoteUpdated: '',
    lastSnapshot: snapshotKey(collectLocalSyncPrefs()),
  }
  saveSyncMeta(next)
  lastSyncAt = 0
  return next
}

function markDirty(key?: string): void {
  if (applyingRemote) return
  if (key && !isSyncedKey(key)) return
  const snapshot = snapshotKey(collectLocalSyncPrefs())
  const meta = loadSyncMeta()
  if (snapshot === meta.lastSnapshot) return
  const changedAt = Date.now()
  saveSyncMeta({ ...meta, localChangedAt: changedAt })
  if (!hasAccount()) { status = 'logged-out'; return }
  if (!ztAccount.syncEnabled) { status = 'disabled'; return }
  status = 'pending'
  error = ''
  schedule(1200)
}

async function syncNow(options: { manual?: boolean } = {}): Promise<void> {
  if (!hasAccount()) {
    status = 'logged-out'
    if (options.manual) error = '请先登录 ZT 账户'
    return
  }
  if (!ztAccount.syncEnabled) {
    status = 'disabled'
    if (options.manual) error = '请先开启跨设备同步'
    return
  }
  if (syncing) { pendingAgain = true; return }
  syncing = true
  error = ''
  status = 'syncing'
  clearTimer()
  try {
    const token = ztAccount.token
    const userId = ztAccount.userId
    const meta = accountMeta()
    const localPrefs = collectLocalSyncPrefs()
    const remote = await fetchRemoteAccountPrefs(token, userId)
    const action = decideSyncAction(remote, localPrefs, meta)
    let localChangedAt = meta.localChangedAt
    let finalKey = snapshotKey(localPrefs)
    let remoteUpdated = remote?.updated || meta.lastRemoteUpdated

    if (action.kind === 'push-create') {
      const created = await createRemoteAccountPrefs(token, userId, localPrefs, action.originMs)
      localChangedAt = action.originMs
      remoteUpdated = created.updated || remoteUpdated
    } else if (action.kind === 'push-update') {
      const updated = await updateRemoteAccountPrefs(token, action.recordId, localPrefs, action.originMs)
      localChangedAt = action.originMs
      remoteUpdated = updated.updated || remoteUpdated
    } else if (action.kind === 'pull') {
      applyingRemote = true
      let applied
      try { applied = applyLocalSyncPrefs(action.prefs) } finally { applyingRemote = false }
      localChangedAt = action.remoteMs
      finalKey = snapshotKey(applied ?? action.prefs)
    } else {
      localChangedAt = Math.max(meta.localChangedAt, action.remoteMs)
    }

    const now = Date.now()
    saveSyncMeta({ accountId: userId, localChangedAt, lastSyncAt: now, lastRemoteUpdated: remoteUpdated, lastSnapshot: finalKey })
    lastSyncAt = now
    status = 'synced'
  } catch (cause) {
    error = cause instanceof Error ? cause.message : '同步失败，请稍后再试'
    status = 'error'
  } finally {
    syncing = false
    if (pendingAgain) { pendingAgain = false; schedule(300) }
  }
}

function onAccountChanged(): void {
  error = ''
  if (!hasAccount()) {
    clearTimer()
    status = 'logged-out'
    lastSyncAt = 0
    return
  }
  const meta = accountMeta()
  lastSyncAt = meta.lastSyncAt
  if (!ztAccount.syncEnabled) { clearTimer(); status = 'disabled'; return }
  status = 'idle'
  schedule(500)
}

function onEnabledChanged(): void {
  if (!hasAccount()) { status = 'logged-out'; return }
  error = ''
  if (!ztAccount.syncEnabled) { clearTimer(); status = 'disabled'; return }
  status = 'idle'
  schedule(200)
}

function init(): void {
  if (initialized) return
  initialized = true
  seedMetaIfNeeded()
  lastSyncAt = loadSyncMeta().lastSyncAt
  if (typeof window === 'undefined') return
  window.addEventListener(SETTING_CHANGED_EVENT, (event) => {
    const key = (event as CustomEvent<string>).detail
    markDirty(typeof key === 'string' ? key : undefined)
  })
  window.addEventListener('online', () => { if (hasAccount() && ztAccount.syncEnabled) schedule(400) })
  if (typeof document !== 'undefined') {
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState !== 'visible') return
      if (!hasAccount() || !ztAccount.syncEnabled) return
      const now = Date.now()
      if (now - lastForegroundSync < 30000) return
      lastForegroundSync = now
      void syncNow()
    })
  }
  onAccountChanged()
}

export const ztSync = {
  get status(): ZtSyncStatus { return status },
  get lastSyncAt(): number { return lastSyncAt },
  get error(): string { return error },
  get syncing(): boolean { return syncing },
  init,
  syncNow,
  markDirty,
  onAccountChanged,
  onEnabledChanged,
}
