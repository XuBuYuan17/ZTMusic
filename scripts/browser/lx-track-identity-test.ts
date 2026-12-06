import { downloadLxScript, runWebLxSource } from '../../src/lib/player/lx-web-runtime.ts'
import { parseLxScriptInfo } from '../../src/lib/player/lx-protocol.ts'
import { adaptNeteaseMusicInfo } from '../../src/lib/player/lx-music-info.ts'
import type { LxSourceRecord } from '../../src/lib/player/lx-sources.ts'
import type { Song } from '../../src/lib/types/music.ts'

const output = document.querySelector('#result')!
const sourceUrl = 'https://raw.githubusercontent.com/wangxanshen/lx-music-source/main/gdstudio-source.js'
const song: Song = {
  id: 186016, sourceId: 186016, providerId: 'netease', name: '晴天',
  artists: [{ id: 6452, name: '周杰伦' }], durationMs: 269000, coverUrl: '', ar: [], al: {}, dt: 269000, picUrl: '',
}
const wrong = { id: '3440441479', name: '晴天', artist: ['Jay'], source: 'netease' }
const cover = { id: '2668397359', name: '晴天 (原唱 周杰伦)', artist: ['RyaVocal'], source: 'netease' }
const original = { id: '186016', name: '晴天', artist: ['周杰伦'], source: 'netease' }
const actualFetch = globalThis.fetch

try {
  const script = await downloadLxScript(sourceUrl, AbortSignal.timeout(15000))
  const source: LxSourceRecord = { id: 'identity-test', url: sourceUrl, script, info: parseLxScriptInfo(script), declarations: {}, enabled: true, allowedHosts: ['music-api.gdstudio.xyz'] }
  const request = { source: 'wy', action: 'musicUrl', info: { type: '128k', musicInfo: adaptNeteaseMusicInfo(song).musicInfo } } as const
  let includeOriginal = false
  let requestedId = ''
  globalThis.fetch = (async (input, init) => {
    const url = new URL(String(input))
    if (url.hostname !== 'music-api.gdstudio.xyz') return actualFetch(input, init)
    if (url.searchParams.get('types') === 'search') return Response.json(includeOriginal ? [wrong, original, cover] : [wrong, cover])
    if (url.searchParams.get('types') === 'url') {
      requestedId = url.searchParams.get('id') || ''
      return Response.json({ url: 'https://example.com/identity-test.mp3' })
    }
    return new Response('', { status: 404 })
  }) as typeof fetch

  let blocked = false
  try { await runWebLxSource(source, request, AbortSignal.timeout(15000)) }
  catch (error) { blocked = error instanceof Error && error.message.includes('不包含当前歌曲') }
  if (!blocked) throw new Error('wrong-song search was not blocked')
  includeOriginal = true
  const result = await runWebLxSource(source, request, AbortSignal.timeout(15000))
  if (requestedId !== '186016' || result !== 'https://example.com/identity-test.mp3') throw new Error('exact match was not preserved')
  globalThis.fetch = actualFetch
  let liveResult = 'live source returned a URL after matching the song ID; audio was not tested'
  try { await runWebLxSource(source, request, AbortSignal.timeout(15000)) }
  catch (error) {
    liveResult = error instanceof Error && error.message.includes('不包含当前歌曲')
      ? 'live search lacked the song ID and was blocked'
      : 'live source unavailable or returned an error'
  }
  output.textContent = `PASS: GitHub source identity regression (mock API responses); ${liveResult}.`
} catch (error) {
  output.textContent = `FAIL: ${error instanceof Error ? error.message : String(error)}`
} finally { globalThis.fetch = actualFetch }
