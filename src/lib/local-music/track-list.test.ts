import assert from 'node:assert/strict'
import { audioFormatLabel, isLosslessFormat, selectLocalTracks, sourceLabel, webDavHost } from './track-list.ts'

const base = {
  source: 'local' as const,
  ar: [{ id: 'a1', name: '歌手甲' }],
  al: { id: 'al1', name: '专辑一' },
  dt: 0,
  picUrl: '',
  addedAt: 1,
}

const tracks = [
  { ...base, id: '1', name: 'Beta', fileName: 'beta.flac', ar: [{ id: 'a1', name: 'Zed' }] },
  { ...base, id: '2', name: 'Alpha', fileName: 'alpha.mp3', ar: [{ id: 'a2', name: 'Alpha Singer' }] },
  { ...base, id: '3', name: 'Remote Song', fileName: 'remote.m4a', source: 'webdav' as const, ar: [{ id: 'a3', name: 'Beta Band' }], remoteUrl: 'https://dav.example.com/music/remote.m4a', webdavBaseUrl: 'https://dav.example.com/', mime: 'audio/mp4', fileSize: 0, webdavId: 'w1' },
]

assert.deepEqual(selectLocalTracks(tracks, 'all', '', 'recent').map((t) => t.id), ['1', '2', '3'])
assert.deepEqual(selectLocalTracks(tracks, 'webdav', '', 'recent').map((t) => t.id), ['3'])
assert.deepEqual(selectLocalTracks(tracks, 'local', '', 'recent').map((t) => t.id), ['1', '2'])
assert.deepEqual(selectLocalTracks(tracks, 'all', '远程', 'recent').map((t) => t.id), [])
assert.deepEqual(selectLocalTracks(tracks, 'all', 'remote', 'recent').map((t) => t.id), ['3'])
assert.deepEqual(selectLocalTracks(tracks, 'all', 'alpha singer', 'recent').map((t) => t.id), ['2'])
assert.deepEqual(selectLocalTracks(tracks, 'all', '', 'name').map((t) => t.id), ['2', '1', '3'])
assert.deepEqual(selectLocalTracks(tracks, 'all', '', 'artist').map((t) => t.id), ['2', '3', '1'])
assert.equal(audioFormatLabel(tracks[0]!), 'FLAC')
assert.equal(audioFormatLabel(tracks[2]!), 'M4A')
assert.equal(audioFormatLabel({ name: 'no-extension', mime: 'audio/flac' }), 'FLAC')
assert.equal(isLosslessFormat('FLAC'), true)
assert.equal(isLosslessFormat('MP3'), false)
assert.equal(sourceLabel(tracks[2]!), '云端')
assert.equal(sourceLabel(tracks[1]!), '本机')
assert.equal(webDavHost('https://dav.example.com/music/'), 'dav.example.com')
assert.equal(webDavHost('not a url'), 'not a url')

console.log('local track list: 16 assertions passed')
