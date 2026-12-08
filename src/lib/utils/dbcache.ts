/**
 * IndexedDB 缓存层
 * - API 缓存: 带 TTL 的 HTTP 响应缓存（替代 localStorage）
 * - URL 缓存: 持久化歌曲播放 URL（跨会话，LRU 淘汰）
 *
 * 自动降级: IndexedDB 不可用时（隐私模式等）静默失败，
 * 调用方应回退到 localStorage。
 */

import type { SongId } from '../types/music.ts'

const DB_NAME = 'zheting_cache'
const DB_VERSION = 3
const STORE_API = 'api_cache'
const STORE_URL = 'song_urls'
const DB_TIMEOUT = 3000 // 3s timeout for IndexedDB operations
const URL_CACHE_TTL = 12 * 60 * 60 * 1000  // 歌曲 URL 过期时间：12 小时
let _idbFailed = false // fast-failure flag
let connection: Promise<IDBDatabase> | null = null

interface ApiCacheRecord {
  key: string
  value: unknown
  expiresAt: number
  savedAt: number
}

interface UrlCacheRecord {
  id: string
  urls: string[]
  expiresAt?: number
  savedAt?: number
}

export interface DbCacheCounts {
  apiCache: number
  urlCache: number
  available: boolean
}

function openDB(): Promise<IDBDatabase> {
  if (_idbFailed) return Promise.reject(new Error('indexedDB previously failed'))
  if (connection) return connection
  connection = new Promise<IDBDatabase>((resolve, reject) => {
    let timedOut = false
    const timer = setTimeout(() => { timedOut = true; reject(new Error('indexedDB timeout')) }, DB_TIMEOUT)
    try {
      const req = indexedDB.open(DB_NAME, DB_VERSION)
      req.onupgradeneeded = (e) => {
        const request = e.target as IDBOpenDBRequest
        const db = request.result
        if (!db.objectStoreNames.contains(STORE_API)) {
          const s = db.createObjectStore(STORE_API, { keyPath: 'key' })
          s.createIndex('expiresAt', 'expiresAt', { unique: false })
        } else {
          // 升级旧 store
          const tx = request.transaction
          if (tx) {
            const store = tx.objectStore(STORE_API)
            if (!store.indexNames.contains('expiresAt')) {
              store.createIndex('expiresAt', 'expiresAt', { unique: false })
            }
          }
        }
        if (!db.objectStoreNames.contains(STORE_URL)) {
          const s = db.createObjectStore(STORE_URL, { keyPath: 'id' })
          s.createIndex('savedAt', 'savedAt', { unique: false })
        }
      }
      req.onsuccess = () => {
        clearTimeout(timer)
        const db = req.result
        if (timedOut) { db.close(); return }
        const current = connection
        db.onversionchange = () => { db.close(); if (connection === current) connection = null }
        db.onclose = () => { if (connection === current) connection = null }
        resolve(db)
      }
      req.onerror = () => {
        clearTimeout(timer)
        if (!timedOut) _idbFailed = true
        reject(req.error ?? new Error('indexedDB open failed'))
      }
    } catch (err) {
      clearTimeout(timer)
      _idbFailed = true
      reject(err instanceof Error ? err : new Error('indexedDB not available'))
    }
  }).catch(error => { connection = null; throw error })
  return connection
}

// ===== API 缓存 =====

export async function dbApiRead(key: string): Promise<unknown> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return null }
  return new Promise((resolve) => {
    try {
      const tx = db.transaction(STORE_API, 'readonly')
      const req = tx.objectStore(STORE_API).get(key)
      req.onsuccess = () => {
        const entry = req.result as ApiCacheRecord | undefined
        if (!entry) return resolve(null)
        if (entry.expiresAt < Date.now()) {
          // 过期：dbCleanExpired() 统一清理，此处不再开 readwrite 事务
          return resolve(null)
        }
        resolve(entry.value)
      }
      req.onerror = () => resolve(null)
    } catch { resolve(null) }
  })
}

export async function dbApiWrite(key: string, value: unknown, ttl: number): Promise<void> {
  if (!ttl || ttl <= 0) return
  let db: IDBDatabase
  try { db = await openDB() } catch { return }
  return new Promise((resolve) => {
    try {
      const tx = db.transaction(STORE_API, 'readwrite')
      const record: ApiCacheRecord = { key, value, expiresAt: Date.now() + ttl, savedAt: Date.now() }
      tx.objectStore(STORE_API).put(record)
      tx.oncomplete = () => resolve()
      tx.onerror = () => resolve()
    } catch { resolve() }
  })
}

