import assert from 'node:assert/strict'
import { MotionGlobalConfig, processFrame } from 'motion'
import { createPlayerSurfaceController } from './controller.ts'
import { coverFrame, squareCoverRect } from './geometry.ts'

let reduce = false
let clock = 0
const runs: Array<{ target: number; velocity: number; duration: number; ease: (progress: number) => number; stopped: boolean; complete: () => void }> = []
const controller = createPlayerSurfaceController({
  now: () => clock,
  reducedMotion: () => reduce,
  viewportHeight: () => 800,
  animate(_value, target, options) {
    const run = { target, velocity: options.velocity, duration: options.duration, ease: options.ease, stopped: false, complete: options.onComplete }
    runs.push(run)
    return { stop() { run.stopped = true; _value.set(_value.get() + .02) } }
  },
})
const states: string[] = []
const unsubscribe = controller.subscribe(({ phase }) => states.push(phase))
controller.open()
assert.equal(controller.phase, 'animating')
assert.equal(runs[0]!.duration, .3, 'tap transitions retain the original 300ms duration')
assert.equal(runs[0]!.ease(.5), .5, 'the controller advances linearly while WAAPI applies the legacy click curve')
controller.sheetProgress.set(.7)
controller.close()
assert.equal(controller.sheetProgress.get(), .7, 'reversing never resets to the open endpoint')
assert.equal(runs[0]!.stopped, true)
runs[0]!.complete()
assert.equal(controller.phase, 'animating', 'a stale completion cannot unmount a reversing sheet')
controller.close()
assert.equal(runs.length, 2, 'duplicate close requests do not restart the tween')
controller.open()
assert.equal(controller.sheetProgress.get(), .7, 'reopening a closing sheet starts in place')
runs[2]!.complete()
assert.equal(controller.phase, 'open')

controller.beginDrag(700, 0)
controller.dragTo(880, 100)
assert.equal(controller.sheetProgress.get(), .5, 'closing drag maps displacement directly to progress')
controller.cancelDrag()
assert.equal(runs.at(-1)!.target, 1, 'cancellation returns to the target before this drag')
runs.at(-1)!.complete()
controller.beginDrag(700, 200)
controller.dragTo(810, 250)
controller.release(250)
assert.equal(runs.at(-1)!.target, 0, 'a fast downward flick closes even above halfway')
assert.ok(Math.abs(runs.at(-1)!.duration - .32 * Math.abs(runs.at(-1)!.target - controller.sheetProgress.get())) < .001, 'drag settle duration scales with remaining distance')
assert.equal(runs.at(-1)!.ease(.5), .875, 'drag settle uses the original cubic-out curve')
assert.ok(runs.at(-1)!.velocity < 0, 'downward velocity is negative progress per second')
runs.at(-1)!.complete()
assert.equal(controller.phase, 'closed')

controller.beginDrag(700, 300)
controller.dragTo(610, 350)
controller.release(350)
assert.equal(runs.at(-1)!.target, 1, 'upward velocity is not negated twice')
assert.ok(runs.at(-1)!.velocity > 0)
controller.beginDrag(610, 351)
assert.equal(controller.sheetProgress.get(), .25, 'a new pointer can take over a moving transition')
controller.cancelDrag()
assert.equal(runs.at(-1)!.target, 1, 'interrupted opening remains the cancellation target')
runs.at(-1)!.complete()
controller.close()
runs.at(-1)!.complete()
controller.beginDrag(700, 400, 700)
controller.dragTo(640, 450)
assert.ok(Math.abs(controller.sheetProgress.get() - 60 / 700) < .0001, 'mini-player travel uses its measured top edge')
controller.release(450)
assert.equal(runs.at(-1)!.target, 1, 'a fast upward flick commits before 25% progress')
assert.ok(runs.at(-1)!.velocity > 0)
runs.at(-1)!.complete()
controller.close()
runs.at(-1)!.complete()
controller.beginDrag(700, 600, 700)
controller.dragTo(640, 650)
controller.release(1000)
assert.equal(runs.at(-1)!.target, 0, 'stale upward velocity does not commit after the sample window')
runs.at(-1)!.complete()

