import assert from 'node:assert/strict'
import { navMorphFrame, navIconFrame } from './nav-geometry.ts'

const viewport = { width: 390, height: 844 }
const target = { left: 10, top: 100, width: 370, height: 736 }
const classic = { left: 0, top: 780, width: 390, height: 64 }
const floating = { left: 16, top: 756, width: 358, height: 60 }
assert.equal(navMorphFrame(0, classic, target, viewport, 0, 20, false).clipPath, 'inset(780px 0px 0px 0px round 0px 0px 0px 0px)')
assert.equal(navMorphFrame(0, floating, target, viewport, 30, 20, true).clipPath, 'inset(756px 16px 28px 16px round 30px 30px 30px 30px)')
assert.equal(navMorphFrame(1, floating, target, viewport, 30, 20, true).clipPath, 'inset(100px 10px 8px 10px round 20px 20px 20px 20px)')
assert.equal(navMorphFrame(1, classic, target, viewport, 0, 20, false).clipPath, 'inset(100px 10px 8px 10px round 20px 20px 0px 0px)')
assert.equal(navMorphFrame(.5, floating, target, viewport, 30, 20, true).clipPath, 'inset(428px 13px 18px 13px round 25px 25px 25px 25px)')
assert.equal(navMorphFrame(0, classic, target, viewport, 0, 20, false).bodyOpacity, 0)
assert.equal(navMorphFrame(1, classic, target, viewport, 0, 20, false).bodyOpacity, 1)
const from = { left: 30, top: 780, width: 26, height: 26 }, to = { left: 34, top: 300, width: 24, height: 24 }
assert.deepEqual(navIconFrame(0, from, to), { x: 30, y: 780, scale: 26 / 24 })
assert.deepEqual(navIconFrame(1, from, to), { x: 34, y: 300, scale: 1 })
assert.deepEqual(navIconFrame(.5, from, to), { x: 32, y: 540, scale: 25 / 24 })
console.log('nav morph: classic/floating source geometry, clipping, content fade and shared icons passed')
