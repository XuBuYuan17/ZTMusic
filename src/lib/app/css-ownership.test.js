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
  "./styles/lyrics/mobile.css",
  "./app-pc.css",
  "./styles/product-polish.css",
  "./styles/desktop-system.css",
  "./app-mobile.css",
  "./styles/mobile/lyrics.css",
  "./styles/mobile/responsive.css",
  "./styles/mobile/search.css",
  "./styles/mobile/artist.css",
  "./styles/mobile/playlist-motion.css",
  "./styles/mobile/playlist-layout.css",
  "./styles/mobile/action-panels.css",
  "./styles/mobile/interaction-polish.css",
  "./styles/mobile/library-appearance.css",
  "./styles/design-system.css",
  "./styles/local-music.css"
], 'global stylesheet order is a compatibility contract; update ownership notes when deliberately changing it')
assert.equal(new Set(imports).size, imports.length)
const responsive = await readFile(new URL('../../styles/mobile/responsive.css', import.meta.url), 'utf8')
assert.ok(!responsive.includes('.liked-skeleton-row') && !responsive.includes('.liked-empty'), 'retired page states do not regain legacy overrides')
console.log('CSS ownership: import order and retired states passed')
