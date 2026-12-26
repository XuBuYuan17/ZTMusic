import assert from 'node:assert/strict'
import { createHandDeck, type HandDeckHost } from './hand-deck.ts'

class CardStyle {
  private map: Record<string, string> = {}
  writes = 0
  get zIndex() { return this.map.zIndex ?? '' }
  set zIndex(value: string) { this.map.zIndex = value }
  get opacity() { return this.map.opacity ?? '' }
  set opacity(value: string) { this.map.opacity = value; this.writes++ }
  get filter() { return this.map.filter ?? '' }
  set filter(value: string) { this.map.filter = value; this.writes++ }
  get transform() { return this.map.transform ?? '' }
  set transform(value: string) { this.map.transform = value; this.writes++ }
  get pointerEvents() { return this.map.pointerEvents ?? '' }
  set pointerEvents(value: string) { this.map.pointerEvents = value; this.writes++ }
  get visibility() { return this.map.visibility ?? '' }
  set visibility(value: string) { this.map.visibility = value }
}

function cardNode() {
  return {
    style: new CardStyle(),
    classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 300, height: 240, right: 300, bottom: 240 }),
  }
}

const children = [cardNode(), cardNode(), cardNode()]
const styleSet = new Map<string, string>()
const stage = {
  children,
  offsetParent: {},
  style: { setProperty: (name: string, value: string) => styleSet.set(name, value) },
  classList: { add() {}, remove() {}, toggle() {}, contains: () => false },
  getBoundingClientRect: () => ({ left: 0, top: 0, width: 340, height: 340, right: 340, bottom: 340 }),
  closest: () => null,
  getClientRects: () => [{}],
}
const cards = [
  { id: 'a', name: 'A', cover: '', count: 1, kind: 'owned' as const },
  { id: 'b', name: 'B', cover: '', count: 2, kind: 'owned' as const },
  { id: 'c', name: 'C', cover: '', count: 3, kind: 'owned' as const },
]
let focus = 0
let wakes = 0
const host: HandDeckHost = {
  stage: () => stage as unknown as HTMLElement,
  cards: () => cards,
  focus: () => focus,
  setFocus: (index: number) => { focus = index },
  isMobile: () => true,
  open: () => {},
  orbs: () => ({ primary: null, secondary: null }),
  wake: () => { wakes++ },
}

const deck = createHandDeck(host)
deck.sync('a\u0001b\u0001c')
assert.ok(wakes > 0, 'initial deal asks the owner to schedule frames')
let now = performance.now() + 1000
const totalWrites = () => children.reduce((sum, child) => sum + child.style.writes, 0)
let settled = false
let settledTickWrites = -1
let frames = 0
while (frames < 1200) {
  const before = totalWrites()
  const active = deck.tick(now, 0.016)
  const after = totalWrites()
  frames++
  now += 16
  if (!active) { settled = true; settledTickWrites = after - before; break }
}
assert.equal(settled, true, 'deck settles and reports no more frames are needed')
assert.equal(settledTickWrites, 0, 'the idle tick performs no DOM style writes')
assert.ok(frames < 600, `deal settles within a few seconds (${frames} frames)`)
assert.ok(totalWrites() > 0, 'deal animation actually wrote card styles before settling')

focus = 2
assert.equal(deck.tick(now, 0.016), true, 'changing focus wakes motion again')
assert.ok(totalWrites() > 0)
deck.destroy()
console.log(`hand deck: idle rAF stops, zero idle writes, refocus resumes motion (${frames} frames)`)
