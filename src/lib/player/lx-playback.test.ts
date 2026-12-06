import assert from 'node:assert/strict'
import type { Song } from '../types/music.ts'
import { resolveLxPlayback, type LxPlaybackRunner } from './lx-playback.ts'
import { loadLxSources, saveLxSource, selectLxSource, setLxSourceEnabled, setLxSourceHosts } from './lx-sources.ts'

const data = new Map<string, string>()
let reads = 0
Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
  getItem: (key: string) => { reads++; return data.get(key) ?? null },
  setItem: (key: string, value: string) => data.set(key, value),
} })
const song: Song = { id: 42, providerId: 'netease', sourceId: 42, name: '测试', artists: [], durationMs: 0, coverUrl: '', ar: [], al: {}, dt: 0, picUrl: '' }
const run: LxPlaybackRunner = async (_source, request) => `https://example.com/${request.info.type}`
assert.equal(await resolveLxPlayback(song, 'standard', run), null)
saveLxSource({ id: 'one', url: 'https://example.test/source.js', script: '/**\n * @name 源\n */', initialization: { sources: { wy: { type: 'music', actions: ['musicUrl'], qualitys: ['128k', 'flac'] } } } })
setLxSourceEnabled('one', true)
selectLxSource('one')
assert.equal((await resolveLxPlayback(song, 'standard', run))?.url, 'https://example.com/128k')
const snapshot = loadLxSources()
reads = 0
assert.equal((await resolveLxPlayback(song, 'standard', run, { config: snapshot }))?.quality, '128k')
assert.equal(reads, 1, 'a supplied snapshot is read again only after asynchronous resolution')
await assert.rejects(resolveLxPlayback(song, 'exhigh', run), /不支持 320k/)
await assert.rejects(resolveLxPlayback(song, 'standard', async () => 'javascript:alert(1)'), /地址无效/)
await assert.rejects(resolveLxPlayback(song, 'standard', async () => await new Promise(() => {}), { timeoutMs: 100 }), /超时/)
const controller = new AbortController()
let called = false
const pending = resolveLxPlayback(song, 'standard', async () => { called = true; return await new Promise(() => {}) }, { signal: controller.signal })
controller.abort()
await assert.rejects(pending, { name: 'AbortError' })
assert.equal(called, false, 'cancelled requests do not start the runner')
const stale = resolveLxPlayback(song, 'standard', async () => { setLxSourceEnabled('one', false); return 'https://example.test/song' })
await assert.rejects(stale, /音源已更改/)
setLxSourceEnabled('one', true)
selectLxSource('one')
const permissionsChanged = resolveLxPlayback(song, 'standard', async () => { setLxSourceHosts('one', ['new.example.com']); return 'https://example.com/song' })
await assert.rejects(permissionsChanged, /音源已更改/)
console.log('LX playback resolution, timeout and cancellation: passed')
