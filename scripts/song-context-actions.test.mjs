import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [menu, row, handle, playerMenu, position, desktopStyles, mobileStyles] = await Promise.all([
  'src/lib/components/SongContextMenu.svelte',
  'src/lib/components/ui/ActionRow.svelte',
  'src/lib/components/ui/SheetHandle.svelte',
  'src/lib/components/PlayerMoreMenu.svelte',
  'src/lib/app/lyric-menu.ts',
  'src/styles/desktop-system.css',
  'src/styles/mobile/responsive.css',
].map(read))

assert.equal((menu.match(/<ActionRow\b/g) ?? []).length, 12, 'all song actions share ActionRow')
assert.match(menu, /<SheetHandle onClose=/, 'the song sheet uses the shared drag handle')
assert.doesNotMatch(menu, /<button class="song-menu__item|use:mobileDrag/, 'no copied menu action or drag handler')
assert.match(menu, /menu=\{!\$responsive\.isMobile\}/, 'desktop menu roles and mobile dialog roles remain distinct')
assert.match(menu, /dataPlaylistAction="add"/, 'add-to-playlist keeps the focus restoration marker')
assert.match(menu, /dataPlaylistAction="remove"/, 'remove-from-playlist keeps its action marker')
assert.match(menu, /iconWrapperClass="song-menu__icon"/, 'legacy song menu icon geometry remains supported')
assert.match(menu, /class="song-menu zt-menu-surface"/, 'song list menu uses the shared surface contract')
assert.match(menu, /use:menuPosition=\{\{ kind: 'point'/, 'song list menu uses measured pointer positioning')
assert.doesNotMatch(menu, /MENU_HEIGHT|menuLeft|menuTop/, 'song menu no longer guesses its height or clamps coordinates itself')
assert.match(playerMenu, /class="am-more-menu zt-menu-surface"/, 'player menu uses the same shared surface contract')
assert.match(playerMenu, /lyricMenu\(node, \{ anchor: options\.anchor/, 'player menu keeps button anchoring through the shared position engine')
assert.match(position, /export function menuPosition\(/, 'both menu positioning modes share one geometry and event engine')
assert.match(position, /menuPosition\(node, \{ kind: 'anchor'/, 'the player anchor adapter delegates to the shared engine')
assert.match(desktopStyles, /:is\(\.song-menu, \.am-more-menu, \.zt-menu-surface\)/, 'desktop menus share one surface token')
assert.match(mobileStyles, /\.zt-menu-surface/, 'mobile menus keep the shared sheet surface treatment')
assert.match(row, /class:menu=\{menu\}/, 'desktop menu role activates shared row geometry')
assert.match(row, /\.zt-action-row\.menu/, 'shared ActionRow owns compact desktop menu styling')
assert.match(menu, /<NestedActionSheet/, 'mobile nested playlist selection keeps its existing sheet')
assert.match(menu, /<SongPlaylistPanel/, 'desktop and mobile playlist selection paths remain mounted')

assert.match(row, /data-playlist-action=\{dataPlaylistAction\}/, 'action markers reach the real button')
assert.match(row, /\{@render children\?\.\(\)\}/, 'supplementary artist, album and busy information is rendered')
assert.match(row, /iconWrapperClass/, 'shared row supports existing icon wrapper geometry')
assert.match(handle, /use:mobileDrag=\{\{ close, panel: true \}\}/, 'shared handle keeps mobile drag-to-dismiss semantics')

console.log('Song context menu actions and platform-specific sheet behavior are shared')
