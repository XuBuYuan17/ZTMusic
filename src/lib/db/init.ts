/**
 * SQLite 数据库初始化与 Schema 迁移
 *
 * 使用 sqlocal（SQLite WASM + OPFS）实现持久化存储。
 *
 * 兼容性策略（重要）：
 *   - 浏览器与 Tauri WebView：跨源隔离且 OPFS 可用时使用 SQLite
 *   - 无法持久化时：降级到 localStorage/IndexedDB
 */

import type { SQLocal } from 'sqlocal'
import { debugLog, describeError } from '../utils/logging.ts'
import { getStorage, getStorageJson, removeStorage, setStorage } from '../utils/storage.ts'
import { STORAGE_KEYS } from '../utils/constants.ts'
import { LEGACY_MESSAGE_READ_STATE_KEY, migrateLegacyData } from './migration.ts'
import type { LegacyTrack } from './migration.ts'

/** adaptSQLocal 之后的统一数据库句柄：sql(statement, 参数数组或展开参数) */
export interface SqlClient {
  sql(statement: string, ...params: unknown[]): Promise<Record<string, unknown>[]>
}

interface RawSqlClient {
  sql: (statement: string, ...params: unknown[]) => Promise<unknown>
}

type SqlClientCtor = new (path: string) => SQLocal

let sqlocalCtor: SqlClientCtor | null = null
let _db: SqlClient | null = null
let _ready = false
let _errored = false
let _initPromise: Promise<boolean> | null = null
let _backend: 'pending' | 'sqlite' | 'fallback' = 'pending'

export function supportsPersistentSQLiteRuntime(
  runtime: { crossOriginIsolated?: boolean } = globalThis as typeof globalThis & { crossOriginIsolated?: boolean },
): boolean {
  return runtime?.crossOriginIsolated === true
}

async function loadSQLocal(): Promise<SqlClientCtor> {
  if (sqlocalCtor) return sqlocalCtor
  const mod = await import('sqlocal') as unknown as Record<string, unknown>
  sqlocalCtor = (mod.SQLocal ?? mod.default ?? mod) as SqlClientCtor
  return sqlocalCtor
}

export function adaptSQLocal(client: RawSqlClient): SqlClient {
  const raw = client.sql.bind(client)
  client.sql = (statement: string, ...params: unknown[]): Promise<unknown> => (
    params.length === 1 && Array.isArray(params[0])
      ? raw(statement, ...(params[0] as unknown[]))
      : raw(statement, ...params)
  )
  return client as unknown as SqlClient
}

async function ensureColumns(db: SqlClient, table: 'play_history' | 'song_urls', definitions: readonly string[]): Promise<void> {
  const columnNames = async () => new Set((await db.sql(`PRAGMA table_info(${table})`)).map(column => String(column.name)))
  const columns = await columnNames()
  for (const definition of definitions) {
    const name = definition.split(' ', 1)[0]!
    if (columns.has(name)) continue
    try {
      await db.sql(`ALTER TABLE ${table} ADD COLUMN ${definition}`)
    } catch (error) {
      // 多窗口可能同时迁移；只有复查确认列已存在时才忽略错误。
      if (!(await columnNames()).has(name)) throw error
    }
    columns.add(name)
  }
}

