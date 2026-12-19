import assert from 'node:assert/strict'
import { cachedCover, coverUrl, normalizeImageUrl, rememberLoadedCover, preloadCover } from './image.ts'

const source = 'http://p1.music.126.net/example.jpg?token=1'
const normalized = normalizeImageUrl(source)
const small = coverUrl(source, 120)
const medium = coverUrl(source, 400)
const large = coverUrl(source, 640)

assert.ok(normalized.startsWith('https://'))
assert.ok(normalized.startsWith('https://p1.music.126.net/'), 'equivalent NetEase image CDN hosts use one stable URL')
const malformedTransform = new URL('https://p3.music.126.net/example.jpg?token=1&imageView=1&thumbnail=800y800&enlarge=1%7CimageView%3D1&watermark=&type=1&image=opaque&dx=0&dy=0')
const normalizedTransform = new URL(normalizeImageUrl(malformedTransform.href))
assert.deepEqual([...normalizedTransform.searchParams.keys()], ['token'], 'NetEase image transforms are removed while unrelated parameters remain')
const transformedCover = new URL(coverUrl(malformedTransform.href, 360))
assert.equal(transformedCover.searchParams.get('token'), '1')
assert.equal(transformedCover.searchParams.get('param'), '360y360')
assert.equal(transformedCover.searchParams.has('image'), false, 'cover sizing does not retain stale CDN transform parameters')
assert.equal(new URL(normalizeImageUrl('https://p1.music.126.net/example.jpg?image=opaque')).searchParams.get('image'), 'opaque', 'unrelated NetEase query parameters remain intact')
rememberLoadedCover(source, medium, 400)
assert.deepEqual(cachedCover(source), { url: medium, size: 400 })
assert.deepEqual(cachedCover(small), { url: medium, size: 400 }, 'different param sizes share one cover identity')
rememberLoadedCover(source, small, 120)
assert.deepEqual(cachedCover(source), { url: medium, size: 400 }, 'a smaller load cannot downgrade the cached cover')
rememberLoadedCover(source, large, 640)
assert.deepEqual(cachedCover(source), { url: large, size: 640 }, 'a decoded larger cover upgrades the reusable source')

console.log('progressive cover cache: normalized identity, reuse and upgrades passed')

let requests = 0
const pending: Array<() => void> = []
globalThis.Image = class {
  onload: (() => void) | null = null
  set src(_url: string) { requests++; pending.push(() => this.onload?.()) }
} as unknown as typeof Image
assert.equal(await preloadCover(source, 400), large, 'already loaded larger cover is reused')
assert.equal(requests, 0)
const upgraded = preloadCover(source, 800)
assert.equal(preloadCover(source, 800), upgraded, 'same target shares in-flight request')
assert.equal(requests, 1)
pending.shift()!()
assert.equal(await upgraded, coverUrl(source, 800))
assert.equal(await preloadCover(source, 800), coverUrl(source, 800))
assert.equal(requests, 1, 'settled preload is not repeated')
console.log('cover preloading: warm cache, upgrades and in-flight deduplication passed')
