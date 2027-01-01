import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { setImmediate } from 'node:timers/promises'
import { createMobileNavigationMotion, finishPlaylistDismiss, isDetailSheetView, mobileNavigationKind, mobilePageFrames, mobileMotion, outgoingViewportClipTop, playlistDismissProgress, playlistSheetFrames } from './mobile-navigation-motion.ts'
import { dampedOut, mobileSheetTiming } from './mobile-interaction.ts'

assert.equal(mobileNavigationKind('forward', false), 'push')
assert.equal(mobileNavigationKind('back', false), 'pop')
assert.equal(mobileNavigationKind('forward', true), 'tab')
for (const view of ['playlist', 'album', 'recommendation', 'artist', 'dailyHistory']) assert.equal(isDetailSheetView(view), true)
assert.equal(isDetailSheetView('user'), false)
assert.equal(outgoingViewportClipTop(44, -623), 667, 'a scrolled source is clipped above the content viewport')
assert.equal(outgoingViewportClipTop(44, 60), 0, 'a source already below the viewport top is not clipped')
assert.equal(playlistDismissProgress(100, 400), .25)
assert.equal(playlistDismissProgress(-20, 400), 0)
assert.equal(playlistDismissProgress(500, 400), 1)
assert.equal(playlistDismissProgress(100, 0), 0)
assert.equal(finishPlaylistDismiss(.24, .2, 96), false, 'short slow pulls spring back')
assert.equal(finishPlaylistDismiss(.25, .2, 100), true, 'quarter travel completes dismissal')
assert.equal(finishPlaylistDismiss(.1, .6, 70), true, 'a deliberate downward flick completes')
assert.equal(finishPlaylistDismiss(.1, .6, 20), false, 'tiny flicks do not dismiss')
assert.equal(finishPlaylistDismiss(.8, .8, 500, true), false, 'pointer cancellation always springs back')
assert.equal(mobilePageFrames('tab', true)[0].transform, 'translate3d(12px,0,0) scale(.992)', 'tab pages use a small directional entrance')
assert.equal(mobilePageFrames('tab', true, false, false, null, false, -1)[0].transform, 'translate3d(-12px,0,0) scale(.992)', 'switching left mirrors the page entrance')
assert.equal(mobilePageFrames('push', true)[0].transform, 'translate3d(24px,0,0)')
assert.equal(mobilePageFrames('pop', false)[1].transform, 'translate3d(24px,0,0)')
assert.equal(mobilePageFrames('pop', true)[0].transform, 'translate3d(-24px,0,0)')
assert.equal(mobilePageFrames('push', true, true)[0].transform, 'none')
assert.equal(mobilePageFrames('push', true, true, true)[0].clipPath, undefined, 'surfaces use transform/opacity only')
assert.equal(mobilePageFrames('push', true, true, true)[0].opacity, 0, 'missing source geometry falls back to a safe page entrance')
assert.equal(mobilePageFrames('push', true, true, true)[0].transform, 'translate3d(0,12px,0)')
assert.deepEqual(mobilePageFrames('push', true, true, true, 'inset(10px 20px 30px 40px round 16px)')[0], { opacity: 0, transform: 'translate3d(0,12px,0)' }, 'source geometry never switches the surface to clip-path')
assert.equal(mobilePageFrames('push', false, true, true)[1].transform, 'none', 'source page remains still below the detail reveal')
assert.equal(mobilePageFrames('push', true, true, true, null, true)[0].transform, 'translate3d(0,100vh,0)', 'playlist surface enters from the bottom')
assert.equal(mobilePageFrames('push', false, true, true, null, true)[1].transform, 'none', 'source stays in place during bottom entrance')
assert.equal(mobilePageFrames('pop', false, true, true, null, true)[1].transform, 'translate3d(0,100vh,0)', 'playlist returns down without scaling the cover')
assert.equal(mobileMotion.playlistEnter, mobileSheetTiming.enter)
assert.equal(mobileMotion.playlistExit, mobileSheetTiming.exit)
assert.equal(playlistSheetFrames(true)[10]?.transform, `translate3d(0,${(1 - dampedOut(.5)) * 100}vh,0)`, 'entrance follows the queue sheet curve')
assert.equal(playlistSheetFrames(false)[10]?.transform, 'translate3d(0,12.5vh,0)', 'exit follows the queue sheet cubic curve')

