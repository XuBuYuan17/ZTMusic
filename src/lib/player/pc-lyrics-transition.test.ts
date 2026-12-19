import assert from 'node:assert/strict'
import {
  PC_LYRICS_TIMING,
  PcLyricsTransition,
  closedStart,
  cubicBezier,
  easeApple,
  exitStart,
  flyerScale,
  measureLocalRect,
  openFrame,
  sampleDragFrame,
  sampleEnterFrame,
  sampleExitFrame,
  type Rect,
  type TransitionScheduler,
} from './pc-lyrics-transition.ts'

const near = (a: number, b: number, eps = 1e-6) => Math.abs(a - b) <= eps

const mini: Rect = { left: 120, top: 700, width: 48, height: 48 }
const full: Rect = { left: 180, top: 120, width: 372, height: 372 }

// 贝塞尔边界与单调性
const ease = cubicBezier(0.22, 1, 0.36, 1)
assert.equal(ease(0), 0)
assert.equal(ease(1), 1)
assert.equal(ease(-0.5), 0)
assert.equal(ease(1.5), 1)
let previous = 0
for (const x of [0.1, 0.25, 0.5, 0.75, 0.9]) {
  const value = ease(x)
  assert.ok(value >= previous && value <= 1, `bezier stays monotonic at ${x}`)
  previous = value
}

// 逆缩放坐标反算与无缩放透传
const viewport = { width: 1280, height: 800 }
const unscaled = measureLocalRect(mini, viewport, false, 0.972)
assert.deepEqual(unscaled, mini)
const s = PC_LYRICS_TIMING.shellScale
const cx = viewport.width / 2
const cy = viewport.height / 2
const rawScaled: Rect = {
  left: cx + (mini.left - cx) * s,
  top: cy + (mini.top - cy) * s,
  width: mini.width * s,
  height: mini.height * s,
}
const restored = measureLocalRect(rawScaled, viewport, true, s)
assert.ok(near(restored.left, mini.left, 1e-9), 'inverse scale restores left')
assert.ok(near(restored.top, mini.top, 1e-9), 'inverse scale restores top')
assert.ok(near(restored.width, mini.width, 1e-9), 'inverse scale restores width')
assert.ok(near(restored.height, mini.height, 1e-9), 'inverse scale restores height')
assert.deepEqual(measureLocalRect(rawScaled, viewport, true, 0), rawScaled, 'invalid scale falls back to passthrough')
assert.deepEqual(measureLocalRect(mini, viewport, true, 1), mini, 'scale=1 is passthrough')

// 进入 / 退出时间线
const enterStart = closedStart(mini)
const at38 = sampleEnterFrame(0.38, enterStart, full)
assert.ok(at38.miniOpacity === 0, 'mini bar finishes handoff at 38%')
assert.ok(at38.bgOpacity > 0 && at38.bgOpacity < 1, 'background opens before shell finishes')
const at86 = sampleEnterFrame(0.86, enterStart, full)
assert.ok(near(at86.shellScale, PC_LYRICS_TIMING.shellScale, 1e-6), 'shell reaches depth scale at 86%')
assert.ok(near(at86.shellOpacity, PC_LYRICS_TIMING.shellOpacity, 1e-6), 'shell reaches depth opacity at 86%')
assert.ok(at86.metaOpacity > 0 && at86.metaOpacity <= 1, 'meta staggers in after 90ms')
assert.ok(near(at86.lyricsY, 0, 1), 'lyrics staged upward by 86%')
const enterEnd = sampleEnterFrame(1, enterStart, full)
assert.equal(enterEnd.targetOpacity, 1)
assert.equal(enterEnd.flyerOpacity, 0)
assert.deepEqual(enterEnd.flyerRect, full)

const exitBegin = exitStart(full, mini)
const exitClear = sampleExitFrame(0.42, exitBegin, mini)
assert.equal(exitClear.metaOpacity, 0, 'exit clears controls first')
assert.equal(exitClear.lyricsOpacity, 0, 'exit clears lyrics first')
assert.ok(exitClear.shellScale < 1 && exitClear.shellScale > PC_LYRICS_TIMING.shellScale, 'shell returns while controls leave')
assert.equal(exitClear.flyerOpacity > 0, true, 'flyer still carries artwork while returning')
const exitEnd = sampleExitFrame(1, exitBegin, mini)
assert.deepEqual(exitEnd.flyerRect, mini)
assert.equal(exitEnd.flyerOpacity, 0)
assert.equal(exitEnd.sourceOpacity, 1)
assert.equal(exitEnd.miniOpacity, 1)
assert.ok(near(exitEnd.shellScale, 1, 1e-6) && near(exitEnd.shellOpacity, 1, 1e-6))
assert.equal(exitEnd.bgOpacity, 0)

