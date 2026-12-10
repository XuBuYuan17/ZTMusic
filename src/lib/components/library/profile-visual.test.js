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

const hero = await read('../UserProfileHero.svelte')
const statGrid = await read('../ui/StatGrid.svelte')
assert.ok(card.includes('<StatGrid') && hero.includes('<StatGrid'), 'own and public profiles reuse one semantic stats grid')
assert.ok(statGrid.includes('<dl') && statGrid.includes('<dt>') && statGrid.includes('<dd>'))
assert.ok(statGrid.includes('tabular-nums') && statGrid.includes('minmax(0, 1fr)'))
assert.ok(visual.includes('infinite alternate paused') && visual.includes('animation-play-state: running'))

const avatar = await read('../ui/ProfileAvatar.svelte')
const identityBadge = await read('../ui/IdentityBadge.svelte')
const connectionChip = await read('../ui/ConnectionChip.svelte')
for (const consumer of [card, hero]) {
  assert.ok(consumer.includes('<ProfileAvatar') && consumer.includes('<IdentityBadge'), 'profiles share avatar and identity labels')
}
assert.ok(avatar.includes('{#key portrait}') && avatar.includes('failedPortrait = portrait') && avatar.includes('portrait !== failedPortrait') && avatar.includes('object-fit: cover'))
assert.ok(identityBadge.includes("kind === 'level'") && identityBadge.includes('overflow-wrap: anywhere'))
assert.ok(card.includes('<ConnectionChip') && connectionChip.includes('{#if onOpen}'))
assert.ok(connectionChip.includes('已连接') && connectionChip.includes('未连接') && connectionChip.includes('focus-visible'))

// Narrow cards flatten decoration without introducing a second identity or stats tree.
assert.match(card, /@container account \(max-width: 719px\)/)
assert.match(card, /\.account-card__info\s*\{\s*display: contents;/)
assert.match(card, /\.account-card__signature\s*\{\s*grid-column: 1 \/ -1;/)
assert.match(card, /\.account-card__stats > div\)[^}]*border: 0;[^}]*background: transparent/)
assert.match(card, /button\.connection-chip\)\s*\{\s*min-height: 44px;/)
