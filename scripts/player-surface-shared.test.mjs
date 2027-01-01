import assert from 'node:assert/strict'
import { readFile, readdir } from 'node:fs/promises'
import { parse } from 'svelte/compiler'
const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [pc, mobile, lyrics, artwork, css, morph, core] = await Promise.all([
  'src/lib/components/PCPlayer.svelte',
  'apps/mobile/src/components/AppleMusicPlayer.svelte',
  'src/lib/components/PlayerLyrics.svelte',
  'src/lib/components/PlayerArtwork.svelte',
  'src/styles/lyrics/player.css',
  'src/lib/components/PlayerMorph.svelte',
  'src/lib/components/PlayerCore.svelte',
].map(read))
for (const surface of [pc, mobile]) {
  assert.match(surface, /<PlayerCore\b/)
  assert.doesNotMatch(surface, /<(?:PlayerLyrics|PlayerArtwork|PlaybackControls|ProgressBar)\b/)
  assert.match(surface, /buildSurfaceMenu\(/)
  assert.match(surface, /surfaceTrackInfo\(/)
  assert.match(surface, /useSurfaceLyrics\(/)
  assert.match(surface, /useSurfaceShare\(/)
  assert.doesNotMatch(surface, /<AppleMusic(?:Controls|ProgressBar)\b/)
  assert.doesNotMatch(surface, /\{#each lyricState\.lyrics/)
}
assert.doesNotMatch(lyrics, /<LyricWords\b/, 'word-level lyric rendering stays removed')
assert.match(lyrics, /\{#each timelineNodes as node, i\}/, 'lyrics render line-level timeline nodes')
assert.match(lyrics, /LyricSpringEngine/, 'lyrics use the independent spring engine')
assert.doesNotMatch(lyrics, /am-lyrics-fade-top/, 'the permanently hidden top fade is not mounted')
assert.doesNotMatch(mobile, /function handleClose\(/, 'the mobile surface controller owns close transitions')
assert.match(mobile, /onDestroy\(\(\) => \{ modeMotion\.destroy\(\); lyricsPressEnd\(\); \}\)/, 'unmount cancels a pending lyric long press')
assert.match(artwork, /use:progressiveCover/)
const slot = css.match(/\.ly-cover-wrap\s*\{([^}]+)\}/g)?.find(rule => rule.includes('aspect-ratio'))
assert.ok(slot?.includes('aspect-ratio: 1'))
assert.doesNotMatch(slot, /transition:[^;]*\bwidth\b/)
assert.match(css, /\.ly-cover\s*\{\s*position: absolute; inset: 0/)
assert.match(morph, /class="pm-flip-flyer"/)
assert.match(morph, /queryStageEls\(/, 'PC lyrics stage measures the live source and target slots')
assert.match(morph, /cachedCover\(c\)/, 'shared cover transition reuses the warm cover cache')
assert.match(morph, /preloadCover\(c, 600\)/, 'shared cover transition uses the common preload path')
assert.doesNotMatch(morph, /new Image\(/, 'morph must not maintain its own image loader')
console.log('Shared lyric and artwork rendering, square desktop slot and shared animation geometry passed')

const [app, host] = await Promise.all(['src/App.svelte', 'src/lib/components/PlayerSurface.svelte'].map(read))
assert.equal((app.match(/<PlayerSurface\b/g) || []).length, 1)
assert.doesNotMatch(app, /<(?:PlayerMorph|MobilePlayerSurface)\b/)
assert.match(host, /provideSurfaceLyrics\(\(\) => mobile \? show : playerMorph\.active\)/)
assert.match(app, /if \(next\.isMobile\) playerMorph\.reset\(\); else mobileSurface\.reset\(\)/)
assert.match(host, /<MobilePlayerSurface show=\{mobile && show\}/)
const useLyrics = await read('src/lib/composables/useLyrics.svelte.ts')
assert.match(useLyrics, /lyricTrackKey/, 'lyric instances compare the shared track key')
assert.ok(useLyrics.includes("addEventListener('ztmusic:lyrics-changed'") && useLyrics.includes('refresh({ preserve: true })'), 'mini player follows manual lyric source and offset changes')
assert.ok(useLyrics.includes('applyingChange') && useLyrics.includes('setLyricOffset'), 'local lyric mutations do not double-refresh themselves')

for (const component of ['PlayerLyrics', 'PlayerArtwork', 'PlaybackControls', 'ProgressBar']) {
  assert.equal((core.match(new RegExp('<' + component + '\\b', 'g')) || []).length, 1, component + ' has a single shared render site')
}
assert.equal((core.match(/data-surface-track-info/g) || []).length, 1)

const controls = await read('src/lib/components/PlaybackControls.svelte')
assert.doesNotMatch(controls, /^\s*handleButton\(event,/m, 'legacy event-handler fragments must not become button text')

// Svelte can compile orphaned attribute fragments as ordinary visible text.
const sourceRoot = new URL('../src/', import.meta.url)
const markupFiles = (await readdir(sourceRoot, { recursive: true })).filter(name => name.endsWith('.svelte'))
function inspectText(node, file) {
  if (!node || typeof node !== 'object') return
  if (node.type === 'Text') assert.doesNotMatch(node.data ?? '', /\)\}\s*(?:aria-[\w-]+|disabled|on(?:click|pointer\w+))\s*=/, `orphaned handler attributes in ${file}`)
  for (const value of Object.values(node)) {
    if (Array.isArray(value)) value.forEach(child => inspectText(child, file))
    else if (value && typeof value === 'object') inspectText(value, file)
  }
}
for (const file of markupFiles) {
  const source = await readFile(new URL(file.replaceAll('\\', '/'), sourceRoot), 'utf8')
  inspectText(parse(source, { modern: true }).fragment, file)
}
assert.match(app, /playerMorph\.active \? \(playerMorph\.close\(\), true\)/, 'Android back can close the PC player')
