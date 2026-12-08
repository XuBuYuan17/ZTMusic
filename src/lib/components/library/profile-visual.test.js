import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
const read = path => readFile(new URL(path, import.meta.url), 'utf8')
const card = await read('../LibraryAccountCard.svelte')
const visual = await read('./ProfileVisualSlot.svelte')
const library = await read('../../pages/pc/Library.svelte')
const store = await read('../../stores/card-backdrop.svelte.ts')
const settings = await read('../../pages/Settings.svelte')
assert.equal((card.match(/<ProfileVisualSlot /g) || []).length, 1)
assert.equal((card.match(/class="account-card__identity"/g) || []).length, 1)
assert.match(card, /@container account \(min-width: 720px\)/)
assert.match(card, /minmax\(0, 58fr\) minmax\(0, 42fr\)/)
assert.doesNotMatch(card, /\.account-card__social\s*\{[^}]*display:\s*none/)
assert.ok(library.includes("active={router.activeView === 'library'}") && library.includes('playing={player.playing && !player.loading}'))
for (const mode of ['spectrum', 'ambient', 'image', 'html', 'netease']) {
  assert.ok(settings.includes("value: '" + mode + "'"))
  assert.ok(store.includes("'" + mode + "'"))
}
assert.ok(visual.includes('IntersectionObserver') && visual.includes('document.hidden') && visual.includes('prefers-reduced-motion'))
assert.ok(visual.includes('active && visible && !hidden') && visual.includes('enabled && playing && !reduced'))
assert.ok(visual.includes('sandbox="allow-scripts"') && !visual.includes('allow-same-origin') && !visual.includes('innerHTML'))
assert.ok(visual.includes('scaleY(var(--peak))') && visual.includes('<PlayerBackground'))
console.log('library profile: shared responsive structure, visual modes, lifecycle and sandbox checks passed')
