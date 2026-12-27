import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const source = await readFile(new URL('../components/PlayerLyrics.svelte', import.meta.url), 'utf8')
assert.match(source, /const LYRIC_TOUCH_SLOP = 8;/, 'lyric drag uses an 8px touch slop')
assert.match(source, /touchMoved = false; touching = true; manualVelocity = 0; returning = false; clearReturnTimer\(\);/, 'touchstart does not start scan motion on a tap')
const moveStart = source.indexOf('function onTouchMove')
const slopCheck = source.indexOf('LYRIC_TOUCH_SLOP', moveStart)
const preventDefault = source.indexOf('event.preventDefault()', moveStart)
assert.ok(moveStart >= 0 && slopCheck > moveStart && slopCheck < preventDefault, 'touchmove must not preventDefault before the slop threshold')
assert.match(source, /if \(!touchMoved\) \{ manualVelocity = 0; return; \}/, 'a tap ends without scheduling lyric return motion')
console.log('lyrics touch: taps stay clickable while drags still scan')
