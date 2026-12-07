import { getStorage, getStorageJson, removeStorage, setStorage } from './storage.ts'

const CACHE_PREFIX = 'ncm_cache:'
const CACHE_INDEX_KEY = 'ncm_cache_index'
const CACHE_TOTAL_KEY = 'ncm_cache_total'
const MAX_CACHE_ENTRIES = 120

/** 单条缓存上限（字符数）：再大就放弃缓存，一次重拉比撑爆 localStorage 配额便宜 */
const MAX_ENTRY_CHARS = 160_000

/**
 * 总容量上限（字符数）。localStorage 通常只有 5MB/源，120 条 × 160k 字符理论上能到 1900 万字符，
 * 光靠条数上限管不住：超预算时按 LRU（索引尾部是旧条目）淘汰，给设置/播放记录等用户数据留出空间。
 */
const MAX_TOTAL_CHARS = 1_200_000

function now(): number {
  return Date.now()
}

function hashText(text: string): string {
  let hash = 5381
  for (let index = 0; index < text.length; index += 1) {
    hash = ((hash << 5) + hash) ^ text.charCodeAt(index)
  }
  return (hash >>> 0).toString(36)
}

function cacheKey(key: string): string {
  return `${CACHE_PREFIX}${hashText(key)}`
}

function getIndex(): string[] {
  return getStorageJson<string[]>(CACHE_INDEX_KEY, [])
}

function setIndex(index: string[]): void {
  setStorage(CACHE_INDEX_KEY, index.slice(0, MAX_CACHE_ENTRIES))
}

function entryChars(storageKey: string): number {
  try {
    return localStorage.getItem(storageKey)?.length ?? 0
  } catch {
    return 0
  }
}

function getTotalChars(): number {
  const raw = getStorage(CACHE_TOTAL_KEY, '')
  const total = Number(raw)
  if (raw && Number.isFinite(total) && total >= 0) return total
  // 老版本没有总量记录：按索引算一次，之后靠增量维护
  return getIndex().reduce((sum, storageKey) => sum + entryChars(storageKey), 0)
}

function touchIndex(storageKey: string): number {
  const index = getIndex()
  // 热点条目本来就在队首时不必重写 localStorage（读一次缓存不该产生一次写入）
  if (index[0] === storageKey) return 0
  const nextIndex = [storageKey, ...index.filter(item => item !== storageKey)]
  let evictedChars = 0
  for (const key of nextIndex.slice(MAX_CACHE_ENTRIES)) {
    evictedChars += entryChars(key)
    removeStorage(key)
  }
  setIndex(nextIndex)
  return evictedChars
}

/** 按 LRU 淘汰到预算内（索引队尾最旧）；返回淘汰后实际占用的字符数 */
function pruneToBudget(total: number): number {
  if (total <= MAX_TOTAL_CHARS) return total
  const kept = getIndex()
  while (kept.length && total > MAX_TOTAL_CHARS) {
    const storageKey = kept.pop()!
    total -= entryChars(storageKey)
    removeStorage(storageKey)
  }
  setIndex(kept)
  // 真的淘汰过才重算一遍：重试写入或别的代码清过缓存时，增量记账会漂，这里顺手校准
  return kept.reduce((sum, storageKey) => sum + entryChars(storageKey), 0)
}

export function createCacheKey(parts: unknown[]): string {
  return JSON.stringify(parts)
}

interface CacheReadOptions {
  allowExpired?: boolean
}

export function readCache(key: string, { allowExpired = false }: CacheReadOptions = {}): unknown {
  const storageKey = cacheKey(key)
  const entry = getStorageJson<{ expiresAt?: number; value?: unknown } | null>(storageKey, null)
  if (!entry || !entry.expiresAt) return null
  if (!allowExpired && entry.expiresAt < now()) return null
  touchIndex(storageKey)
  return entry.value
}

export function writeCache(key: string, value: unknown, ttl: number): void {
  if (!ttl || ttl <= 0 || value === undefined) return
  const storageKey = cacheKey(key)
  const payload = JSON.stringify({ expiresAt: now() + ttl, savedAt: now(), value })
  // 超大响应（歌单/评论列表常有几百 KB）不写缓存：条目数上限管不住单条体积
  if (payload.length > MAX_ENTRY_CHARS) return
  const previousChars = entryChars(storageKey)
  const total = getTotalChars()
  setStorage(storageKey, payload)
  const evictedChars = touchIndex(storageKey)
  // Quota recovery may have removed the accounting key along with the cache.
  const nextTotal = getStorage(CACHE_TOTAL_KEY, '')
    ? total - previousChars + entryChars(storageKey) - evictedChars
    : getTotalChars()
  setStorage(CACHE_TOTAL_KEY, pruneToBudget(nextTotal))
}

export function clearCache(): void {
  getIndex().forEach(removeStorage)
  removeStorage(CACHE_INDEX_KEY)
  removeStorage(CACHE_TOTAL_KEY)
}

export interface LegacyCacheStats {
  entries: number
  bytes: number
}

export function getCacheStats(): LegacyCacheStats {
  try {
    const index = getIndex()
    const bytes = index.reduce((total, storageKey) => {
      const value = localStorage.getItem(storageKey)
      return total + (value ? new Blob([value]).size : 0)
    }, 0)

    return { entries: index.length, bytes }
  } catch {
    return { entries: 0, bytes: 0 }
  }
}
