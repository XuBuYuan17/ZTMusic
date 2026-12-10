import assert from 'node:assert/strict'
import { editBiliFolder, loadBiliFolderInfo, biliFavoriteChanges, loadBiliMembership, BILI_LIBRARY_CHANGE, createBiliFolder, dealBiliVideo, deleteBiliFolder, biliCover, visibleBiliFolders } from './bilibili-library.ts'

assert.equal(biliCover('http://i1.hdslb.com/bfs/archive/a.jpg'), 'https://i1.hdslb.com/bfs/archive/a.jpg')
assert.equal(biliCover('//i2.hdslb.com/bfs/archive/b.jpg'), 'https://i2.hdslb.com/bfs/archive/b.jpg')
assert.equal(biliCover('https://i0.hdslb.com/bfs/archive/c.jpg'), 'https://i0.hdslb.com/bfs/archive/c.jpg')
assert.equal(biliCover('https://evil.example/a.jpg'), '')
assert.equal(biliCover('https://i3.hdslb.com/a.jpg'), '')
assert.equal(biliCover('javascript:alert(1)'), '')
assert.equal(biliCover(undefined), '')

const folders = [{ id: 1, title: 'a', count: 1 }, { id: 2, title: 'b', count: 2 }]
assert.deepEqual(visibleBiliFolders(folders, []).map(f => f.id), [1, 2])
assert.deepEqual(visibleBiliFolders(folders, [1]).map(f => f.id), [2])
console.log('Bilibili library: cover allowlist and folder visibility passed')

// Exercise the actual transport mapping and success-only invalidation without changing any live account.
const events = new EventTarget()
globalThis.window = Object.assign(events, { location: { hostname: 'localhost' } }) as unknown as Window & typeof globalThis
const requests: { url: string; body: unknown }[] = []
const membership = [{ id: 1, title: 'a', count: 2, selected: true }, { id: 2, title: 'b', count: 0, selected: false }, { id: 3, title: 'c', count: 1, selected: true }]
assert.deepEqual(biliFavoriteChanges(membership, new Set([2, 3])), { add: [2], del: [1] })
assert.deepEqual(biliFavoriteChanges(membership, new Set([1, 3])), { add: [], del: [] })
assert.deepEqual(biliFavoriteChanges(membership, new Set(), { from: 1, to: 3 }), { add: [], del: [1] })
assert.deepEqual(biliFavoriteChanges(membership, new Set(), { from: 1, to: 2 }), { add: [2], del: [1] })
assert.deepEqual(biliFavoriteChanges(membership, new Set(), { from: 2, to: 3 }), { add: [], del: [] })
const info = { id: 1, title: 'a', intro: '原简介', privacy: true, cover: 'https://i0.hdslb.com/a.jpg' }
let changed = 0
let fail = false
events.addEventListener(BILI_LIBRARY_CHANGE, () => changed++)
const originalFetch = globalThis.fetch
globalThis.fetch = async (input, init) => {
  requests.push({ url: String(input), body: JSON.parse(String(init?.body)) })
  return new Response(JSON.stringify(fail ? { error: 'denied' } : String(input).endsWith('/session') ? { status: 'success' } : String(input).endsWith('/fav-membership') ? membership : String(input).endsWith('/fav-info') ? info : {}), { status: fail ? 403 : 200 })
}
try {
  assert.deepEqual(await createBiliFolder('测试', true), { ok: true })
  assert.deepEqual(await dealBiliVideo('BV1234567890', [2], [1]), { ok: true })
  assert.deepEqual(await deleteBiliFolder(2), { ok: true })
  assert.deepEqual(requests, [
    { url: '/__bili_preview/fav-create', body: { title: '测试', privacy: true } },
    { url: '/__bili_preview/fav-deal', body: { bvid: 'BV1234567890', add: [2], del: [1] } },
    { url: '/__bili_preview/fav-delete', body: { folder: 2 } },
  ])
  assert.equal(changed, 3)
  assert.deepEqual(await loadBiliMembership('BV1234567890'), { status: 'ok', value: membership })
  assert.deepEqual(requests.slice(-2), [{ url: '/__bili_preview/session', body: {} }, { url: '/__bili_preview/fav-membership', body: { bvid: 'BV1234567890' } }])
  assert.deepEqual(await loadBiliFolderInfo(1), { status: 'ok', value: info })
  assert.deepEqual(await editBiliFolder(1, '新名称', info.intro, info.privacy), { ok: true })
  assert.deepEqual(requests.at(-1), { url: '/__bili_preview/fav-edit', body: { folder: 1, title: '新名称', intro: '原简介', privacy: true } })
  assert.equal(changed, 4)
  fail = true
  assert.deepEqual(await deleteBiliFolder(1), { ok: false, message: 'denied' })
  assert.equal(changed, 4, 'failed writes never announce a successful collection change')
} finally { globalThis.fetch = originalFetch }
