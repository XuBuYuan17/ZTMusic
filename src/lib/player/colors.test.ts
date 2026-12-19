import assert from 'node:assert/strict'
import { dominantColor } from './colors.ts'

function pixels(entries: Array<[number, number, number, number]>): Uint8ClampedArray {
  const data = new Uint8ClampedArray(entries.length * 4)
  entries.forEach(([r, g, b, a], index) => data.set([r, g, b, a], index * 4))
  return data
}

const white = Array.from({ length: 100 }, () => [245, 245, 245, 255] as [number, number, number, number])
const blue = Array.from({ length: 30 }, () => [48, 112, 188, 255] as [number, number, number, number])
const red = Array.from({ length: 8 }, () => [206, 48, 64, 255] as [number, number, number, number])
const picked = dominantColor(pixels([...white, ...blue, ...red]))
assert.ok(picked, 'a valid pixel sample yields a dominant color')
assert.ok(picked[2] > picked[0] + 60, 'large white areas do not wash the picked color into gray')

const transparent = pixels(Array.from({ length: 40 }, () => [255, 0, 0, 0] as [number, number, number, number]))
assert.equal(dominantColor(transparent), null, 'transparent pixels are ignored')

const gray = dominantColor(pixels(Array.from({ length: 25 }, () => [144, 144, 144, 255] as [number, number, number, number])))
assert.deepEqual(gray, [144, 144, 144], 'neutral covers keep their own tone')

console.log('playlist color extraction: dominant vivid color, transparent filtering and neutral fallback passed')
