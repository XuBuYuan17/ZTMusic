export function getStorage(key: string, fallback: string = ''): string {
  try {
    return localStorage.getItem(key) || fallback
  } catch {
    return fallback
  }
}

/** 配额满时可以整批丢弃的键：接口缓存重新拉一次就有，用户数据（设置/歌单/播放记录）不在此列 */
const DISPOSABLE_PREFIXES = ['ncm_cache:', 'ncm_cache_index']

function evictDisposableStorage(): boolean {
  try {
    const stale: string[] = []
    for (let index = 0; index < localStorage.length; index += 1) {
      const key = localStorage.key(index)
      if (key && DISPOSABLE_PREFIXES.some(prefix => key.startsWith(prefix))) stale.push(key)
    }
    if (!stale.length) return false
    stale.forEach(key => localStorage.removeItem(key))
    return true
  } catch {
    return false
  }
}

export function setStorage(key: string, value: unknown): void {
  const text = typeof value === 'object' ? JSON.stringify(value) : String(value)
  try {
    localStorage.setItem(key, text)
    return
  } catch {}
  // 配额满时接口缓存会一直堆积（单条可达数百 KB），设置写入会静默失败：
  // 先清掉可重新拉取的缓存再重试一次。上限：一次清空整个接口缓存，下次全部重拉。
  if (!evictDisposableStorage()) return
  try {
    localStorage.setItem(key, text)
  } catch {}
}

export function getStorageJson<T>(key: string, fallback: T): T {
  try {
    const value = localStorage.getItem(key)
    return value ? JSON.parse(value) as T : fallback
  } catch {
    return fallback
  }
}

export function removeStorage(key: string): void {
  try {
    localStorage.removeItem(key)
  } catch {}
}

export function readPageSnapshot<T>(key: string, scope: string): T | null {
  const snapshot = getStorageJson<{ scope: string; savedAt: number; data: T } | null>(key, null)
  if (!snapshot || snapshot.scope !== scope || !Number.isFinite(snapshot.savedAt)) return null
  const age = Date.now() - snapshot.savedAt
  return age >= 0 && age < 24 * 60 * 60 * 1000 ? snapshot.data ?? null : null
}

export function savePageSnapshot<T>(key: string, scope: string, data: T): void {
  setStorage(key, { scope, savedAt: Date.now(), data })
}
