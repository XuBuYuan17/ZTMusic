import assert from 'node:assert/strict'
import { csrfOf, folderIds } from './bilibili-preview.mjs'

// 写接口的 csrf 必须从 cookie 里取，取不到就不能发请求
assert.equal(csrfOf('SESSDATA=abc; bili_jct=deadBEEF12; DedeUserID=1'), 'deadBEEF12')
assert.equal(csrfOf('bili_jct=abc123'), 'abc123')
assert.equal(csrfOf('SESSDATA=abc'), '')
assert.equal(csrfOf('bili_jct='), '')
assert.equal(csrfOf('bili_jct=has space'), '')
assert.equal(csrfOf(null), '')

// 收藏夹 id 只留正整数，去重，超量直接拒绝
assert.deepEqual(folderIds(undefined), [])
assert.deepEqual(folderIds(12), [12])
assert.deepEqual(folderIds([12, '12', 0, -3, 1.5, 'x', 7]), [12, 7])
assert.throws(() => folderIds(Array.from({ length: 21 }, (_, i) => i + 1)), /收藏夹数量过多/)

console.log('Bilibili preview: csrf 提取与收藏夹 id 校验通过')
