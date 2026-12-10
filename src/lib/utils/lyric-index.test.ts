import assert from 'node:assert/strict'
import { findActiveLyricIndex } from './lyrics.ts'
const times = [1, 3, 3, 5, 12]
for (const [position, expected] of [[0,-1],[1,0],[2,0],[3,2],[4,2],[5,3],[12,4],[999,4]] as const) {
  assert.equal(findActiveLyricIndex(times, position), expected)
}
assert.equal(findActiveLyricIndex([], 10), -1)
assert.equal(findActiveLyricIndex([3], 2), -1)
assert.equal(findActiveLyricIndex([3], 3), 0)
const long = Array.from({ length: 2000 }, (_, i) => i / 2)
for (let position = -1; position < 1001; position += .25) {
  assert.equal(findActiveLyricIndex(long, position), long.findLastIndex(time => time <= position))
}
console.log('lyric timeline binary lookup: boundaries, duplicates and seek equivalence passed')
