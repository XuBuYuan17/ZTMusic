import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const [source, manual] = await Promise.all([
  readFile(new URL('../components/PlayerLyrics.svelte', import.meta.url), 'utf8'),
  readFile(new URL('./lyric-manual-input.ts', import.meta.url), 'utf8'),
])
assert.match(manual, /const LYRIC_TOUCH_SLOP = 8/, 'lyric drag uses an 8px touch slop')
assert.match(manual, /this\.touchMoved = false; this\.touching = true; this\.velocity = 0; this\.returning = false; this\.clearReturnTimer\(\);/, 'touchstart does not start scan motion on a tap')
const moveStart = manual.indexOf('touchMove(event: TouchEvent)')
const slopCheck = manual.indexOf('LYRIC_TOUCH_SLOP', moveStart)
const preventDefault = manual.indexOf('event.preventDefault()', moveStart)
assert.ok(moveStart >= 0 && slopCheck > moveStart && slopCheck < preventDefault, 'touchmove must not preventDefault before the slop threshold')
assert.match(manual, /if \(!this\.touchMoved\) \{\s*\/\/ 轻点/, 'a tap takes the no-drag branch')
assert.match(manual, /if \(this\.scanning \|\| Math\.abs\(this\.offset\) > OFFSET_EPS\) this\.scheduleReturn\(\)/, 'a tap during a manual scan still schedules the return to the active line')
assert.match(manual, /this\.suppressClickUntil = now \+ RELEASE_CLICK_SUPPRESS_MS/, 'release re-arms click suppression so long drags do not seek on drop')
assert.match(manual, /const RELEASE_CLICK_SUPPRESS_MS = 350/, 'release click suppression lasts 350ms')
assert.match(source, /const hold = manual\.touching \|\| manual\.scanning;/, 'manual browsing freezes auto-follow and interval growth under the finger')
assert.match(source, /if \(!hold && next !== activeIndex\)/, 'active-line changes are deferred while the user holds or scans lyrics')
assert.match(source, /if \(!hold\) syncIntervalTargets\(time\);/, 'interval heights are frozen while the user browses lyrics')
console.log('lyrics touch: taps stay clickable, drags freeze follow and suppress the drop click')
