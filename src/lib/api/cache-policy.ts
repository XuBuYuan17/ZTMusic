import { dbCache } from '../db/cache.ts'
export { getApiCacheTtl, isCacheableResponse } from './cache-ttl.ts'
import type { ApiCacheKeyInput } from '../types/api.ts'

const MAX_MEMORY_API_ENTRIES = 200
/** 内存层只当"30 秒热数据"，大响应留在 SQLite 持久层，避免整页歌单常驻渲染进程。 */
const MAX_MEMORY_API_BYTES = 16 * 1024 * 1024
/** 估算的遍历上限：超过就判定"太大，不进内存层"，不为 2MB 响应付全量扫描的钱。 */
const ESTIMATE_NODES = 20000
const PERSISTENT_MEMORY_PROMOTION_TTL = 30 * 1000

interface MemoryCacheEntry {
  value: unknown
  expiresAt: number
  bytes: number
}

const memoryApiCache = new Map<string, MemoryCacheEntry>()
let memoryApiBytes = 0

function estimateBytes(value: unknown): number | null {
  let nodes = 0
  let bytes = 0
  const stack: unknown[] = [value]
  while (stack.length) {
    const item = stack.pop()
    if (++nodes > ESTIMATE_NODES) return null
    if (typeof item === 'string') { bytes += item.length * 2; continue }
    if (typeof item === 'number' || typeof item === 'boolean') { bytes += 8; continue }
    if (!item || typeof item !== 'object') continue
    if (Array.isArray(item)) { for (const inner of item) stack.push(inner); continue }
    for (const key of Object.keys(item)) {
      bytes += key.length * 2
      stack.push((item as Record<string, unknown>)[key])
    }
  }
  return bytes
}

function forget(key: string): void {
  const entry = memoryApiCache.get(key)
  if (!entry) return
  memoryApiCache.delete(key)
  memoryApiBytes -= entry.bytes
}

function rememberMemoryApiCache(cacheKey: string, value: unknown, ttl: number = PERSISTENT_MEMORY_PROMOTION_TTL): void {
  if (!cacheKey || value === null || value === undefined) return
  const bytes = estimateBytes(value)
  if (bytes === null || bytes > MAX_MEMORY_API_BYTES) return
  forget(cacheKey)
  memoryApiCache.set(cacheKey, { value, expiresAt: Date.now() + ttl, bytes })
  memoryApiBytes += bytes
  while (memoryApiCache.size > MAX_MEMORY_API_ENTRIES || memoryApiBytes > MAX_MEMORY_API_BYTES) {
    const oldest = memoryApiCache.keys().next().value
    if (oldest === undefined) break
    forget(oldest)
  }
}

export function createApiCacheKey({ base, endpoint, params, body, cookie, ttl }: ApiCacheKeyInput): string {
  if (!ttl) return ''
  // 使用完整 cookie 参与 key 生成，避免 slice(0,48) 因不同账号前缀相同（MUSIC_A_T=/os=pc; MUSIC_U=）导致跨账号缓存串数据
  return dbCache.createKey([
    base,
    endpoint,
    params,
    body,
    cookie || 'public',
  ])
}

export interface ReadApiCacheOptions {
  allowExpired?: boolean
}

export async function readApiCache(
  cacheKey: string,
  options: ReadApiCacheOptions = {},
): Promise<unknown | null> {
  if (!cacheKey) return null
  const memoryEntry = memoryApiCache.get(cacheKey)
  if (memoryEntry) {
    if (options.allowExpired || memoryEntry.expiresAt > Date.now()) {
      memoryApiCache.delete(cacheKey)
      memoryApiCache.set(cacheKey, memoryEntry)
      return memoryEntry.value
    }
    forget(cacheKey)
  }
  const persistent = await dbCache.apiGet(cacheKey, options)
  if (persistent && !options.allowExpired) rememberMemoryApiCache(cacheKey, persistent)
  return persistent
}

export function writeApiCache(cacheKey: string, value: unknown, ttl: number): Promise<void> {
  if (!cacheKey || !ttl) return Promise.resolve()
  rememberMemoryApiCache(cacheKey, value, ttl)
  return dbCache.apiSet(cacheKey, value, ttl)
}

export function clearMemoryApiCache(): void {
  memoryApiCache.clear()
  memoryApiBytes = 0
}

export function clearApiCache() {
  clearMemoryApiCache()
  return dbCache.apiClear()
}

export async function getApiCacheStats() {
  return dbCache.getLegacyApiStatsAsync()
}
