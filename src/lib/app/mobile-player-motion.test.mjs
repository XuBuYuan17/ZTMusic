import assert from 'node:assert/strict'
import { miniLyricMotion, createMobilePlayerMotion, sheetCoverTransform, lyricRevealDistance, mobilePlayerTiming } from './mobile-player-motion.ts'
import { rememberCardOrigin, hasCoverOrigin, flyCover, takeCoverOrigin } from './desktop-motion.ts'

let reduce = false
globalThis.window = { matchMedia: () => ({ matches: reduce }) }
const calls = []
const operations = []
const element = (rect) => {
  const node = {
    style: { cssText: '' }, isConnected: true, rect,
    getBoundingClientRect() { operations.push('measure'); return this.rect },
    getAnimations() { return [] },
    removeAttribute() {},
    setAttribute() {},
    remove() { this.removed = true },
    cloneNode() { return element({ ...this.rect }) },
    animate(frames, options) {
      operations.push('animate')
      let finish
      const animation = { finished: new Promise(resolve => { finish = resolve }), cancel() { this.cancelled = true }, pause() { this.paused = true }, play() { this.paused = false } }
      calls.push({ node: this, frames, options, animation, finish })
      return animation
    },
  }
  return node
}
const lyric = miniLyricMotion(element(), { text: '第一行', lyric: true, song: 1 })
lyric.update({ text: '第一行', lyric: true, song: 1 })
assert.equal(calls.length, 0, 'playback ticks do not replay the same line')
lyric.update({ text: '第二行', lyric: true, song: 1 })
assert.equal(calls.length, 1)
lyric.update({ text: '正在下载 20%', lyric: false, song: 1 })
assert.equal(calls[0].animation.cancelled, true, 'status change cancels an unfinished lyric animation')
lyric.update({ text: '正在下载 21%', lyric: false, song: 1 })
lyric.update({ text: '新歌曲', lyric: true, song: 2 })
assert.equal(calls.length, 1, 'download updates and track changes stay still')
reduce = true
lyric.update({ text: '新歌曲第二行', lyric: true, song: 2 })
assert.equal(calls.length, 1, 'reduced motion skips lyric animation')
reduce = false
lyric.update({ text: '新歌曲第三行', lyric: true, song: 2 })
lyric.destroy()
assert.equal(calls.at(-1).animation.cancelled, true)
const sameLine = miniLyricMotion(element(), { text: 'A', lyric: true, song: 1 })
sameLine.update({ text: 'B', lyric: true, song: 1 })
const sameLineAnimation = calls.at(-1).animation
sameLine.update({ text: 'B', lyric: true, song: 2 })
assert.equal(sameLineAnimation.cancelled, true, 'same text on another song invalidates the previous animation')
sameLine.destroy()

