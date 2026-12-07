import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [pc, mobile, lyrics, artwork, css, morph] = await Promise.all([
  'src/lib/components/PCPlayer.svelte',
  'src/lib/components/AppleMusicPlayer.svelte',
  'src/lib/components/PlayerLyrics.svelte',
  'src/lib/components/PlayerArtwork.svelte',
  'src/styles/lyrics/player.css',
  'src/lib/components/PlayerMorph.svelte',
].map(read))
for (const surface of [pc, mobile]) {
  assert.match(surface, /<PlayerLyrics\b/)
  assert.match(surface, /<PlayerArtwork\b/)
  assert.match(surface, /<PlaybackControls\b/)
  assert.match(surface, /<ProgressBar\b/)
  assert.doesNotMatch(surface, /<AppleMusic(?:Controls|ProgressBar)\b/)
  assert.doesNotMatch(surface, /\{#each lyricState\.lyrics/)
}
assert.match(lyrics, /<LyricWords\b/)
assert.match(lyrics, /\{#each lyricState\.lyrics/)
assert.match(artwork, /use:progressiveCover/)
const slot = css.match(/\.ly-cover-wrap\s*\{([^}]+)\}/g)?.find(rule => rule.includes('aspect-ratio'))
assert.ok(slot?.includes('aspect-ratio: 1'))
assert.doesNotMatch(slot, /transition:[^;]*\bwidth\b/)
assert.match(css, /\.ly-cover\s*\{\s*position: absolute; inset: 0/)
assert.match(morph, /width:\{c\.baseSide\}px;height:\{c\.baseSide\}px/)
console.log('Shared lyric and artwork rendering, square desktop slot and shared animation geometry passed')
