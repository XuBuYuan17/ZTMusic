import assert from 'node:assert/strict'
import { clearSearchHistory, forgetSearch, readSearchHistory, rememberSearch } from './history.ts'

const values = new Map<string, string>()
globalThis.localStorage = {
  getItem: key => values.get(key) ?? null,
  setItem: (key, value) => { values.set(key, value) },
  removeItem: key => { values.delete(key) },
} as Storage

assert.deepEqual(readSearchHistory(), [])
let history = rememberSearch('红昭愿', [])
assert.deepEqual(history, ['红昭愿'])
history = rememberSearch('  ', history)
assert.deepEqual(history, ['红昭愿'], '空关键词不入历史')
history = rememberSearch('晴天', history)
assert.deepEqual(history, ['晴天', '红昭愿'])
history = rememberSearch('红昭愿', history)
assert.deepEqual(history, ['红昭愿', '晴天'], '重复搜索提到最前')
for (let i = 0; i < 12; i++) history = rememberSearch(`kw${i}`, history)
assert.equal(history.length, 8, '历史最多保留 8 条')
assert.deepEqual(readSearchHistory(), history, '落盘与内存一致')
assert.deepEqual(forgetSearch('kw11', history).includes('kw11'), false)
assert.deepEqual(clearSearchHistory(), [])
assert.deepEqual(readSearchHistory(), [])
console.log('search history: dedupe, cap, delete and clear passed')
