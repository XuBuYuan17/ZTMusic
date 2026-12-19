/**
 * 喜欢的歌单回源自检：refresh 必须绕过旧缓存，并把新结果写回同一个缓存键，
 * 否则追随默认缓存的下一次调用又会把旧歌单读回来。
 */
import assert from 'node:assert/strict'

const store = new Map<string, string>()
globalThis.localStorage = {
  getItem: (key: string) => store.get(key) ?? null,
  setItem: (key: string, value: string) => { store.set(key, String(value)) },
  removeItem: (key: string) => { store.delete(key) },
} as unknown as Storage

let fetches: string[] = []
let version = 1
const originalFetch = globalThis.fetch
globalThis.fetch = (async (url: unknown) => {
  fetches.push(String(url))
  return {
    ok: true,
    status: 200,
    json: async () => version === 1
      ? { code: 200, playlist: { id: 99, trackIds: [{ id: 1 }] } }
      : { code: 200, playlist: { id: 99, trackIds: [{ id: 1 }, { id: 2 }] } },
  } as unknown as Response
}) as typeof fetch

const { ncm } = await import('./client.ts')
const { apiSession } = await import('./session.ts')
apiSession.setBase('https://api.test')
apiSession.setCookie('MUSIC_A_T=aaa')

fetches = []
const first = await ncm.playlistDetail(99)
assert.equal((first as { playlist: { trackIds: unknown[] } }).playlist.trackIds.length, 1)
version = 2
await ncm.playlistDetail(99)
assert.equal(fetches.length, 1, 'playlist detail stays cached by default')

const fresh = await ncm.playlistDetail(99, { refresh: true })
assert.equal(fetches.length, 2, 'refresh bypasses the cached playlist detail')
assert.equal((fresh as { playlist: { trackIds: unknown[] } }).playlist.trackIds.length, 2)

fetches = []
const afterRefresh = await ncm.playlistDetail(99)
assert.equal(fetches.length, 0, 'refreshed detail replaces the canonical cache entry')
assert.equal((afterRefresh as { playlist: { trackIds: unknown[] } }).playlist.trackIds.length, 2)

fetches = []
await ncm.playlistTracks(99, 24, 0, { refresh: true })
assert.equal(fetches.length, 1, 'playlist tracks refresh bypasses the cached page')
const tracksUrl = new URL(fetches[0]!)
assert.equal(tracksUrl.searchParams.get('limit'), '24')
assert.equal(tracksUrl.searchParams.get('offset'), '0')

globalThis.fetch = originalFetch
console.log('playlist refresh: bypass and canonical cache replacement passed')
