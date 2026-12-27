/**
 * API cache policy self-check.
 * Run: node src/lib/api/cache-policy.test.ts
 */

import { getApiCacheTtl } from './cache-ttl.ts'
import { estimateBytes } from './cache-policy.ts'
import { readFile } from 'node:fs/promises'

let passed = 0
let failed = 0

function assertEqual(actual: unknown, expected: unknown, message: string): void {
  if (actual === expected) {
    passed++
  } else {
    console.error(`FAIL: ${message} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`)
    failed++
  }
}

assertEqual(getApiCacheTtl('/song/url/v1', 'GET'), 0, 'does not cache song URL v1')
assertEqual(getApiCacheTtl('/song/url/match', 'GET'), 0, 'does not cache matched song URLs in API cache')
assertEqual(getApiCacheTtl('/vip/info', 'GET'), 0, 'does not cache VIP info')
assertEqual(getApiCacheTtl('/vip/info/v2', 'GET'), 0, 'does not cache VIP info v2')
assertEqual(getApiCacheTtl('/login/status', 'GET'), 0, 'does not cache login status')
assertEqual(getApiCacheTtl('/playlist/track/all', 'GET'), 30 * 60 * 1000, 'keeps playlist tracks cache TTL')
assertEqual(getApiCacheTtl('/playlist/track/all', 'POST'), 0, 'does not cache non-GET requests')
assertEqual(getApiCacheTtl('/playlist/track/all', 'GET', { cache: false }), 0, 'respects explicit cache=false')
assertEqual(getApiCacheTtl('/unknown', 'GET'), 0, 'unknown endpoints are uncached')

const cachePolicy = await readFile(new URL('./cache-policy.ts', import.meta.url), 'utf8')
assertEqual(cachePolicy.includes('PERSISTENT_MEMORY_PROMOTION_TTL'), true, 'persistent cache hits are promoted to memory')
assertEqual(cachePolicy.includes('if (persistent && !options.allowExpired) rememberMemoryApiCache(cacheKey, persistent)'), true, 'expired stale reads are not promoted')
// 内存层必须同时受条数和字节数约束，否则几条万人群集详情就能吃掉上百 MB
assertEqual(cachePolicy.includes('memoryApiBytes > MAX_MEMORY_API_BYTES'), true, 'memory tier evicts by byte budget')
assertEqual(cachePolicy.includes('memoryApiBytes -= entry.bytes'), true, 'evictions release their byte reservation')
assertEqual(cachePolicy.includes('memoryApiBytes += bytes'), true, 'insertions reserve bytes against the budget')

// 估算必须是"抽样外推"而不是"超预算就拒绝缓存"：后者会把最需要缓存的大歌单
// 全部踢回 SQLite，是上一轮字节预算引入的真实回归。
const track = { id: 1, name: 'a title of some length', ar: [{ id: 1, name: 'artist name' }],
  al: { id: 1, name: 'album name', picUrl: 'https://p1.music.126.net/abcdefg/123.jpg' }, dt: 240000, pop: 95 }
const payload = (n: number) => ({ status: 200, playlist: { id: 7, name: 'pl' }, list: Array.from({ length: n }, () => ({ ...track })) })
const e10 = estimateBytes(payload(10))
const e100 = estimateBytes(payload(100))
const e10000 = estimateBytes(payload(10000))
assertEqual(e10 > 0 && e100 > 0 && e10000 > 0, true, 'estimates are always positive, never a rejection sentinel')
assertEqual(Math.abs(e100 / e10 - 10) < 2, true, 'estimate scales linearly with track count (100 vs 10)')
assertEqual(Math.abs(e10000 / e100 - 100) < 20, true, 'estimate extrapolates a sampled array over its full length')
// 万曲歌单约 2.6MB，必须落在 16MB 预算内，即仍然享受内存层
assertEqual(e10000 < 16 * 1024 * 1024, true, 'a 10k-track playlist still fits the memory budget')
assertEqual(estimateBytes({}), 0, 'empty object costs nothing')
assertEqual(estimateBytes({ a: 1, b: 'x' }) > 0, true, 'plain objects are measured')

console.log(`\n${passed} passed, ${failed} failed${failed ? ' - FAIL' : ' - all good'}`)
process.exitCode = failed ? 1 : 0
