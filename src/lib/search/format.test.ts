import assert from 'node:assert/strict'
import { LONG_AUDIO_MS, formatSearchDuration, isLongAudio } from './format.ts'
import { highlightParts } from './highlight.ts'

assert.equal(formatSearchDuration(214000), '3:34')
assert.equal(formatSearchDuration(142975000), '39:42:55')
assert.equal(formatSearchDuration(0), '—')
assert.equal(isLongAudio(LONG_AUDIO_MS), false)
assert.equal(isLongAudio(LONG_AUDIO_MS + 1), true)
assert.equal(isLongAudio(4 * 60 * 1000), false)

assert.deepEqual(highlightParts('超重低音8D环绕音响测试', '测试'), [
  { text: '超重低音8D环绕音响', match: false },
  { text: '测试', match: true },
])
assert.deepEqual(highlightParts('Test ME test', 'test'), [
  { text: 'Test', match: true },
  { text: ' ME ', match: false },
  { text: 'test', match: true },
])
assert.deepEqual(highlightParts('a.b(c)', 'b('), [{ text: 'a.', match: false }, { text: 'b(', match: true }, { text: 'c)', match: false }])
assert.deepEqual(highlightParts('no match', ''), [{ text: 'no match', match: false }])

console.log('search format and highlight: assertions passed')
