import assert from 'node:assert/strict'
import { desktopMotionTiming, mobileSheetTiming, mobileMotion, mobilePlayerTiming, playerSurfaceSpring, gestureReturnTiming, reducedMotion } from './motion-tokens.ts'
import { motion, reducedMotion as desktopReduced } from './desktop-motion.ts'
import { mobileSheetTiming as sheetTiming } from './mobile-interaction.ts'
import { mobileMotion as navigationTiming } from './mobile-navigation-motion.ts'
import { mobilePlayerTiming as lyricTiming } from './mobile-player-motion.ts'
assert.equal(motion, desktopMotionTiming)
assert.equal(sheetTiming, mobileSheetTiming)
assert.equal(navigationTiming, mobileMotion)
assert.equal(lyricTiming, mobilePlayerTiming)
assert.equal(desktopReduced, reducedMotion)
assert.deepEqual(mobileSheetTiming, { enter: 420, exit: 300, backdrop: 240 })
assert.equal(mobileMotion.playlistEnter, mobileSheetTiming.enter)
assert.equal(mobileMotion.playlistExit, mobileSheetTiming.exit)
assert.deepEqual(playerSurfaceSpring, { stiffness: 480, damping: 34, mass: 1 })
assert.equal(gestureReturnTiming.duration, 360)
assert.equal(mobilePlayerTiming.enterDuration, 520)
assert.equal(mobilePlayerTiming.exitDuration, 540)
assert.equal(reducedMotion(), false, 'safe without a browser')
let reduced = false
;(globalThis as {window?: unknown}).window = { matchMedia: (query: string) => {
  assert.equal(query, '(prefers-reduced-motion: reduce)')
  return { matches: reduced }
}}
assert.equal(reducedMotion(), false)
reduced = true
assert.equal(desktopReduced(), true, 'preference is read live')
console.log('motion tokens: calibrated timing, compatibility exports, spring and live accessibility preference passed')