// 无封面兜底
const fallback = sampleEnterFrame(0.5, enterStart, full, PC_LYRICS_TIMING.enterMs, false)
assert.equal(fallback.flyerOpacity, 0)
assert.equal(fallback.targetOpacity, 1)
assert.equal(fallback.sourceOpacity, 1)

// 拖拽进度使用线性几何
const dragMid = sampleDragFrame(0.5, mini, full)
assert.ok(near(dragMid.flyerRect.left, (mini.left + full.left) / 2), 'drag flyer follows pointer progress')
assert.ok(near(dragMid.shellScale, 1 - (1 - PC_LYRICS_TIMING.shellScale) * easeApple(0.5 / 0.86), 1e-6))
const dragEnd = sampleDragFrame(1, mini, full)
assert.equal(dragEnd.targetOpacity, 1)
assert.equal(dragEnd.flyerOpacity, 0)

// Flyer 按目标槽位尺寸作为原生盒，仅缩放比例
const frame = openFrame(full, mini)
const scale = flyerScale({ ...frame, flyerRect: mini }, full)
assert.ok(near(scale.sx, mini.width / full.width))
assert.ok(near(scale.sy, mini.height / full.height))

// 可中断状态机
let now = 0
let nextId = 0
const frames = new Map<number, (time: number) => void>()
const scheduler: TransitionScheduler = {
  now: () => now,
  request: callback => { const id = ++nextId; frames.set(id, callback); return id },
  cancel: id => { frames.delete(id) },
}
const events: string[] = []
const seen: number[] = []
let last!: ReturnType<typeof sampleEnterFrame>
const transition = new PcLyricsTransition({
  scheduler,
  reducedMotion: () => false,
  onFrame: value => { last = value; seen.push(value.flyerRect.left) },
  onStateChange: state => events.push(state),
  onComplete: state => events.push(`complete:${state}`),
})
const step = (ms: number) => {
  now += ms
  const pending = [...frames.values()]
  frames.clear()
  pending.forEach(callback => callback(now))
}

assert.equal(transition.exit({ start: exitStart(full, mini), full, mini }), false, 'exit from closed is ignored')
assert.equal(transition.enter({ start: enterStart, full, mini }), true)
assert.equal(transition.state, 'entering')
assert.equal(frames.size, 1)
step(220)
assert.ok(last.flyerRect.left > mini.left && last.flyerRect.left < full.left, 'enter is mid flight')
const midSnapshot = { ...last }

// 进入途中打断 → 折返退出
assert.equal(transition.exit({ start: midSnapshot, full, mini }), true)
assert.equal(transition.state, 'exiting')
assert.equal(frames.size, 1, 'old rAF canceled on interrupt')
const cancelCount = frames.size
step(160)
assert.ok(frames.size <= 1, 'reverse keeps a single active frame')
const exitingSnapshot = { ...last }

// 退出途中再次进入
assert.equal(transition.enter({ start: exitingSnapshot, full, mini }), true)
assert.equal(transition.state, 'entering')
assert.equal(frames.size, 1, 'no duplicate frame loop after second interrupt')
step(440)
assert.equal(transition.state, 'open')
assert.equal(frames.size, 0, 'rAF stops after settle')
assert.deepEqual(events.filter(item => item.startsWith('complete:')), ['complete:open'])
assert.ok(cancelCount >= 1 && seen.length >= 3)
assert.equal(transition.enter({ start: enterStart, full, mini }), false, 'enter while open is ignored')

// 减弱动态效果：160ms 透明度交叉，不缩放 / 不位移
let reducedFrames = 0
let reducedScale = 0
const reduced = new PcLyricsTransition({
  scheduler,
  reducedMotion: () => true,
  onFrame: value => { reducedFrames++; reducedScale = value.shellScale; assert.equal(value.miniY, 0); assert.equal(value.flyerOpacity, 0) },
})
reduced.enter({ start: enterStart, full, mini })
assert.equal(reduced.state, 'entering')
step(1)
step(160)
assert.equal(reduced.state, 'open')
assert.equal(reducedScale, 1)
assert.ok(reducedFrames >= 2)

// cancel 清理
reduced.exit({ start: exitStart(full, mini), full, mini })
assert.equal(frames.size, 1)
reduced.cancel()
assert.equal(reduced.state, 'closed')
assert.equal(frames.size, 0)

console.log('pc lyrics transition: inverse geometry, bezier bounds, timeline, fallback, drag and interrupt passed')