const sourceClip = 'inset(40px 180px 460px 20px round 16px)'
const returnIncoming = mobilePageFrames('pop', true, false, true, sourceClip)
const returnOutgoing = mobilePageFrames('pop', false, false, true, sourceClip)
assert.equal(returnIncoming[0].transform, 'none', 'restored source page stays still during shared-element return')
assert.equal(returnIncoming.at(-1)?.clipPath, undefined, 'source page remains fully visible below the closing detail')
assert.equal(returnOutgoing.at(-1)?.clipPath, undefined, 'detail return stays off clip-path')
assert.equal(returnOutgoing.at(-1)?.opacity, 0)
assert.equal(returnOutgoing.at(-1)?.transform, 'translate3d(0,12px,0)')

const missingSourceReturn = mobilePageFrames('pop', false, false, true)
assert.equal(missingSourceReturn.at(-1)?.opacity, 0, 'missing source geometry falls back to a safe page dismissal')
assert.ok(mobileMotion.dismiss < mobileMotion.expand, 'return is slightly faster than the initial reveal')
assert.ok(mobileMotion.dismiss >= 320, 'shared return remains long enough to read as a continuous close')

const pending: Array<{ resolve: () => void; cancelled: boolean; duration: number; easing: string; fill: FillMode | undefined; frames: Keyframe[] }> = []
Object.defineProperty(globalThis, 'window', { configurable: true, value: { innerWidth: 375, innerHeight: 800 } })
const node = { animate(frames: Keyframe[], options: KeyframeAnimationOptions) {
  const entry = { resolve: () => {}, cancelled: false, duration: Number(options.duration), easing: String(options.easing || ''), fill: options.fill, frames }
  const finished = new Promise<void>(resolve => { entry.resolve = resolve })
  pending.push(entry)
  return { finished, cancel() { entry.cancelled = true; entry.resolve() } }
}, closest() { return null }, querySelector() { return null }, querySelectorAll() { return [] }, getBoundingClientRect() { return { left: 20, top: 80, right: 320, bottom: 680, width: 300, height: 600 } } } as unknown as HTMLElement
const motion = createMobileNavigationMotion()
let stale = 0
let completed = 0
motion.play(node, node, 'push', false, false, false, () => { stale++ })
assert.equal(pending[0]!.duration, mobileMotion.page)
motion.play(node, null, 'tab', false, false, false, () => { completed++ })
await setImmediate()
assert.equal(stale, 0, 'interrupted navigation cannot hide the newer outgoing page')
assert.ok(pending.slice(0, 2).every(entry => entry.cancelled))
assert.equal(pending[2]!.duration, mobileMotion.tab)
pending[2]!.resolve()
await setImmediate()
assert.equal(completed, 1)
motion.play(node, null, 'pop', false, false, true, () => { completed++ })
assert.equal(pending.length, 3, 'reduced motion creates no animations')
assert.equal(completed, 2)

let surfaceCompleted = 0
motion.play(node, null, 'push', true, true, false, () => { surfaceCompleted++ })
assert.equal(pending[3]!.duration, mobileMotion.expand, 'cover detail reveal uses the synchronized surface duration')
pending[3]!.resolve()
await setImmediate()
assert.equal(surfaceCompleted, 1)

let markerRemoved = false
const source = {
  isConnected: true,
  parentElement: {},
  getBoundingClientRect() { return { left: 40, top: 120, right: 140, bottom: 220, width: 100, height: 100 } },
  removeAttribute(name: string) { if (name === 'data-shared-cover-return') markerRemoved = true },
} as unknown as HTMLImageElement
Object.defineProperty(globalThis, 'document', { configurable: true, value: { querySelector: () => source } })
Object.defineProperty(globalThis, 'getComputedStyle', { configurable: true, value: () => ({ borderRadius: '16px' }) })

let dismissCompleted = 0
motion.play(node, node, 'pop', false, true, false, () => { dismissCompleted++ })
assert.equal(pending[4]!.duration, mobileMotion.dismiss, 'destination page uses the shared return duration')
assert.equal(pending[5]!.duration, mobileMotion.dismiss, 'detail page uses the shared return duration')
assert.equal(pending[4]!.easing, mobileMotion.shared)
assert.equal(pending[5]!.easing, mobileMotion.shared)
assert.equal(pending[5]!.frames.at(-1)?.opacity, 0, 'detail fades away behind the returning shared cover')
assert.equal(pending[5]!.frames.at(-1)?.transform, 'translate3d(0,12px,0)')
pending[4]!.resolve()
pending[5]!.resolve()
await setImmediate()
assert.equal(dismissCompleted, 1)
assert.equal(markerRemoved, true, 'return marker is cleared only after the detail lands on the card')
assert.equal(pending.length, 6, 'other detail pages retain their existing animations')

