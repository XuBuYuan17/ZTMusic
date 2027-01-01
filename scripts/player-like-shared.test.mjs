import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [pc, mobile, button, motion, renderer] = await Promise.all([
  'src/lib/components/PCPlayer.svelte',
  'apps/mobile/src/components/AppleMusicPlayer.svelte',
  'src/lib/components/PlayerLikeButton.svelte',
  'src/lib/app/mobile-player-motion.ts',
  'src/lib/player-motion/renderer.ts',
].map(read))

for (const [name, shell] of [['PC', pc], ['Android', mobile]]) {
  assert.equal((shell.match(/<PlayerLikeButton\b/g) ?? []).length, 1, name + ' player uses shared favorite action')
  assert.doesNotMatch(shell, /<button class="(?:ly-star-btn|am-mobile-like)"/, name + ' player no longer duplicates favorite markup')
  assert.match(shell, /bili=\{like\.bili\} label=\{like\.label\}.*onToggle=\{like\.toggle\}/, name + ' player forwards the shared like state')
}
assert.match(pc, /<PlayerCore\b/, 'desktop keeps its shared player core')
assert.match(mobile, /<PlayerCore\b/, 'mobile keeps its shared player core')
assert.match(mobile, /<PlayerLikeButton mobile/, 'mobile uses Android-compatible presentation')
assert.match(mobile, /disabled=\{!player\.id\}/, 'mobile disables the action without a track')
assert.match(button, /class:ly-star-btn=\{!mobile\}/, 'desktop favorite retains PC theme selector')
assert.match(button, /class:am-mobile-like=\{mobile\}/, 'mobile favorite retains gesture and layout selector')
assert.match(button, /class:active=\{liked\}/, 'both layouts expose the liked state for theme styling')
assert.match(button, /aria-pressed=\{bili \? undefined : liked\}/g, 'Bilibili favorite keeps non-toggle semantics')
assert.match(button, /disabled=\{disabled \|\| busy\}/g, 'favorite operations disable during network mutations')
assert.match(button, /class:like-pop=\{mutating && liked\}/g, 'both variants retain optimistic animation feedback')
assert.match(button, /import BiliStar from '\.\/ui\/BiliStar\.svelte'/, 'Bilibili uses the textured star component')
assert.match(button, /<BiliStar\b[^>]*filled=\{liked\}/, 'Bilibili star reflects the liked state')
assert.match(button, /name=\{liked \? 'heart-filled' : 'heart'\}/, 'NetEase keeps the heart favorite icon contract')
assert.match(button, /prefers-reduced-motion: reduce/, 'favorite feedback respects reduced motion')
assert.match(motion, /'\.am-mobile-like'/, 'native-style mobile morph still targets the same favorite button')
assert.match(renderer, /\.am-mobile-like/, 'surface renderer still measures the favorite button')

console.log('Shared desktop/Android favorite action, animation selectors and accessibility contracts passed')
