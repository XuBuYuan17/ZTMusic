import assert from 'node:assert/strict'
import { menuKeyIndex, placeLyricMenu, placePointMenu } from './lyric-menu.ts'

assert.deepEqual(
  placePointMenu({ x: 80, y: 90 }, 278, 200, 1280, 800, 38),
  { left: 80, top: 90, width: 278, maxHeight: 738 },
  'pointer menus preserve their natural position when there is room',
)

assert.deepEqual(
  placePointMenu({ x: 1200, y: 760 }, 278, 200, 1280, 800, 38),
  { left: 990, top: 588, width: 278, maxHeight: 738 },
  'pointer menus stay inside the viewport near the lower-right edge',
)

assert.deepEqual(
  placePointMenu({ x: 190, y: 760 }, 278, 1000, 200, 800, 38),
  { left: 12, top: 50, width: 176, maxHeight: 738 },
  'narrow viewports shrink width and tall menus receive a scrollable height bound',
)

const anchored = placeLyricMenu({ left: 900, right: 940, bottom: 80 }, 240, 200, 1000, 800, 38)
assert.equal(anchored.left, 650, 'button menus flip to the left when the right side is too narrow')
assert.equal(anchored.top, 50, 'button menus respect the window chrome safe inset')

assert.equal(menuKeyIndex('ArrowDown', 0, 3), 1)
assert.equal(menuKeyIndex('ArrowUp', 0, 3), 2)
assert.equal(menuKeyIndex('Home', 2, 3), 0)
assert.equal(menuKeyIndex('End', 0, 3), 2)
assert.equal(menuKeyIndex('Escape', 0, 3), null)

console.log('Shared menu positioning: pointer bounds, anchor flip, viewport sizing and keyboard navigation passed')
