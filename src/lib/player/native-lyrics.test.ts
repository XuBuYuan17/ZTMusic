import assert from 'node:assert/strict'
import { nativeLyricKey, nativeLyricPayload } from './native-lyrics.ts'

assert.equal(nativeLyricKey('online', 123), 'netease:123')
assert.equal(nativeLyricKey(undefined, 123), 'netease:123')
assert.equal(nativeLyricKey('bilibili', 'BV1234567890'), 'bilibili:BV1234567890')
assert.notEqual(nativeLyricKey('local', 123), nativeLyricKey('online', 123))
assert.equal(nativeLyricKey('webdav', 'a'), 'webdav:a')
const data = nativeLyricPayload('netease:123', [
  { time: 2.5, text: 'second', translation: '译文' },
  { time: 0, text: 'first', translation: '' },
  { time: Infinity, text: 'invalid', translation: '' },
  { time: 1, text: ' ', translation: '' },
], -.5, false)
assert.deepEqual(data.lines, [{ at: -500, text: 'first', translation: '' }, { at: 2000, text: 'second', translation: '译文' }])
assert.equal(nativeLyricPayload('local:1', [], 0, true).instrumental, true)
assert.throws(() => nativeLyricPayload('netease:1', Array.from({ length: 200 }, (_, i) => ({ time: i, text: '歌'.repeat(1000), translation: '' })), 0, false), /too large/)
console.log('Native lyric payload: source identity, offsets, ordering, validation and size limit passed')
