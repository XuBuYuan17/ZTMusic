import assert from 'node:assert/strict'
import { mobilePageSwipe } from './mobile-page-swipe.ts'

class Events {
  handlers = new Map<string, Set<(event: unknown) => void>>()
  captured: number | null = null
  addEventListener(name: string, handler: (event: unknown) => void) {
    if (!this.handlers.has(name)) this.handlers.set(name, new Set())
    this.handlers.get(name)!.add(handler)
  }
  removeEventListener(name: string, handler: (event: unknown) => void) {
    this.handlers.get(name)?.delete(handler)
    if (!this.handlers.get(name)?.size) this.handlers.delete(name)
  }
  setPointerCapture(id: number) { this.captured = id }
  hasPointerCapture(id: number) { return this.captured === id }
  releasePointerCapture() { this.captured = null }
  emit(name: string, extra: Record<string, unknown> = {}) {
    const event = {
      type: name, pointerId: 1, isPrimary: true, button: 0, pointerType: 'touch',
      clientX: 100, clientY: 100, timeStamp: 100, cancelable: true,
      target: { closest: () => null }, detail: 1, prevented: false, stopped: false,
      preventDefault() { this.prevented = true },
      stopImmediatePropagation() { this.stopped = true },
      ...extra,
    }
    for (const handler of [...(this.handlers.get(name) ?? [])]) handler(event)
    return event
  }
}

function makePage() {
  const values = new Map<string, string>()
  return {
    style: {
      transition: '',
      get translate() { return values.get('translate') ?? '' },
      set translate(value: string) { values.set('translate', value) },
      removeProperty(name: string) { values.delete(name) },
    },
  }
}

globalThis.document = {
  documentElement: { classList: { contains: (name: string) => name === 'mobile-runtime' } },
} as unknown as Document
globalThis.window = Object.assign(new Events(), { matchMedia: () => ({ matches: false }) }) as unknown as Window & typeof globalThis
globalThis.getComputedStyle = (() => ({ overflowX: 'hidden' })) as unknown as typeof getComputedStyle

const node = new Events() as unknown as HTMLElement & Events
const page = makePage()
;(node as unknown as { querySelector: () => unknown }).querySelector = () => page
const swipes: number[] = []
let enabled = true
const action = mobilePageSwipe(node, {
  enabled: () => enabled,
  canSwipe: (direction) => direction === 1 ? true : false,
  onSwipe: (direction) => swipes.push(direction),
})

node.emit('pointerdown', { timeStamp: 0 })
node.emit('pointermove', { clientX: 30, timeStamp: 80 })
assert.match(page.style.translate, /px 0px$/, 'horizontal drag follows the active page')
node.emit('pointerup', { clientX: 20, timeStamp: 100 })
assert.deepEqual(swipes, [1], 'left swipe switches to the next dock tab')
assert.equal(page.style.translate, '', 'committed swipe resets inline translation before navigation')
assert.ok(node.emit('click').stopped, 'the release click cannot activate the old page')

node.emit('pointerdown', { timeStamp: 0 })
assert.ok(!node.emit('click').prevented, 'a fresh press clears unused click suppression')
node.emit('pointermove', { clientX: 180, timeStamp: 80 })
assert.equal(swipes.length, 1, 'a direction without a neighbor does not commit')
node.emit('pointerup', { clientX: 190, timeStamp: 100 })
assert.equal(page.style.translate, '', 'blocked edge swipe returns to rest')

node.emit('pointerdown', { timeStamp: 0 })
node.emit('pointermove', { clientX: 100, clientY: 240, timeStamp: 80 })
node.emit('pointerup', { clientX: 120, clientY: 240, timeStamp: 100 })
assert.equal(swipes.length, 1, 'vertical scrolling keeps page ownership')

for (const extra of [
  { pointerType: 'mouse' },
  { target: { closest: () => ({ tagName: 'INPUT' }) } },
]) {
  node.emit('pointerdown', extra)
  node.emit('pointermove', { clientX: 20 })
  node.emit('pointerup', { clientX: 20 })
}
assert.equal(swipes.length, 1, 'controls and mouse input do not trigger page swipes')

enabled = false
node.emit('pointerdown', { timeStamp: 0 })
node.emit('pointermove', { clientX: 20, timeStamp: 80 })
node.emit('pointerup', { clientX: 20, timeStamp: 100 })
assert.equal(swipes.length, 1, 'disabled pages ignore swipes')

action.destroy()
console.log('mobile page swipe: direction, edge, vertical scroll, controls and cleanup passed')
