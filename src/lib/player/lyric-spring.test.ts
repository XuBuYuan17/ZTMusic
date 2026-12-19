/**
 * Lyric spring engine self-check.
 * Run: node --experimental-strip-types src/lib/player/lyric-spring.test.ts
 */
import { LyricSpringEngine, integrateInertia, rubberBand } from './lyric-spring.ts'

let passed = 0
let failed = 0
function assert(condition: unknown, message: string) {
  if (condition) passed++
  else { console.error('FAIL:', message); failed++ }
}
function eq(actual: unknown, expected: unknown, message: string) {
  if (actual === expected) passed++
  else { console.error(`FAIL: ${message} — expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`); failed++ }
}

assert(rubberBand(10, 0, 100) === 10, 'rubber band leaves in-range values untouched')
assert(rubberBand(120, 0, 100) > 100 && rubberBand(120, 0, 100) < 120, 'rubber band resists past upper bound')
assert(rubberBand(-120, -100, 0) < 0 && rubberBand(-120, -100, 0) > -120, 'rubber band resists past lower bound')
eq(rubberBand(Number.NaN, 0, 100), 0, 'rubber band rejects non-finite input')
{
  const [o1, v1] = integrateInertia(0, 1000, 1 / 60)
  assert(o1 > 0 && v1 > 0 && v1 < 1000, 'inertia moves and decays')
  const [o2, v2] = integrateInertia(0, 1, 1 / 60)
  eq(o2, 0, 'tiny inertia snaps to zero')
  eq(v2, 0, 'tiny velocity snaps to zero')
}

function settle(engine: LyricSpringEngine, start: number, frames = 180, hz = 60): number {
  let now = start
  for (let i = 0; i < frames; i++) {
    now += 1000 / hz
    if (engine.step(now)) return now
  }
  return now
}

{
  const engine = new LyricSpringEngine({ anchorRatio: 0.31, rowGap: 12 })
  engine.reset(['line', 'line', 'line', 'line', 'line', 'interval', 'line'])
  engine.setViewportHeight(400)
  const heights = [40, 40, 40, 40, 40, 0, 40]
  engine.setLineHeights(heights)
  engine.setActive(2, 1000, true)
  const activeRow = engine.rows[2]!
  assert(Math.abs((activeRow.y + 20) - 400 * 0.31) < 0.01, 'active row center anchors around 31% of viewport')
  assert(engine.isSettled(1000), 'immediate positioning is settled')
  assert(engine.rows[0]!.scale < 1 && engine.rows[2]!.scale === 1, 'non-active rows rest at reduced scale')

  engine.setActive(0, 2000)
  assert(!engine.rows[5]!.delayUntil || engine.rows[5]!.delayUntil > 2000, 'wave stagger assigns delayed starts')
  const startY = engine.rows[5]!.y
  const startActiveY = engine.rows[0]!.y
  engine.begin(2000)
  engine.step(2040)
  assert(Math.abs(engine.rows[5]!.y - startY) < 0.001, 'far rows wait for their wave delay')
  assert(Math.abs(engine.rows[0]!.y - startActiveY) > 0.001, 'active row begins moving immediately')
  const settledAt = settle(engine, 2040, 300, 120)
  assert(engine.isSettled(settledAt), 'wave settles on 120Hz integration')
  assert(Math.abs((engine.rows[0]!.y + 20) - 400 * 0.31) < 0.1, 'new active row lands on anchor')

  const bounds = engine.getManualBounds()
  assert(bounds.max <= 0.01, 'first active row has no upward overscroll')
  assert(bounds.min < 0, 'first active row can still browse downward')
  engine.setIntervalTargetHeight(5, 54)
  engine.step(settledAt + 16)
  assert(engine.rows[5]!.height > 0, 'interval height expands by spring')
  assert(!engine.isSettled(settledAt + 16), 'expanding interval keeps engine awake')
  const withInterval = settle(engine, settledAt + 16, 300, 60)
  assert(Math.abs(engine.rows[5]!.height - 54) < 0.2, 'interval height converges')
  engine.setIntervalTargetHeight(5, 0)
  const collapsed = settle(engine, withInterval, 300, 60)
  assert(engine.rows[5]!.height < 0.2 && engine.isSettled(collapsed), 'interval collapses back to zero')

  engine.setLineHeights([0, 0, 0, 0, 0, 0, NaN])
  assert(engine.rows[0]!.lineHeight === 40, 'invalid heights do not collapse layout')
}

{
  const engine = new LyricSpringEngine()
  engine.reset(['line', 'line'])
  engine.setViewportHeight(300)
  engine.setLineHeights([32, 32])
  engine.setActive(0, 500, true)
  engine.press(0)
  assert(engine.rows[0]!.press > 0, 'press impulse is applied')
  engine.begin(500)
  const settled = settle(engine, 500, 240, 144)
  assert(engine.isSettled(settled), 'press bounces settle at 144Hz')
  assert(Math.abs(engine.rows[0]!.press) < 0.001, 'press returns to zero')
}

{
  const engine = new LyricSpringEngine()
  engine.reset(['line', 'line', 'line'])
  engine.setViewportHeight(320)
  engine.setLineHeights([36, 36, 36])
  engine.setActive(1, 0, true)
  const bounds = engine.getManualBounds()
  assert(bounds.max > 0 && bounds.min < 0, 'middle line allows both manual directions')
}

{
  const engine = new LyricSpringEngine({ anchorRatio: 0.3 })
  engine.reset(['interval', 'line'])
  engine.setViewportHeight(300)
  engine.setLineHeights([0, 40])
  engine.setIntervalTargetHeight(0, 58)
  engine.setActive(0, 0, true)
  const interval = engine.rows[0]!
  assert(Math.abs(interval.y + interval.height / 2 - 90) < 0.01, 'immediate interval activation centers expanded dots')
  assert(engine.rows[1]!.targetY > interval.y, 'line below expanded interval keeps layout offset')
}

console.log(`\nlyric-spring: ${passed} passed, ${failed} failed`)
if (failed) process.exitCode = 1