const large = { left: 24, top: 150, width: 300, height: 300 }
const small = { left: 24, top: 64, width: 48, height: 48 }
const mini = { left: 20, top: 708, width: 44, height: 44 }
assert.equal(sheetCoverTransform(large, mini, 700), 'translate(-4px, -142px) scale(0.14666666666666667, 0.14666666666666667)', 'opening compensates for the moving sheet so artwork starts at the mini player')
assert.equal(sheetCoverTransform({ ...large, top: 270 }, mini, 580), sheetCoverTransform(large, mini, 700), 'a dragged sheet still closes to the same artwork position')
assert.equal(sheetCoverTransform({ ...large, width: 0 }, mini), 'none', 'unmeasurable artwork never generates an infinite transform')
assert.match(sheetCoverTransform({ ...large, width: 320, height: 300 }, { ...mini, width: 44, height: 40 }), /scale\(0\.1375, 0\.13333333333333333\)/, 'restored FLIP geometry maps width and height independently')
assert.equal(lyricRevealDistance(large, 170), 160, 'the reveal rises from beneath the old artwork with a safe cap')
assert.equal(lyricRevealDistance(small, 120), 28, 'the reveal has a minimum travel distance')
assert.equal(lyricRevealDistance(large, undefined), 96, 'a missing lyric rect keeps a stable fallback')
assert.match(mobilePlayerTiming.easing, /^cubic-bezier\(/, 'artwork and title share a compositor easing curve')
const cover = element(large), title = element({ left: 24, top: 470, width: 300, height: 56 }), lyrics = element()
let mode = false
const root = { isConnected: true, classList: { contains: () => mode }, querySelector: selector => selector.includes('cover') ? cover : selector.includes('info') ? title : lyrics }
globalThis.getComputedStyle = () => { operations.push('measure'); return { borderRadius: '12px' } }
const controller = createMobilePlayerMotion()
const change = () => { mode = !mode; cover.rect = mode ? small : large }
calls.length = 0
operations.length = 0
await controller.change(root, change)
assert.equal(mode, true)
assert.match(calls[0].frames[0].transform, /translate\(0px,86px\) scale\(6.25,6.25\)/, 'cover starts at its previous size and position')
assert.ok(calls[0].frames.every(frame => !('borderRadius' in frame)), 'cover motion avoids animating rounded clipping on Android WebView')
assert.equal(calls.length, 3, 'cover, title and lyrics animate together')
assert.equal(calls[0].options.duration, mobilePlayerTiming.enterDuration, 'cover uses the full lyrics transition duration')
assert.equal(calls[1].options.duration, mobilePlayerTiming.enterDuration, 'title follows the cover timing')
assert.equal(calls[2].options.duration, mobilePlayerTiming.contentDuration, 'lyrics content takes over faster than the cover morph')
assert.equal(calls[2].options.delay, mobilePlayerTiming.contentDelay, 'lyrics takeover follows the initial cover response')
assert.equal(calls[2].frames[0].transform, 'translateY(96px)', 'lyrics rise from below the artwork rather than just fading in')
assert.equal('clipPath' in calls[2].frames[0], false, 'animated lyrics remain compositor-only without clipped scrolling layers')
assert.equal(calls[0].options.easing, mobilePlayerTiming.easing)
assert.equal(calls[2].options.easing, mobilePlayerTiming.contentEasing)
assert.equal(operations.slice(operations.indexOf('animate') + 1).includes('measure'), false, 'all layout measurements precede animation writes')
assert.ok(calls[2].frames.every(frame => !('clipPath' in frame)), 'lyrics entrance avoids animating a large clip path')
assert.equal(cover.style.transition, 'none', 'CSS layout transitions are frozen while FLIP owns the cover motion')
controller.suspend()
assert.ok(calls.every(call => call.animation.paused), 'sheet takeover freezes the current mode animations')
await controller.change(root, change)
assert.equal(mode, true, 'mode changes are blocked while the sheet owns the shared cover')
controller.resume()
assert.ok(calls.every(call => !call.animation.paused), 'returning to fullscreen resumes the frozen mode')
const pending = [...calls]
await controller.change(root, change)
assert.equal(mode, false)
assert.ok(pending.every(call => call.animation.cancelled), 'reversal cancels old animations')
assert.equal(calls.at(-3).options.duration, mobilePlayerTiming.exitDuration, 'returning to artwork gets a slightly softer expansion')
const count = calls.length
reduce = true
await controller.change(root, change)
assert.equal(mode, true, 'reduced motion still changes the mode')
assert.equal(calls.length, count)
reduce = false
const interrupted = controller.change(root, change)
controller.destroy()

const pendingMode = createMobilePlayerMotion()
const pendingChange = pendingMode.change(root, () => {})
const beforeSuspend = calls.length
pendingMode.suspend()
await pendingChange
assert.equal(calls.length, beforeSuspend, 'sheet takeover cancels an unresolved layout measurement')
pendingMode.resume()
pendingMode.destroy()
await interrupted
assert.equal(calls.length, count, 'unmount cancels a pending layout measurement')
const first = controller.change(root, change)
const second = controller.change(root, change)
await Promise.all([first, second])
assert.equal(mode, false)
assert.equal(calls.length, count + 4, 'two changes in one frame only animate the final mode, including controls and footer')
controller.destroy()
const detached = createMobilePlayerMotion()
const detachedChange = detached.change(root, change)
root.isConnected = false
await detachedChange
assert.equal(cover.style.cssText, '', 'detached root releases temporary inline styles')
root.isConnected = true
detached.destroy()

let frame
const sourceImage = { complete: true, naturalWidth: 100, src: 'cover.jpg', dataset: {}, getBoundingClientRect: () => small }
const event = { target: { closest: selector => selector.startsWith('.library') ? null : { querySelector: () => sourceImage } } }
const target = element(large)
const clone = { ...element(), setAttribute() {}, remove() {} }
globalThis.document = { documentElement: { classList: { contains: () => true } }, querySelector: () => null, createElement: () => clone, body: { append() {} } }
globalThis.requestAnimationFrame = callback => { frame = callback; return 1 }
globalThis.cancelAnimationFrame = () => { frame = null }
globalThis.HTMLImageElement = class {}
rememberCardOrigin(event)
assert.equal(hasCoverOrigin(), true, 'mobile clicks remember the card cover')
assert.equal(sourceImage.dataset.sharedCoverReturn, 'true', 'shared cover keeps a return marker for reverse navigation')
const beforeFlightCalls = calls.length
const mobileFlight = flyCover(target)
assert.equal(calls.length, beforeFlightCalls, 'mobile flyCover cannot start a second independent navigation flight')
assert.equal(hasCoverOrigin(), true, 'mobile navigation consumes the origin, not the mount action')
assert.equal(takeCoverOrigin().source, sourceImage)
assert.equal(hasCoverOrigin(), false)
globalThis.document.documentElement.classList.contains = () => false
rememberCardOrigin(event)
const flight = flyCover(target)
frame()
assert.equal(hasCoverOrigin(), false, 'the shared cover flight consumes its card origin')
assert.equal(target.style.opacity, '0')
assert.match(calls.at(-1).frames[0].transform, /translate3d\([^)]*\) scale\(0.16, 0.16\)/)
assert.equal(calls.length, beforeFlightCalls + 1)
flight.destroy()
reduce = true
rememberCardOrigin(event)
assert.equal(hasCoverOrigin(), false, 'reduced motion does not record cover origins')
reduce = false
const tile = { complete: true, naturalWidth: 100, currentSrc: 'tile.jpg', src: 'tile.jpg', dataset: {}, getBoundingClientRect: () => small }
const mosaic = { dataset: {}, getBoundingClientRect: () => ({ ...large, width: 319, height: 345 }) }
const favoriteCard = {
  classList: { contains: name => name === 'library-favorite' }, dataset: { cardId: 'liked' },
  querySelectorAll: () => [tile], querySelector: selector => selector === '.library-mosaic' ? mosaic : null,
  getBoundingClientRect: () => ({ ...large, width: 319, height: 345 }),
}
rememberCardOrigin({ target: { closest: selector => selector.includes('data-motion') ? favoriteCard : null } })
const favoriteOrigin = takeCoverOrigin()
assert.equal(favoriteOrigin?.rect.width, 319, 'favorite card flight starts from the whole mosaic card, not a tiny tile')
assert.equal(favoriteOrigin?.src, 'tile.jpg', 'favorite card flight reuses a loaded cover image')
assert.equal(mosaic.dataset.sharedCoverReturn, 'true', 'favorite card mosaic keeps a return marker for reverse flight')
console.log('mobile player motion: lyric/status, interruption, layout, responsive morph timing, exact artwork geometry, reduced motion and single-owner shared cover passed')