export async function dbApiClear(): Promise<void> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return }
  return new Promise((resolve) => {
    try {
      const tx = db.transaction(STORE_API, 'readwrite')
      tx.objectStore(STORE_API).clear()
      tx.oncomplete = () => resolve()
      tx.onerror = () => resolve()
    } catch { resolve() }
  })
}

// ===== 歌曲 URL 缓存（持久化） =====

export async function dbUrlGet(id: SongId): Promise<string[] | null> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return null }
  return new Promise((resolve) => {
    try {
      const tx = db.transaction(STORE_URL, 'readonly')
      const req = tx.objectStore(STORE_URL).get(String(id))
      req.onsuccess = () => {
        const result = req.result as UrlCacheRecord | undefined
        if (!result?.urls) {
          resolve(null)
          return
        }
        // 新格式有 expiresAt，优先检查
        if (typeof result.expiresAt === 'number') {
          if (result.expiresAt < Date.now()) {
            resolve(null)
          } else {
            resolve(result.urls)
          }
          return
        }
        // 兼容旧格式用 savedAt
        if (result.savedAt && Date.now() - result.savedAt < URL_CACHE_TTL) {
          resolve(result.urls)
        } else {
          // 过期了，返回 null 让它重新请求
          resolve(null)
        }
      }
      req.onerror = () => resolve(null)
    } catch { resolve(null) }
  })
}

// ===== 统计 & 管理 =====

export async function dbGetStats(): Promise<DbCacheCounts> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return { apiCache: 0, urlCache: 0, available: false } }
  try {
    const tx = db.transaction([STORE_API, STORE_URL], 'readonly')
    const count = (name: string) => new Promise<number>(resolve => {
      const request = tx.objectStore(name).count()
      request.onsuccess = () => resolve(request.result)
      request.onerror = () => resolve(0)
    })
    const [apiCount, urlCount] = await Promise.all([count(STORE_API), count(STORE_URL)])
    return { apiCache: apiCount, urlCache: urlCount, available: true }
  } catch { return { apiCache: 0, urlCache: 0, available: false } }
}

export async function dbClearAll(): Promise<void> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return }
  try {
    await new Promise<void>(resolve => {
      const tx = db.transaction([STORE_API, STORE_URL], 'readwrite')
      tx.objectStore(STORE_API).clear()
      tx.objectStore(STORE_URL).clear()
      tx.oncomplete = tx.onerror = tx.onabort = () => resolve()
    })
  } catch {}
}

export async function dbCleanExpired(): Promise<void> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return }
  try {
    await new Promise<void>(resolve => {
      const tx = db.transaction(STORE_API, 'readwrite')
      const idx = tx.objectStore(STORE_API).index('expiresAt')
      idx.openCursor(IDBKeyRange.upperBound(Date.now())).onsuccess = (e) => {
        const cursor = (e.target as IDBRequest<IDBCursorWithValue | null>).result
        if (cursor) { cursor.delete(); cursor.continue() }
      }
      tx.oncomplete = tx.onerror = tx.onabort = () => resolve()
    })
  } catch {}
}

/** The browser fallback is trimmed on the same batched write path as SQLite. */
export async function dbTrimApiCache(budget: number): Promise<void> {
  let db: IDBDatabase
  try { db = await openDB() } catch { return }
  return new Promise(resolve => {
    const tx = db.transaction(STORE_API, 'readwrite')
    const store = tx.objectStore(STORE_API)
    const entries: Array<{ key: string; savedAt: number; size: number }> = []
    const request = store.openCursor()
    request.onsuccess = () => {
      const cursor = request.result
      if (cursor) {
        const entry = cursor.value as ApiCacheRecord
        entries.push({ key: entry.key, savedAt: entry.savedAt, size: new Blob([JSON.stringify(entry.value)]).size })
        cursor.continue()
        return
      }
      entries.sort((a, b) => b.savedAt - a.savedAt)
      let bytes = 0
      for (const entry of entries) {
        if (entry.size > budget) { store.delete(entry.key); continue }
        bytes += entry.size
        if (bytes > budget) store.delete(entry.key)
      }
    }
    tx.oncomplete = tx.onerror = tx.onabort = () => resolve()
  })
}
