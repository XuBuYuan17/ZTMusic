import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { representativeColors, DEFAULT_PALETTE, darkColor, contrast, flowColors, sameFlowColors } from './palette.ts'
import { BACKGROUND_PRESETS, normalizeBackgroundMotion } from './presets.ts'
import { getSetting } from '../utils/settings.ts'
const pixels=[255,0,0,255,255,0,0,255,0,0,255,255,0,255,0,0]
assert.deepEqual(representativeColors(pixels),[[255,0,0],[0,0,255]])
assert.deepEqual(representativeColors([0,0,0,0]),DEFAULT_PALETTE.colors)
assert.deepEqual(representativeColors([32,32,32,255]),[[32,32,32]])
for(const rgb of [[255,255,255],[255,0,0],[0,255,0],[0,0,255],[128,128,64]] as [number,number,number][]) {
  assert.ok(contrast(darkColor(rgb),[255,255,255])>=4.5)
  const result=flowColors({colors:[rgb]})
  assert.equal(result.fields.length,5)
  assert.ok(new Set(result.fields.map(c=>c.join(','))).size>1)
  for(const field of [result.base,...result.fields]) assert.ok(contrast(field,[255,255,255])>=5.5)
}
const multicolor=flowColors({colors:[[255,0,0],[0,255,0],[0,0,255],[255,175,10],[50,0,155]]})
assert.ok(multicolor.fields[0]![0]>multicolor.fields[0]![2])
assert.ok(multicolor.fields[1]![1]>multicolor.fields[1]![0])
assert.ok(multicolor.fields[2]![2]>multicolor.fields[2]![0])
assert.equal(new Set(multicolor.fields.map(c=>c.join(','))).size,5)
assert.deepEqual(flowColors({colors:[]}),flowColors(DEFAULT_PALETTE))
assert.deepEqual(BACKGROUND_PRESETS.map(p=>p.value),['aurora'])
assert.equal(getSetting('player_background','paper'),'aurora')
assert.equal(getSetting('player_background','orb'),'aurora')
assert.equal(normalizeBackgroundMotion('invalid'),'slow')
assert.equal(sameFlowColors(flowColors(DEFAULT_PALETTE),flowColors({colors:DEFAULT_PALETTE.colors.map(c=>[...c])})),true)
assert.equal(sameFlowColors(flowColors({colors:[[255,0,0]]}),flowColors({colors:[[0,0,255]]})),false)

const read=(rel:string)=>readFileSync(new URL(rel,import.meta.url),'utf8')
const bg=read('./PlayerBackground.svelte')
const settings=read('./BackgroundSettings.svelte')
const morph=read('../components/PlayerMorph.svelte')
const mobilePlayer=read('../components/AppleMusicPlayer.svelte')
const pcPlayer=read('../components/PCPlayer.svelte')
const secondarySheet=read('../components/PlayerSecondarySheet.svelte')

assert.doesNotMatch(bg,/<canvas\b/,'player background stays pure CSS without runtime canvas')
assert.match(bg,/class="ambient-sheen"/,'vinyl conic sheen layer is present')
assert.match(bg,/conic-gradient\(/,'vinyl sheen uses CSS conic gradient')
assert.match(bg,/radial-gradient\(circle at 50% 44%/,'darkroom vignette uses radial gradient')
assert.match(bg,/html\.mobile-runtime\[data-theme="light"\] \.ly-fullscreen[\s\S]*background:transparent/,'mobile light theme keeps transparent layer foundation to prevent flash')
assert.match(bg,/html\.mobile-runtime\[data-theme="light"\] \.ly-fullscreen\) \.ambient-layer\.active \{ opacity:\.34; \}/,'mobile light theme uses translucent wash')
assert.match(bg,/:global\(\.surface-transitioning\) \.ambient-field[\s\S]*animation-play-state:paused !important/,'ambient animation pauses during surface transitions')
assert.match(settings,/setPlayerBackgroundMotion\(option\.value\)/,'background settings control shared motion level')
assert.match(morph,/<PlayerBackground\b/,'desktop player mounts PlayerBackground')
assert.match(mobilePlayer,/<PlayerBackground\b/,'mobile player mounts PlayerBackground')
assert.match(mobilePlayer,/surface-transitioning\) \.am-bg/,'mobile player softens background opacity while transitioning')
assert.match(pcPlayer,/<BackgroundSettings\b/,'desktop theme menu mounts BackgroundSettings')
assert.match(secondarySheet,/<BackgroundSettings\b/,'mobile theme sheet mounts BackgroundSettings')

console.log('ambient palette, light-theme anti-flicker, and shared player background contracts passed')
