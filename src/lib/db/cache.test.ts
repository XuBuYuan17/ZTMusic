/**
 * SQLite API 缓存保留窗口自检
 *
 * 验证 cache.ts 对过期行的两级处理：过期但仍在离线保留窗口内的行
 * 读取时（allowExpired=false）不删除、allowExpired 仍可读到；
 * 会话清扫也只回收超过窗口的行。窗口内删除与读取逻辑都是 SQL 字面量，
 * 这里按本仓库 cache-policy.test.ts 的惯例做源码断言，避免依赖浏览器 SQLite。
 * Run: node src/lib/db/cache.test.ts
 */

import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { dbCache, OFFLINE_RETENTION_MS } from './cache.ts'
import { CACHE_PRUNE_SQL, trimCacheBudget } from './cache-budget.ts'
import { DatabaseSync } from 'node:sqlite'

let passed = 0
function check(name: string, fn: () => void) {
  try {
    fn()
    passed++
  } catch (err) {
    console.error(`FAIL ${name}: ${err instanceof Error ? err.message : String(err)}`)
    process.exitCode = 1
  }
}

check('保留窗口为 7 天', () => {
  assert.equal(OFFLINE_RETENTION_MS, 7 * 24 * 60 * 60 * 1000)
})

const source = await readFile(new URL('./cache.ts', import.meta.url), 'utf8')

check('allowExpired 兜底读取带保留窗口条件', () => {
  assert.ok(source.includes('AND expires_at + ? > ?'), '需要 SELECT 用 expires_at + 窗口过滤')
})

check('新鲜读命中过期行时不删窗口内行', () => {
  assert.ok(
    source.includes('DELETE FROM api_cache WHERE key = ? AND expires_at + ? <= ?'),
    'DELETE 必须带保留窗口条件，否则断网兜底读不到数据'
  )
})

check('会话清扫只回收超过保留窗口的行', () => {
  assert.ok(source.includes('DELETE FROM api_cache WHERE expires_at + ? <= ?'), '清扫不能删窗口内的行')
})

check('新鲜读仍按 expires_at 过滤', () => {
  assert.ok(source.includes('WHERE key = ? AND expires_at > ?'), '新鲜读必须保持严格新鲜')
})

const storage = new Map<string, string>()
Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
  getItem: (key: string) => storage.get(key) ?? null,
  setItem: (key: string, value: string) => { storage.set(key, value) },
  removeItem: (key: string) => { storage.delete(key) },
} })
const context = { namespace: 'loudness-test', isCurrent: () => true }
await dbCache.urlSetEntry(42, [{ url: 'https://example.test/audio', loudnessAttenuationDb: -8 }], { context })
assert.equal((await dbCache.urlGetEntry(42, context))?.candidates[0]?.loudnessAttenuationDb, -8, 'valid gain survives cache round trip')
await dbCache.urlSetEntry(43, [{ url: 'https://example.test/audio', loudnessAttenuationDb: 8 }], { context })
assert.equal((await dbCache.urlGetEntry(43, context))?.candidates[0]?.loudnessAttenuationDb, undefined, 'amplifying or invalid metadata cannot survive cache')
assert.equal(storage.size, 0, 'signed playback URLs stay in memory only and never hit localStorage')

// 签名 URL 内存缓存按 LRU 限条数，避免长时间会话无限增长
for (let id = 100; id < 370; id += 1) {
  await dbCache.urlSetEntry(id, [{ url: `https://example.test/${id}` }], { context })
}
assert.equal(await dbCache.urlGetEntry(100, context), null, 'oldest memory URL entry gets evicted')
assert.equal((await dbCache.urlGetEntry(369, context))?.urls[0], 'https://example.test/369', 'newest memory URL entry stays cached')
assert.equal(storage.size, 0, 'URL eviction never spills signed URLs to persistent storage')
assert.equal((await dbCache.getStats()).urlCache, 200, 'stats report the bounded in-memory URL cache')

console.log(`cache retention: ${passed} passed${process.exitCode ? ', 有失败' : ', 0 failed'}`)

// Exercise the real SQL budget statements with UTF-8 byte sizes and saved order.
const sql = new DatabaseSync(':memory:')
sql.exec('CREATE TABLE api_cache (key TEXT PRIMARY KEY, value TEXT, saved_at INTEGER); CREATE TABLE song_urls (song_id INTEGER PRIMARY KEY, urls TEXT, saved_at INTEGER)')
const insertApi = sql.prepare('INSERT INTO api_cache VALUES (?, ?, ?)')
insertApi.run('old', 'aaaa', 1)
insertApi.run('middle', '你好', 2)
insertApi.run('new', 'abc', 3)
insertApi.run('oversized', 'a'.repeat(10), 4)
sql.prepare(CACHE_PRUNE_SQL[0]).run(9, 9, 9)
assert.deepEqual(sql.prepare('SELECT key FROM api_cache ORDER BY saved_at').all().map(row => row.key), ['middle', 'new'])
sql.exec("INSERT INTO song_urls VALUES (1, '12345', 1), (2, '67890', 2)")
sql.prepare(CACHE_PRUNE_SQL[1]).run(5, 5, 5)
assert.deepEqual(sql.prepare('SELECT song_id FROM song_urls').all().map(row => row.song_id), [2])
sql.close()
await dbCache.clearAll()
assert.equal([...storage.keys()].some(key => key.startsWith('db_fallback_url_')), false, 'clear persistent cache includes legacy URL fallback')
assert.equal(await dbCache.urlGetEntry(369, context), null, 'clear wipes in-memory signed URL cache')
assert.equal((await dbCache.getStats()).urlCache, 0, 'stats reset after cache clear')
console.log('cache budgets: SQL byte eviction and fallback clearing passed')

// Concurrent trim requests share one sweep and a single trailing pass.
let sweepPasses = 0
let releaseSweep!: () => void
const clean = () => {
  sweepPasses++
  return sweepPasses === 1 ? new Promise<void>(resolve => { releaseSweep = resolve }) : Promise.resolve()
}
const firstSweep = trimCacheBudget(clean)
const secondSweep = trimCacheBudget(clean)
assert.equal(trimCacheBudget(clean), firstSweep)
assert.equal(secondSweep, firstSweep)
assert.equal(sweepPasses, 1, 'only one maintenance pass is active')
releaseSweep()
await Promise.all([firstSweep, secondSweep])
assert.equal(sweepPasses, 2, 'concurrent requests coalesce into one trailing pass')
await trimCacheBudget(clean)
assert.equal(sweepPasses, 3, 'a later explicit trim runs independently')
console.log('cache sweeps: serialized maintenance and coalesced follow-up passed')
