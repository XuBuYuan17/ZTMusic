import assert from 'node:assert/strict'
import { createFrameDiagnostics, frameStats, SAMPLE_MS } from './frame-diagnostics.ts'
assert.deepEqual(frameStats([]), { intervals: 0, meanHz: null, medianMs: null, p95Ms: null, maxMs: null, over25Ms: 0, over50Ms: 0, over100Ms: 0 })
assert.equal(frameStats([8.33, 8.33, 8.33]).meanHz, 120)
assert.equal(frameStats([16, 17, 30, 60, 110, NaN, -1]).p95Ms, 110)
assert.equal(frameStats([16, 17, 30, 60, 110]).over25Ms, 3)
let time = 0, hidden = false, sequence = 0
const frames = new Map<number, (timestamp: number) => void>()
const timers = new Map<number, () => void>()
let watch: (() => void) | null = null
const host = {
  now: () => time,
  request(fn: (timestamp: number) => void) { frames.set(++sequence, fn); return sequence },
  cancel(id: number) { frames.delete(id) },
  timeout(fn: () => void) { timers.set(++sequence, fn); return sequence as unknown as ReturnType<typeof setTimeout> },
  clearTimeout(id: ReturnType<typeof setTimeout>) { timers.delete(id as unknown as number) },
  hidden: () => hidden,
  watchVisibility(fn: () => void) { watch = fn; return () => { watch = null } },
}
const sampler = createFrameDiagnostics(host, true)
{
  const disabled = createFrameDiagnostics(host, false)
  assert.equal(disabled.start(), false, 'diagnostics disabled outside dev builds')
  disabled.mark('lyrics-open')
  assert.equal(disabled.snapshot().report, null)
}
function step(delta: number): void {
  time += delta
  for (const [id, fn] of [...frames]) { frames.delete(id); fn(time) }
}
assert.equal(sampler.start(), true)
assert.equal(sampler.start(), false)
step(16); sampler.mark('lyrics-open'); step(16); step(52)
sampler.stop()
const first = sampler.snapshot().report!
assert.equal(first.stats.intervals, 2)
assert.equal(first.stats.over50Ms, 1)
assert.equal(first.markers[0]?.label, 'lyrics-open')
assert.equal(first.slowIntervals[0]?.intervalMs, 52)
assert.equal(frames.size, 0); assert.equal(timers.size, 0); assert.equal(watch, null)
assert.equal(first.schemaVersion, 2)
assert.equal(first.interactions[0]?.stats.intervals, 2)
assert.equal(first.interactions[0]?.stats.p95Ms, 52)
first.interactions[0]!.stats.intervals = 999
assert.equal(sampler.snapshot().report?.interactions[0]?.stats.intervals, 2)
first.markers.pop()
assert.equal(sampler.snapshot().report?.markers.length, 1)
assert.equal(sampler.start(), true)
const oldFrame = [...frames.values()][0]!
sampler.clear()
assert.equal(sampler.start(), true)
oldFrame(time)
assert.equal(frames.size, 1)
hidden = true
;(watch as (() => void) | null)?.()
assert.equal(sampler.snapshot().report?.reason, 'hidden')
assert.equal(sampler.start(), false)
hidden = false
assert.equal(sampler.start(), true)
for (let i = 0; i < 100; i++) sampler.mark('navigation-tab')
time += SAMPLE_MS
for (const fn of [...timers.values()]) fn()
assert.equal(sampler.snapshot().report?.reason, 'completed')
assert.equal(sampler.snapshot().report?.markers.length, 80)
sampler.clear()
assert.equal(sampler.start(), true)
step(16); sampler.mark('lyrics-open'); step(16); step(16)
sampler.mark('lyrics-close'); step(80); step(801)
sampler.stop()
const windows = sampler.snapshot().report!.interactions
assert.equal(windows[0]?.durationMs,32)
assert.equal(windows[0]?.stats.intervals,2)
assert.equal(windows[1]?.durationMs,800)
assert.equal(windows[1]?.stats.intervals,1)
assert.equal(windows[1]?.stats.p95Ms,80)
sampler.clear()
assert.equal(sampler.snapshot().report, null)
console.log('frame diagnostics: cadence, lifecycle, visibility, bounds passed')