const playlistNode = { ...node, dataset: { routeKey: 'playlist:42:1' }, querySelector(selector: string) { return selector === '.playlist-detail-page' ? {} : null } } as unknown as HTMLElement
let sheetSourceQueries = 0
Object.defineProperty(globalThis, 'document', { configurable: true, value: { querySelector: () => { sheetSourceQueries++; return null } } })
let playlistCompleted = 0
motion.play(playlistNode, node, 'push', false, true, false, () => { playlistCompleted++ })
assert.equal(pending.length, 7, 'bottom entrance animates the detail but not the stationary source')
assert.equal(sheetSourceQueries, 0, 'bottom entrance does not query shared artwork geometry')
assert.equal(pending[6]!.duration, mobileMotion.playlistEnter)
assert.equal(pending[6]!.easing, mobileMotion.playlistEasing)
assert.equal(pending[6]!.fill, 'both', 'the playlist entrance keeps its first and last frame until cleanup')
pending[6]!.resolve()
await setImmediate()
assert.equal(playlistCompleted, 1)
Object.defineProperty(globalThis, 'document', { configurable: true, value: { querySelector: () => source } })
motion.play(node, playlistNode, 'pop', false, true, false, () => { playlistCompleted++ })
assert.equal(pending.length, 8, 'return only animates the departing playlist')
assert.equal(pending[7]!.duration, mobileMotion.playlistExit)
assert.equal(pending[7]!.easing, mobileMotion.playlistEasing)
assert.equal(pending[7]!.fill, 'both', 'playlist exit does not expose the detail between its final frame and cleanup')
assert.equal(pending[7]!.frames.at(-1)?.transform, 'translate3d(0,100vh,0)', 'playlist closes down without a cover flight')
assert.equal(pending[7]!.frames.at(-1)?.clipPath, undefined, 'rounded covers are not clipped into a different shape')
pending[7]!.resolve()
await setImmediate()
assert.equal(playlistCompleted, 2)

const albumNode = { ...playlistNode, dataset: { routeKey: 'album:42:1' } } as unknown as HTMLElement
Object.defineProperty(globalThis, 'document', { configurable: true, value: { querySelector: () => null } })
motion.play(albumNode, node, 'push', false, true, false, () => { playlistCompleted++ })
assert.equal(pending[8]!.duration, mobileMotion.playlistEnter, 'albums enter with playlist timing')
assert.deepEqual(pending[8]!.frames, playlistSheetFrames(true), 'albums use the same entrance curve')
pending[8]!.resolve()
await setImmediate()
motion.play(node, albumNode, 'pop', false, true, false, () => { playlistCompleted++ })
assert.equal(pending[9]!.duration, mobileMotion.playlistExit, 'albums exit with playlist timing')
assert.deepEqual(pending[9]!.frames, playlistSheetFrames(false), 'albums use the same exit curve')
pending[9]!.resolve()
await setImmediate()
assert.equal(playlistCompleted, 4)

const artistNode = { ...playlistNode, dataset: { routeKey: 'artist:42:1' }, querySelector() { return null } } as unknown as HTMLElement
motion.play(artistNode, node, 'push', false, true, false, () => { playlistCompleted++ })
assert.equal(pending[10]!.duration, mobileMotion.playlistEnter)
assert.deepEqual(pending[10]!.frames, playlistSheetFrames(true), 'artist names use the same sheet entrance without a cover')
pending[10]!.resolve()
await setImmediate()
motion.play(node, artistNode, 'pop', false, true, false, () => { playlistCompleted++ })
assert.equal(pending[11]!.duration, mobileMotion.playlistExit)
assert.deepEqual(pending[11]!.frames, playlistSheetFrames(false), 'artist details use the same sheet exit')
pending[11]!.resolve()
await setImmediate()
assert.equal(playlistCompleted, 6)

motion.cancel()
const mobileApp = await readFile(new URL('../../../apps/mobile/src/components/MobileApp.svelte', import.meta.url), 'utf8')
assert.match(mobileApp, /\.mobile-route-page\s*\{[^}]*\bisolation:\s*isolate\b/, 'each route traps descendant card stacking levels')
assert.match(mobileApp, /\.playlist-sheet-page\.mobile-route-outgoing\s*\{[^}]*\bz-index:\s*3\b/, 'departing sheet stays above the returning route and backdrop')
console.log('Mobile navigation: reversible playlist surface, swipe dismissal thresholds/recovery, interruption and reduced motion passed')
