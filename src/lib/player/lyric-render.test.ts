import assert from 'node:assert/strict'
import { applyRowVisualTargets, renderIntervalDots, renderRowTransforms } from './lyric-render.ts'
import type { LyricNode } from './lyric-timeline.ts'
import type { LyricRowSpring } from './lyric-spring.ts'

function fakeEl(): HTMLElement {
  const vars = new Map<string, string>()
  return {
    style: {
      transform: '', opacity: '', visibility: '', display: '',
      setProperty(name: string, value: string) { vars.set(name, value) },
      getPropertyValue(name: string) { return vars.get(name) ?? '' },
    },
  } as unknown as HTMLElement
}

function node(kind: 'line' | 'interval', start: number, end: number): LyricNode {
  return { kind, start, end, focusStart: start, text: kind === 'line' ? `line ${start}` : '', translation: '', lineIndex: 0 }
}
function row(kind: 'line' | 'interval', y: number, lineHeight = 60, height = 0): LyricRowSpring {
  return { kind, y, vy: 0, targetY: y, scale: 1, vScale: 0, press: 0, vPress: 0,
    height, vHeight: 0, targetHeight: height, lineHeight, delayUntil: 0 }
}

// ── 1. 屏幕外行撤层，且绝不使用会破坏 offsetHeight 测量的 display:none ──
{
  const els = [fakeEl(), fakeEl(), fakeEl(), fakeEl(), fakeEl()]
  const rows = [
    row('line', 0),        // 视口内
    row('line', 1000),     // 视口下沿附近，仍在 2 屏内 → 保留
    row('line', 1500),     // 超过 2 屏 → 撤层
    row('line', -900),     // 上方超过 1 屏 → 撤层
    row('interval', 100, 60, 54),
  ]
  const nodes = rows.map(r => node(r.kind, 0, 10))
  const cache: string[] = []
  renderRowTransforms(els, rows, nodes, 0, cache, 700)
  assert.equal(els[0]!.style.visibility, '', 'row inside the viewport stays visible')
  assert.equal(els[1]!.style.visibility, '', 'row within one screen of slack stays visible')
  assert.equal(els[2]!.style.visibility, 'hidden', 'row far below the viewport is hidden')
  assert.equal(els[3]!.style.visibility, 'hidden', 'row far above the viewport is hidden')
  assert.equal(els[4]!.style.visibility, '', 'interval row inside the viewport stays visible')
  for (const el of els) assert.equal(el.style.display, '', 'culling must never touch display (breaks offsetHeight)')
  assert.equal(els[2]!.style.transform, '', 'culled rows skip per-frame transform writes')
  rows[2]!.y = 0
  renderRowTransforms(els, rows, nodes, 0, cache, 700)
  assert.equal(els[2]!.style.visibility, '', 'a row returning inside the viewport is shown again')
  assert.ok(els[2]!.style.transform.includes('translate3d'), 'returning rows write their transform before becoming visible')
}

// ── 2. 未测量视口时不做任何剔除 ──
{
  const els = [fakeEl(), fakeEl()]
  const rows = [row('line', 0), row('line', 9000)]
  const nodes = rows.map(r => node(r.kind, 0, 10))
  renderRowTransforms(els, rows, nodes, 0, [], 0)
  assert.equal(els[1]!.style.visibility, '', 'no viewport height means no culling')
}

// ── 3. 手动位移参与判定，拖动时不会误藏刚进入的行 ──
{
  const els = [fakeEl(), fakeEl()]
  const rows = [row('line', 1500), row('line', 1500)]
  const nodes = rows.map(r => node(r.kind, 0, 10))
  renderRowTransforms(els, rows, nodes, -1450, [], 700)
  assert.equal(els[0]!.style.visibility, '', 'manual offset moves the cull window with the list')
  renderRowTransforms(els, rows, nodes, 0, [], 700)
  assert.equal(els[0]!.style.visibility, 'hidden', 'removing the offset hides it again')
}

// ── 4. blur(0px) 会建渲染表面，必须写 none ──
{
  const els = Array.from({ length: 7 }, fakeEl)
  const nodes = els.map(() => node('line', 0, 10))
  const rows = nodes.map((_, i) => row('line', i * 70))
  applyRowVisualTargets(els, nodes, 3, true, false, true)
  assert.equal(els[3]!.style.getPropertyValue('--ly-filter'), 'none', 'the active line carries no filter')
  assert.equal(els[2]!.style.getPropertyValue('--ly-filter'), 'blur(1px)', 'distance 1 blurs by 1px')
  assert.equal(els[0]!.style.getPropertyValue('--ly-filter'), 'blur(3.2px)', 'distance >= 4 clamps to the deepest blur')
  assert.equal(els[3]!.style.opacity, '1', 'active line is opaque')
  assert.notEqual(els[0]!.style.opacity, '1', 'distant lines fade out')
}

// ── 5. 关掉景深开关后整表无滤镜 ──
{
  const els = Array.from({ length: 5 }, fakeEl)
  const nodes = els.map(() => node('line', 0, 10))
  applyRowVisualTargets(els, nodes, 2, true, false, false)
  for (const el of els) assert.equal(el.style.getPropertyValue('--ly-filter'), 'none', 'lyrics_text_blur_effect=false removes every filter')
}

// ── 6. reduce-motion 只撤滤镜，不改透明度语义 ──
{
  const els = Array.from({ length: 4 }, fakeEl)
  const nodes = els.map(() => node('line', 0, 10))
  applyRowVisualTargets(els, nodes, 1, true, true, true)
  for (const el of els) {
    assert.equal(el.style.getPropertyValue('--ly-filter'), 'none', 'reduced motion removes blur')
    assert.equal(el.style.opacity, '1', 'reduced motion keeps every line fully opaque')
  }
}

// ── 7. 间奏点：presence 归零后不再逐帧重写 ──
{
  const dots = [node('interval', 10, 20), node('interval', 100, 110)]
  const dotEls = [
    [fakeEl(), fakeEl(), fakeEl()],
    [fakeEl(), fakeEl(), fakeEl()],
  ]
  const live = renderIntervalDots(dotEls, dots, 15, 1000)
  assert.equal(live, true, 'an interval on screen reports live')
  assert.notEqual(dotEls[0]![0]!.style.transform, '', 'live interval dots get written')
  const before = dotEls[0]![0]!.style.transform
  const dead = renderIntervalDots(dotEls, dots, 50, 2000)
  assert.equal(dead, false, 'once presence reaches zero the caller can stop repainting')
  assert.equal(dotEls[0]![0]!.style.transform, before, 'a retired interval keeps its last frame instead of being rewritten')
}

console.log('lyric render: viewport culling, filter switching and dot liveness passed')
