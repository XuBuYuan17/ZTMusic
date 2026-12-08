import assert from 'node:assert/strict'
import { representativeColors, DEFAULT_PALETTE, darkColor, contrast } from './palette.ts'
import { BACKGROUND_PRESETS, normalizeBackground, normalizeBackgroundMotion, usesCoverPalette } from './presets.ts'
const pixels=[255,0,0,255,255,0,0,255,0,0,255,255,0,255,0,0]
const colors=representativeColors(pixels)
assert.deepEqual(colors,[[255,0,0],[0,0,255]])
assert.deepEqual(representativeColors([0,0,0,0]),DEFAULT_PALETTE.colors)
assert.deepEqual(representativeColors([32,32,32,255]),[[32,32,32]])
for(const rgb of [[255,255,255],[255,0,0],[0,255,0],[0,0,255],[128,128,64]] as [number,number,number][]) {
  assert.ok(contrast(darkColor(rgb),[255,255,255])>=4.5)
}
assert.ok(contrast([42,41,38],[224,213,194])>=4.5)
assert.equal(BACKGROUND_PRESETS.length,7)
assert.deepEqual(BACKGROUND_PRESETS.filter(p => usesCoverPalette(p.value)).map(p => p.value), ['aurora','cinema','spotlight','atmosphere','orb'])
assert.equal(normalizeBackground('orb'),'orb')
assert.equal(normalizeBackground('invalid'),'aurora')
assert.equal(normalizeBackgroundMotion('invalid'),'slow')
console.log('ambient palette: alpha, distinct colors, contrast bounds and preset fallback passed')