export async function initDB(): Promise<boolean> {
  if (_ready) return true
  if (_errored) return false
  if (_initPromise) return _initPromise

  if (typeof window === 'undefined') {
    _errored = true
    _backend = 'fallback'
    setStorage('db_fallback_reason', 'non_browser_runtime')
    return false
  }

  if (!supportsPersistentSQLiteRuntime()) {
    debugLog('db', 'skip SQLite without cross-origin isolation')
    _errored = true
    _backend = 'fallback'
    setStorage('db_fallback_reason', 'cross_origin_isolation_unavailable')
    return false
  }

  _initPromise = (async () => {
    let client: SQLocal | undefined
    try {
      const SQLocalClass = await loadSQLocal()
      client = new SQLocalClass('zheting.db')
      // SQLocal 在 OPFS 失败时可能静默改用内存库，成功执行 SQL 不代表数据能保存。
      const { storageType } = await client.getDatabaseInfo()
      if (storageType !== 'opfs') throw new Error(`SQLite storage is not persistent: ${storageType || 'unknown'}`)
      const db = adaptSQLocal(client)
      _db = db

      await db.sql(`CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)`)
      await db.sql(`CREATE TABLE IF NOT EXISTS play_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT, song_id INTEGER NOT NULL,
        name TEXT NOT NULL, artists TEXT, album TEXT, pic_url TEXT,
        duration INTEGER, played_at INTEGER NOT NULL, play_count INTEGER NOT NULL DEFAULT 1,
        source TEXT, local_id TEXT, webdav_id TEXT, remote_url TEXT,
        webdav_base_url TEXT, webdav_username TEXT, file_name TEXT, relative_path TEXT, mime TEXT, file_size INTEGER
      )`)
      await ensureColumns(db, 'play_history', [
        'play_count INTEGER NOT NULL DEFAULT 1', 'source TEXT', 'local_id TEXT', 'webdav_id TEXT', 'remote_url TEXT',
        'webdav_base_url TEXT', 'webdav_username TEXT', 'file_name TEXT', 'relative_path TEXT', 'mime TEXT', 'file_size INTEGER',
      ])
      await db.sql(`CREATE TABLE IF NOT EXISTS song_urls (
        song_id INTEGER PRIMARY KEY, urls TEXT NOT NULL,
        expires_at INTEGER NOT NULL DEFAULT 0, saved_at INTEGER NOT NULL
      )`)
      await ensureColumns(db, 'song_urls', ['expires_at INTEGER NOT NULL DEFAULT 0'])
      await db.sql(`CREATE TABLE IF NOT EXISTS api_cache (
        key TEXT PRIMARY KEY, value TEXT NOT NULL,
        expires_at INTEGER NOT NULL, saved_at INTEGER NOT NULL
      )`)
      await db.sql(`CREATE INDEX IF NOT EXISTS idx_history_played_at ON play_history(played_at DESC)`)
      await db.sql(`CREATE INDEX IF NOT EXISTS idx_api_cache_expires ON api_cache(expires_at)`)

      const legacySettings: Record<string, string> = {}
      const messageReadState = getStorage(LEGACY_MESSAGE_READ_STATE_KEY, '') || null
      if (messageReadState != null) legacySettings[LEGACY_MESSAGE_READ_STATE_KEY] = messageReadState
      await migrateLegacyData(db, {
        history: getStorageJson<LegacyTrack[]>(STORAGE_KEYS.LOCAL_HISTORY, []),
        settings: legacySettings,
      })
      removeStorage(STORAGE_KEYS.LOCAL_HISTORY)
      removeStorage(LEGACY_MESSAGE_READ_STATE_KEY)

      // 历史版本落盘的签名播放直链与 WebDAV 地址/用户名不属于本地持久化数据：
      // song_urls 仅用于旧的跨会话缓存，remote_url/webdav_base_url/webdav_username
      // 仅在播放时从当前曲库配置重新解析；启动时统一清掉，不保留在 OPFS SQLite 中。
      await db.sql(`DELETE FROM song_urls`)
      await db.sql(`UPDATE play_history SET remote_url = '', webdav_base_url = '', webdav_username = ''
        WHERE COALESCE(remote_url, '') != '' OR COALESCE(webdav_base_url, '') != '' OR COALESCE(webdav_username, '') != ''`)

      _ready = true
      _backend = 'sqlite'
      debugLog('db', 'sqlite ready')
      return true
    } catch (err) {
      if (client) await client.destroy().catch(() => {})
      // sqlocal 抛 'OPFS not available'、wasm init 失败、cross-origin isolated 缺失
      // 等任何 SQLite 不可用的情况：都降级到 IndexedDB/localStorage。
      const reason = describeError(err)
      debugLog('db', 'sqlite init failed, falling back', { reason })
      _errored = true
      _db = null
      _backend = 'fallback'
      setStorage('db_fallback_reason', reason.slice(0, 200))
      return false
    }
  })()

  return _initPromise
}

export function ensureDB(): Promise<boolean> { return initDB() }
export function getDB(): SqlClient | null { return _ready ? _db : null }
export function isReady(): boolean { return _ready }
export function getDBBackend(): string { return _backend }
