import { getDB } from './init.ts'
import { getSetting } from '../utils/settings.ts'
import { dbTrimApiCache } from '../utils/dbcache.ts'
import { debugLog, describeError } from '../utils/logging.ts'

let _expiredSwept = false
// Evict in batches, not on every read/write. Keep the most recently saved data;
// the existing TTL/offline retention policy still decides whether a hit is usable.
export const CACHE_PRUNE_SQL = [
  `DELETE FROM api_cache WHERE key IN (
    SELECT key FROM (SELECT key, size, SUM(CASE WHEN size <= ? THEN size ELSE 0 END) OVER
      (ORDER BY saved_at DESC, key DESC ROWS UNBOUNDED PRECEDING) AS bytes
      FROM (SELECT key, saved_at, length(CAST(value AS BLOB)) AS size FROM api_cache))
    WHERE size > ? OR bytes > ?)`,
  `DELETE FROM song_urls WHERE song_id IN (
    SELECT song_id FROM (SELECT song_id, size, SUM(CASE WHEN size <= ? THEN size ELSE 0 END) OVER
      (ORDER BY saved_at DESC, song_id DESC ROWS UNBOUNDED PRECEDING) AS bytes
      FROM (SELECT song_id, saved_at, length(CAST(urls AS BLOB)) AS size FROM song_urls))
    WHERE size > ? OR bytes > ?)`,
] as const

let writesSinceSweep = 0
let bytesSinceSweep = 0
export function scheduleCacheSweep(serialized: string, trim: () => Promise<void>): void {
  writesSinceSweep++
  bytesSinceSweep += serialized.length * 2
  if (_expiredSwept && writesSinceSweep < 32 && bytesSinceSweep < 4 * 1024 * 1024) return
  _expiredSwept = true
  void trim()
}

let sweep: Promise<void> | undefined
let sweepAgain = false

/** Capacity is a payload budget, not the physical database file size. */
export function trimCacheBudget(cleanExpired: () => Promise<void>): Promise<void> {
  if (sweep) { sweepAgain = true; return sweep }
  sweep = (async () => {
    do {
      sweepAgain = false
      writesSinceSweep = bytesSinceSweep = 0
      await sweepCache(cleanExpired)
    } while (sweepAgain)
  })().finally(() => { sweep = undefined })
  return sweep
}

async function sweepCache(cleanExpired: () => Promise<void>): Promise<void> {
  try {
    await cleanExpired()
    const budget = Number(getSetting('cache_limit_mb')) * 1024 * 1024
    const db = getDB()
    if (!db) { await dbTrimApiCache(budget); return }
    await db.sql(`DELETE FROM song_urls WHERE expires_at <= ?`, [Date.now()])
    const apiBudget = Math.floor(budget * .9), urlBudget = budget - apiBudget
    await db.sql(CACHE_PRUNE_SQL[0], [apiBudget, apiBudget, apiBudget])
    await db.sql(CACHE_PRUNE_SQL[1], [urlBudget, urlBudget, urlBudget])
  } catch (error) { debugLog('db', 'cache trim failed', { message: describeError(error) }) }
}

