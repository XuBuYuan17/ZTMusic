import { dbCache } from '../db/cache.ts'
export { getApiCacheTtl, isCacheableResponse } from './cache-ttl.ts'
import type { ApiCacheKeyInput } from '../types/api.ts'

const MAX_MEMORY_API_ENTRIES = 200
/** 内存层只当"30 秒热数据"，大响应留在 SQLite 持久层，避免整页歌单常驻渲染进程。 */
const MAX_MEMORY_API_BYTES = 16 * 1024 * 1024
/** 估算的访问预算。数组按全长外推，所以万曲歌单不会被误判成"太大不缓存"而回落 SQLite。 */
const ESTIMATE_BUDGET = 4000
const ESTIMATE_SAMPLE = 16
const ESTIMATE_DEPTH = 8
const PERSISTENT_MEMORY_PROMOTION_TTL = 30 * 1000

interface MemoryCacheEntry {
  value: unknown
  expiresAt: number
  bytes: number
}

const memoryApiCache = new Map<string, MemoryCacheEntry>()
let memoryApiBytes = 0

export function estimateBytes(value: unknown): number {
  let budget = ESTIMATE_BUDGET
  const walk = (item: unknown, depth: number): number => {
    if (budget <= 0 || depth > ESTIMATE_DEPTH) return 0
    if (typeof item === 'string') { budget--; return item.length * 2 }
    if (typeof item === 'number' || typeof item === 'boolean') { budget--; return 8 }
    if (!item || typeof item !== 'object') return 0
    if (Array.isArray(item)) {
      if (!item.length) return 0
      const take = Math.min(item.length, ESTIMATE_SAMPLE, Math.max(1, budget))
      let sampled = 0
      for (let i = 0; i < take; i++) sampled += walk(item[i], depth + 1)
      budget -= take
      // 歌单响应的体积几乎全在 tracks 这类同构数组上，抽样外推足够准
      return Math.round(sampled / take * item.length)
    }
    let bytes = 0
    for (const [key, inner] of Object.entries(item as Record<string, unknown>)) {
      bytes += key.length * 2
      bytes += walk(inner, depth + 1)
      if (budget <= 0) break
    }
    return bytes
  }
  return walk(value, 0)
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
  if (bytes > MAX_MEMORY_API_BYTES) return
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
