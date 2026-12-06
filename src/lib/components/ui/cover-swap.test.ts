/**
 * 封面换图状态机自检。
 * 跑法：node src/lib/components/ui/cover-swap.test.ts
 */
import assert from 'node:assert/strict'
import { coverOnLoaded, coverOnSettled, coverOnSlot, coverOnSource, initialCoverSwap, type CoverSwap } from './cover-swap.ts'

const A = 'https://p1.example/a.jpg?param=320y320'
const B = 'https://p1.example/b.jpg?param=320y320'

// 同一地址重复给：状态不变，不会反复闪动画
let s: CoverSwap = coverOnLoaded(coverOnSource(initialCoverSwap, A), A)
assert.deepEqual({ shown: s.shown, base: s.base }, { shown: A, base: '' }, 'first load shows the cover without a base layer')
assert.equal(coverOnSource(s, A), s, 'same url keeps the same state object')

// 新地址：旧图先留作底图，加载完成后溶解
s = coverOnSource(s, B)
assert.equal(s.base, A, 'the previous cover stays underneath')
assert.equal(s.shown, A, 'shown stays until the new image is ready')
// 幂等：$effect 里读自己写自己，重复调用必须返回同一个对象（否则会无限重跑）
assert.equal(coverOnSource(s, B), s, 'staging the base layer is idempotent')
const stableSlot: CoverSwap = { shown: A, base: '', dissolving: false }
assert.equal(coverOnSlot(stableSlot, A), stableSlot, 'slot bookkeeping is idempotent too')
s = coverOnLoaded(s, B)
assert.deepEqual({ shown: s.shown, base: s.base, dissolving: s.dissolving }, { shown: B, base: A, dissolving: true }, 'new cover dissolves over the old one')
s = coverOnSettled(s)
assert.deepEqual({ base: s.base, dissolving: s.dissolving }, { base: '', dissolving: false }, 'the base layer is dropped after the animation')

// 首图没有底图：不播动画
let first: CoverSwap = coverOnLoaded(initialCoverSwap, A)
assert.equal(first.dissolving, false, 'the very first cover never dissolves')

// 换了歌单（槽位变化）：不留上一张卡片的图
let other: CoverSwap = coverOnSlot({ shown: A, base: '', dissolving: false }, B)
assert.deepEqual({ shown: other.shown, base: other.base }, { shown: B, base: '' }, 'switching playlist drops the previous cover')

// 空地址（缺图）：不动状态，交给占位块
const same = coverOnSource({ shown: A, base: '', dissolving: false }, '')
assert.equal(same.shown, A, 'a missing cover keeps the last known image')

console.log('cover swap state machine: base layer, dissolve and slot switch passed')
