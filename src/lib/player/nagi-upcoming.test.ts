import assert from 'node:assert/strict'
import { knownUpcomingIndices } from './nagi-upcoming.ts'

// Sequential modes wrap around and never include the current track.
assert.deepEqual(knownUpcomingIndices(5, 1, 'list', null), [2, 3, 4])
assert.deepEqual(knownUpcomingIndices(5, 4, 'list', null), [0, 1, 2])
assert.deepEqual(knownUpcomingIndices(2, 0, 'list', null), [1])
assert.deepEqual(knownUpcomingIndices(1, 0, 'list', null), [])
assert.deepEqual(knownUpcomingIndices(5, 2, 'repeat', null), [2])

// Shuffle with a committed position reads the remainder of the round.
assert.deepEqual(knownUpcomingIndices(5, 3, 'shuffle', { order: [3, 0, 4, 1, 2], position: 0 }), [0, 4, 1])
assert.deepEqual(knownUpcomingIndices(5, 1, 'shuffle', { order: [3, 0, 4, 1, 2], position: 3 }), [2])

// Freshly generated round (position -1): the next track is already order[0].
assert.deepEqual(knownUpcomingIndices(5, 2, 'shuffle', { order: [4, 0, 1, 3, 2], position: -1 }), [4, 0, 1])
assert.deepEqual(knownUpcomingIndices(5, 4, 'shuffle', { order: [4, 0, 1, 3, 2], position: -1 }), [])

// Unknown / stale shuffle state is never guessed.
assert.deepEqual(knownUpcomingIndices(5, 2, 'shuffle', { order: [], position: -1 }), [])
assert.deepEqual(knownUpcomingIndices(5, 2, 'shuffle', { order: [0, 1, 2], position: 1 }), [])
assert.deepEqual(knownUpcomingIndices(5, 2, 'shuffle', { order: [3, 0, 4, 1, 2], position: 0 }), [])
assert.deepEqual(knownUpcomingIndices(5, 2, 'shuffle', null), [])

// Invalid current index.
assert.deepEqual(knownUpcomingIndices(5, -1, 'list', null), [])
assert.deepEqual(knownUpcomingIndices(5, 5, 'list', null), [])

// Read-only contract.
const state = { order: [4, 0, 1, 3, 2], position: -1 }
knownUpcomingIndices(5, 2, 'shuffle', state)
assert.deepEqual(state, { order: [4, 0, 1, 3, 2], position: -1 })

console.log('nagi upcoming: sequential, repeat, committed and freshly generated shuffle rounds passed')
