import assert from 'node:assert/strict'
import { BILI_LIBRARY_CHANGE, createBiliFolder, dealBiliVideo, deleteBiliFolder, biliCover, visibleBiliFolders } from './bilibili-library.ts'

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
let changed = 0
let fail = false
events.addEventListener(BILI_LIBRARY_CHANGE, () => changed++)
const originalFetch = globalThis.fetch
globalThis.fetch = async (input, init) => {
  requests.push({ url: String(input), body: JSON.parse(String(init?.body)) })
  return new Response(JSON.stringify(fail ? { error: 'denied' } : {}), { status: fail ? 403 : 200 })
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
  fail = true
  assert.deepEqual(await deleteBiliFolder(1), { ok: false, message: 'denied' })
  assert.equal(changed, 3, 'failed writes never announce a successful collection change')
} finally { globalThis.fetch = originalFetch }
