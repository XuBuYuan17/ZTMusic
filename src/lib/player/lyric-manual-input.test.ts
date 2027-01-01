import assert from 'node:assert/strict'
import { LYRIC_TOUCH_SLOP, LyricManualScroll } from './lyric-manual-input.ts'

function touchEvent(y: number, id = 1) {
  const event = {
    touches: [{ identifier: id, clientY: y, clientX: 0 } as Touch],
    prevented: false,
    preventDefault() { event.prevented = true },
  }
  return event as unknown as TouchEvent & { prevented: boolean }
}
function endEvent() {
  return { touches: [] } as unknown as TouchEvent
}

function makeHost(reduced = false) {
  const events = { wakes: 0, returns: [] as Array<{ reduce: boolean }>, scans: [] as boolean[] }
  const host = {
    bounds: () => ({ min: -500, max: 500 }),
    canInteract: () => true,
    isReduced: () => reduced,
    onWake: () => { events.wakes++ },
    onReturnStart: (_now: number, reduce: boolean) => { events.returns.push({ reduce }) },
    onScanChange: (value: boolean) => { events.scans.push(value) },
  }
  return { host, events }
}

// ── 1. 阈值内抖动不算拖动，也不吞点击；过阈值后跟手、进入手动浏览并拦点击 ──
{
  const { host, events } = makeHost()
  const manual = new LyricManualScroll(host)
  manual.touchStart(touchEvent(100))
  const jitter = touchEvent(100 + LYRIC_TOUCH_SLOP - 1)
  manual.touchMove(jitter)
  assert.equal(jitter.prevented, false, 'below slop must not preventDefault')
  assert.equal(manual.scanning, false, 'below slop stays in follow mode')
  assert.equal(manual.offset, 0, 'below slop never moves the list')
  assert.equal(manual.clickAllowed(performance.now()), true, 'a tap remains clickable')

  const drag = touchEvent(100 + LYRIC_TOUCH_SLOP + 12)
  manual.touchMove(drag)
  assert.equal(drag.prevented, true, 'drag preventDefaults once past the slop')
  assert.equal(manual.scanning, true, 'drag enters manual browsing')
  assert.equal(manual.offset, LYRIC_TOUCH_SLOP + 12, 'list offset follows the finger delta')
  assert.ok(manual.velocity > 0, 'drag records velocity')
  assert.equal(manual.clickAllowed(performance.now()), false, 'drag suppresses accidental clicks')
  assert.deepEqual(events.scans, [true], 'scan state is reported once')

  // 长按拖动：起拖时的 320ms 窗口早已过期，松手时仍必须重新拦截补发的 click
  const priv = manual as unknown as { suppressClickUntil: number; touchAt: number; returnTimer: unknown }
  priv.suppressClickUntil = 0
  priv.touchAt = performance.now() - 1000
  manual.touchEnd(endEvent())
  const released = performance.now()
  assert.equal(manual.clickAllowed(released), false, 'release re-arms click suppression after a long drag')
  assert.equal(manual.clickAllowed(released + 400), true, 'click suppression expires shortly after release')
  manual.clearReturnTimer()
  assert.ok(events.wakes > 0, 'input wakes the shared frame loop')
}

// ── 2. 停在手动浏览时轻点，会继续安排回到当前行；回弹开始时解除冻结并同步到播放行 ──
{
  const { host, events } = makeHost()
  const manual = new LyricManualScroll(host)
  const originalSetTimeout = globalThis.setTimeout
  let scheduled: (() => void) | null = null
  ;(globalThis as unknown as { setTimeout: typeof setTimeout }).setTimeout = ((fn: () => void) => {
    scheduled = fn
    return 1 as unknown as ReturnType<typeof setTimeout>
  }) as typeof setTimeout
  try {
    manual.beginManual()
    manual.offset = 42
    manual.touchStart(touchEvent(200))
    manual.touchEnd(endEvent())
    assert.ok(scheduled, 'tap during a manual scan schedules the return timer')
    ;(scheduled as unknown as () => void)()
    assert.equal(manual.scanning, false, 'return releases the manual hold')
    assert.equal(manual.returning, true, 'offset decays back toward the active line')
    assert.deepEqual(events.returns, [{ reduce: false }], 'return asks the component to re-sync the active line')
  } finally {
    ;(globalThis as unknown as { setTimeout: typeof setTimeout }).setTimeout = originalSetTimeout
    manual.clearReturnTimer()
  }
}

// ── 3. 减少动态效果：回弹直接归零，不保留位移 ──
{
  const { host, events } = makeHost(true)
  const manual = new LyricManualScroll(host)
  const originalSetTimeout = globalThis.setTimeout
  let scheduled: (() => void) | null = null
  ;(globalThis as unknown as { setTimeout: typeof setTimeout }).setTimeout = ((fn: () => void) => {
    scheduled = fn
    return 1 as unknown as ReturnType<typeof setTimeout>
  }) as typeof setTimeout
  try {
    manual.beginManual()
    manual.offset = 42
    manual.scheduleReturn()
    ;(scheduled as unknown as () => void)()
    assert.equal(manual.offset, 0, 'reduced motion clears the manual offset immediately')
    assert.equal(manual.returning, false, 'reduced motion does not animate the return')
    assert.deepEqual(events.returns, [{ reduce: true }], 'reduced motion return is reported as immediate')
  } finally {
    ;(globalThis as unknown as { setTimeout: typeof setTimeout }).setTimeout = originalSetTimeout
  }
}

console.log('lyric manual input: slop, drag follow, release click guard and delayed return passed')
