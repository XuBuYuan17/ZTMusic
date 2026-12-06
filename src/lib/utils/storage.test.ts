/**
 * storage quota fallback self-check.
 * Run: node src/lib/utils/storage.test.ts
 * Status code: 0 = pass, 1 = fail.
 */

let QUOTA_CHARS = 4000
const store = new Map<string, string>()

function totalChars(): number {
  let total = 0
  for (const [key, value] of store) total += key.length + value.length
  return total
}

globalThis.localStorage = {
  get length() { return store.size },
  key: (index: number) => [...store.keys()][index] ?? null,
  getItem: (key: string) => store.get(key) ?? null,
  setItem(key: string, value: string) {
    const previous = store.get(key)
    if (previous !== undefined) store.delete(key)
    if (totalChars() + key.length + String(value).length > QUOTA_CHARS) {
      if (previous !== undefined) store.set(key, previous)
      throw new Error('QuotaExceededError')
    }
    store.set(key, String(value))
  },
  removeItem: (key: string) => { store.delete(key) },
  clear: () => { store.clear() },
} as unknown as Storage

const { setStorage, getStorage } = await import('./storage.ts')
const { writeCache, readCache, getCacheStats } = await import('./cache.ts')
export {}

let passed = 0
let failed = 0

function assertEqual(actual: unknown, expected: unknown, msg: string) {
  if (actual === expected) passed++
  else {
    console.error(`FAIL: ${msg} — expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`)
    failed++
  }
}

// 配额塞满接口缓存后，设置仍然要能写进去（直接用 store 塞满，模拟历史遗留的超额数据）
store.set('ncm_cache:a', 'x'.repeat(2000))
store.set('ncm_cache:b', 'x'.repeat(2000))
assertEqual(store.size, 2, 'cache entries fill the quota')
setStorage('layout_mode', 'auto')
assertEqual(getStorage('layout_mode'), 'auto', 'settings survive a full quota by evicting cache')
assertEqual(store.has('ncm_cache:a'), false, 'evicted cache entry drops out')
assertEqual(store.has('ncm_cache:b'), false, 'all disposable cache entries are evicted together')

// 用户数据不被牺牲
store.clear()
store.set('liked_songs', 'keep-me')
setStorage('ncm_cache:c', 'x'.repeat(5000))
setStorage('theme', 'dark')
assertEqual(getStorage('liked_songs'), 'keep-me', 'user data is never evicted')
assertEqual(getStorage('theme'), 'dark', 'settings still write after a failed cache write')

// 超大响应直接不缓存
store.clear()
writeCache('playlist:big', { list: 'x'.repeat(200_000) }, 60_000)
assertEqual(store.size, 0, 'oversized payloads are not cached')

// 正常尺寸照常缓存
store.clear()
writeCache('playlist:small', { list: [1, 2, 3] }, 60_000)
assertEqual(store.size > 0, true, 'normal payloads still cache')

// 总容量预算：条数没超但总量超了，按 LRU 淘汰最旧条目
QUOTA_CHARS = 5_000_000
store.clear()
for (let index = 0; index < 12; index += 1) writeCache(`bulk:${index}`, { list: 'x'.repeat(150_000) }, 600_000)
const budgetStats = getCacheStats()
assertEqual(budgetStats.bytes <= 1_200_000, true, 'cache stays inside the total budget')
assertEqual(budgetStats.entries < 12, true, 'oldest entries are evicted to stay in budget')
assertEqual(readCache('bulk:11', { allowExpired: true }) !== null, true, 'newest entry survives eviction')
assertEqual(readCache('bulk:0', { allowExpired: true }), null, 'oldest entry is gone')

console.log(`\nstorage: ${passed} passed, ${failed} failed`)
process.exitCode = failed ? 1 : 0
