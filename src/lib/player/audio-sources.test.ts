import assert from 'node:assert/strict'
import { resolveAudioSources, type AudioSourceProvider } from './audio-sources.ts'
import type { Song } from '../types/music.ts'

const track = { id: 42, providerId: 'netease', sourceId: 42 } as Song
const make = (id: string, resolve: AudioSourceProvider['resolve']): AudioSourceProvider => ({ id, name: id, capabilities: ['resolve'], resolve })
const missing = make('first', async () => null)
const valid = make('second', async (song, ref) => {
  assert.equal(song.id, 42)
  assert.equal(ref?.resourceId, 'BV-test')
  return { url: 'https://media.example/audio' }
})
const refs = [{ provider: 'second', resourceId: 'BV-test' }]
assert.deepEqual(await resolveAudioSources(track, [missing, missing, valid], refs, new AbortController().signal), {
  provider: 'second', url: 'https://media.example/audio', failures: [{ provider: 'first', reason: 'unavailable' }],
})
assert.deepEqual(await resolveAudioSources(track, [make('bad', async () => ({ url: 'http://example.com/' }))], [], new AbortController().signal), { failures: [{ provider: 'bad', reason: 'failed' }] })
const abort = new AbortController()
await assert.rejects(resolveAudioSources(track, [make('slow', async () => { abort.abort(); return { url: 'https://media.example/' } }), valid], refs, abort.signal), { name: 'AbortError' })
console.log('Audio source resolution: ordered fallback, deduplication, URL validation and cancellation passed')