reduce = true
controller.open()
assert.equal(controller.phase, 'open')
assert.equal(controller.sheetProgress.get(), 1)
controller.close()
assert.equal(controller.phase, 'closed')
controller.beginDrag(700, 1100)
controller.dragTo(400, 1200)
assert.equal(controller.sheetProgress.get(), 0, 'reduced motion avoids a large morph while dragging')
controller.release(1200)
assert.equal(controller.phase, 'open', 'reduced motion still respects the drag destination')
controller.close()
reduce = false
controller.open()
controller.sheetProgress.set(.4)
const beforeRefresh = runs.at(-1)!
controller.refresh()
assert.ok(beforeRefresh.stopped)
assert.equal(controller.sheetProgress.get(), .4, 'visibility recovery keeps the current progress')
reduce = true
controller.refresh()
assert.equal(controller.phase, 'open', 'changing reduced motion completes the current target')
assert.equal(controller.sheetProgress.get(), 1)
reduce = false
controller.beginDrag(700, 1300)
controller.dragTo(800, 1350)
const beforeResize = runs.length
controller.refresh()
assert.equal(runs.length, beforeResize + 1, 'resize cancellation starts only one recovery transition')
assert.equal(runs.at(-1)!.velocity, 0)
const outgoing = runs.at(-1)!
controller.reset()
assert.equal(controller.phase, 'closed', 'layout replacement closes the mobile surface')
assert.equal(controller.sheetProgress.get(), 0)
assert.ok(outgoing.stopped)
outgoing.complete()
assert.equal(controller.phase, 'closed', 'the outgoing transition cannot reopen an unmounted surface')
controller.open()
runs.at(-1)!.complete()
assert.equal(controller.phase, 'open', 'the controller remains reusable after a layout replacement')
controller.reset()
unsubscribe()
controller.destroy()
const count = states.length
for (const run of runs) run.complete()
controller.open()
controller.beginDrag(0)
assert.equal(states.length, count, 'unmounted controllers ignore all pending callbacks')

const source = { left: 16, top: 700, width: 44, height: 44 }
const target = { left: 24, top: 120, width: 320, height: 320 }
for (const p of [-.1, 0, .25, .5, .7, 1, 1.1]) {
  const cover = coverFrame(p, source, target)
  assert.ok(Number.isFinite(cover.scale))
  assert.equal(cover.side, target.width * cover.scale, 'one uniform scale preserves cover aspect ratio')
}
assert.equal(coverFrame(0, source, target).left, source.left)
assert.equal(coverFrame(1, source, target).side, target.width)

assert.equal(coverFrame(.5, source, { ...target, width: 0 }).scale, 1)
for (const p of [0, .25, .5, 1]) {
  const cover = coverFrame(p, source, target, 8, 16)
  assert.ok(Math.abs(cover.radius * cover.scale - (8 + 8 * p)) < .001, 'visible corner radius follows the source and target without scaling distortion')
}

// Shared cover geometry keeps desktop morph artwork square even with stale measurements.
const rectangularSource = { left: 16, top: 700, width: 48, height: 40 }
const rectangularTarget = { left: 24, top: 120, width: 320, height: 280 }
assert.deepEqual(squareCoverRect(rectangularSource), { left: 20, top: 700, width: 40, height: 40 })
assert.deepEqual(squareCoverRect(rectangularTarget), { left: 44, top: 120, width: 280, height: 280 })
for (let i = 0; i <= 100; i++) {
  const p = i / 100
  const cover = coverFrame(p, rectangularSource, rectangularTarget, 8, 16, p - .2 * p * (1 - p))
  assert.equal(cover.baseSide, 280)
  assert.ok(Math.abs(cover.baseSide * cover.scale - cover.side) < 1e-8)
  assert.ok(Math.abs(cover.side - (40 + 240 * p)) < 1e-8)
}
assert.equal(coverFrame(1, rectangularSource, rectangularTarget).left, 44)

// Exercise the real Motion tween as well as the deterministic interruption driver.
MotionGlobalConfig.useManualTiming = true
processFrame(0)
const live = createPlayerSurfaceController({ reducedMotion: () => false })
live.open()
for (clock = 16; clock <= 160; clock += 16) processFrame(clock)
assert.ok(live.sheetProgress.get() > 0 && live.sheetProgress.get() < 1)
const interrupted = live.sheetProgress.get()
live.close()
assert.equal(live.sheetProgress.get(), interrupted)
for (; clock <= 3000; clock += 16) processFrame(clock)
await new Promise<void>(resolve => setImmediate(resolve))
assert.equal(live.phase, 'closed', 'the real tween completes and publishes the unmount state')
assert.equal(live.sheetProgress.get(), 0)
live.destroy()
MotionGlobalConfig.useManualTiming = false

console.log('player surface controller: continuity, velocity, cancellation, lifecycle, geometry and real Motion tween passed')
