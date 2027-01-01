import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
const entry = await readFile(new URL('../../main.js', import.meta.url), 'utf8')
const imports = [...entry.matchAll(/^import '([^']+\.css)'/gm)].map(match => match[1])
assert.deepEqual(imports, [
  "./app.css",
  "./styles/shell.css",
  "./styles/wallpaper.css",
  "./styles/search-overlay.css",
  "./styles/player-bar.css",
  "./styles/theme-transition.css",
  "./styles/loading.css",
  "./styles/home.css",
  "./styles/library.css",
  "./styles/content.css",
  "./styles/lyrics.css",
  "./styles/explore.css",
  "./styles/daily-editorial.css",
  "./styles/lyrics/player.css",
  "./styles/lyrics/context.css",
  "./styles/lyrics/controls.css",
  "../apps/mobile/src/styles/lyrics/mobile.css",
  "./app-pc.css",
  "./styles/product-polish.css",
  "./styles/desktop-system.css",
  "../apps/mobile/src/styles/app-mobile.css",
  "../apps/mobile/src/styles/mobile/lyrics.css",
  "../apps/mobile/src/styles/mobile/responsive.css",
  "../apps/mobile/src/styles/mobile/search.css",
  "../apps/mobile/src/styles/mobile/artist.css",
  "../apps/mobile/src/styles/mobile/playlist-motion.css",
  "../apps/mobile/src/styles/mobile/playlist-layout.css",
  "../apps/mobile/src/styles/mobile/action-panels.css",
  "../apps/mobile/src/styles/mobile/interaction-polish.css",
  "../apps/mobile/src/styles/mobile/library-appearance.css",
  "./styles/design-system.css",
  "./styles/local-music.css"
], 'global stylesheet order is a compatibility contract; update ownership notes when deliberately changing it')
assert.equal(new Set(imports).size, imports.length)
const responsive = await readFile(new URL('../../../apps/mobile/src/styles/mobile/responsive.css', import.meta.url), 'utf8')
assert.ok(!responsive.includes('.liked-skeleton-row') && !responsive.includes('.liked-empty'), 'retired page states do not regain legacy overrides')
console.log('CSS ownership: import order and retired states passed')
