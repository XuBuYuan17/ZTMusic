import assert from 'node:assert/strict'
import { interpolatePlaybackTime, progressPercent } from './progress-motion.ts'

assert.equal(progressPercent(50, 200), 25)
assert.equal(progressPercent(250, 200), 100)
assert.equal(progressPercent(50, 0), 0)
assert.equal(progressPercent(Number.NaN, 200), 0)
assert.equal(progressPercent(Infinity, 200), 0)
assert.equal(progressPercent(50, Infinity), 0)

assert.equal(interpolatePlaybackTime(10, 500, true, 180), 10.5)
assert.equal(interpolatePlaybackTime(179.8, 500, true, 180), 180)
assert.equal(interpolatePlaybackTime(10, 500, false, 180), 10)
assert.equal(interpolatePlaybackTime(10, -500, true, 180), 10)
assert.equal(interpolatePlaybackTime(10, 500, true, 0), 10.5)
assert.equal(interpolatePlaybackTime(Infinity, 500, true, 180), 0.5)
assert.equal(interpolatePlaybackTime(10, Infinity, true, 180), 10)
assert.equal(interpolatePlaybackTime(10, 500, true, Infinity), 10.5)

console.log('progress motion: pure interpolation and bounds passed')
