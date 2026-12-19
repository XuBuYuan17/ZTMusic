/**
 * 队列拖拽排序自检：指针移动超过阈值后换位，落位后清空内联样式并提交一次 move。
 * 跑法：node src/lib/components/queue-drag.test.mjs
 */
import assert from 'node:assert/strict'
import { createQueueDrag } from './queue-drag.ts'

class FakeElement {
  constructor(classes = []) {
    this._classes = new Set(classes)
    this.style = {}
    this.captured = false
    this.classList = {
      add: (...names) => names.forEach(name => this._classes.add(name)),
      remove: (...names) => names.forEach(name => this._classes.delete(name)),
      contains: name => this._classes.has(name),
    }
  }
  closest(selector) { return selector.includes('queue-drag-handle') ? this._handle : null }
  setPointerCapture() { this.captured = true }
  hasPointerCapture() { return this.captured }
  releasePointerCapture() { this.captured = false }
}
class FakeHTMLElement extends FakeElement {}
globalThis.Element = FakeElement
globalThis.HTMLElement = FakeHTMLElement

const listeners = new Map()
globalThis.window = {
  addEventListener: (type, fn) => listeners.set(type, fn),
  removeEventListener: (type) => listeners.delete(type),
}
globalThis.requestAnimationFrame = () => 1
globalThis.cancelAnimationFrame = () => {}

const handle = new FakeElement(['queue-drag-handle'])
const list = new FakeHTMLElement(['queue-list'])
const rows = [0, 1, 2].map(index => {
  const row = new FakeHTMLElement(['queue-item'])
  row._handle = handle
  row._rect = { top: index * 60, left: 0, width: 300, height: 60 }
  row.querySelectorAll = () => []
  return row
})
for (const row of rows) {
  row.getBoundingClientRect = () => row._rect
  row.querySelectorAll = selector => selector === '[data-queue-index]' ? rows : []
  row._handle.getBoundingClientRect = () => ({ top: row._rect.top, left: 0, width: 300, height: 60 })
}
list.querySelectorAll = selector => selector === '[data-queue-index]' ? rows : []
list.getBoundingClientRect = () => ({ top: 0, left: 0, width: 320, height: 300 })
list.scrollTop = 0
list.scrollHeight = 300
list.clientHeight = 300

const moves = []
const drag = createQueueDrag({
  list: () => list,
  queue: () => [{ id: 1 }, { id: 2 }, { id: 3 }],
  move: (from, to) => moves.push([from, to]),
  isMobile: () => false,
})

const pointer = (type, overrides = {}) => ({
  pointerId: 7, pointerType: 'mouse', button: 0, clientX: 100, clientY: 150,
  target: handle, currentTarget: rows[2], cancelable: true, preventDefault() {},
  ...overrides,
})

// 未拖动直接抬手：不应换位，也不应吞掉点击
drag.pointerDown(pointer('pointerdown'), 2)
listeners.get('pointerup')(pointer('pointerup'))
assert.equal(moves.length, 0, 'a plain press must not reorder')
assert.equal(drag.ignoreClick(), false, 'a plain click must still play the track')

// 从第三首拖到第一首
drag.pointerDown(pointer('pointerdown'), 2)
listeners.get('pointermove')(pointer('pointermove', { clientY: 140 }))
assert.ok(rows[2].classList.contains('is-dragging'), 'dragged row lifts out of the list')
assert.ok(list.classList.contains('is-reordering'), 'list enters reorder state')
listeners.get('pointermove')(pointer('pointermove', { clientY: 30 }))
assert.equal(rows[0].style.transform, 'translate3d(0, 60.0px, 0)', 'rows between source and target make room')
listeners.get('pointerup')(pointer('pointerup', { clientY: 30 }))
assert.equal(drag.ignoreClick(), true, 'a completed drag suppresses the click that follows')
await new Promise(resolve => setTimeout(resolve, 200))
assert.deepEqual(moves, [[2, 0]], 'dropping commits one queue move')
assert.equal(rows[2].style.transform, '', 'inline transforms are cleared after drop')
assert.equal(list.classList.contains('is-reordering'), false, 'reorder classes are cleared after drop')
drag.destroy()

console.log('queue drag: threshold, reorder preview, drop commit and click suppression passed')
