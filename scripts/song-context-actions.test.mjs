import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [menu, row, handle] = await Promise.all([
  'src/lib/components/SongContextMenu.svelte',
  'src/lib/components/ui/ActionRow.svelte',
  'src/lib/components/ui/SheetHandle.svelte',
].map(read))

assert.equal((menu.match(/<ActionRow\\b/g) ?? []).length, 12, 'all song actions share ActionRow')
assert.match(menu, /<SheetHandle onClose=/, 'the song sheet uses the shared drag handle')
assert.doesNotMatch(menu, /<button class="song-menu__item|use:mobileDrag/, 'no copied menu action or drag handler')
assert.match(menu, /menu=\\{!\\$responsive\\.isMobile\\}/, 'desktop menu roles and mobile dialog roles remain distinct')
assert.match(menu, /dataPlaylistAction="add"/, 'add-to-playlist keeps the focus restoration marker')
assert.match(menu, /dataPlaylistAction="remove"/, 'remove-from-playlist keeps its action marker')
assert.match(menu, /iconWrapperClass="song-menu__icon"/, 'legacy song menu icon geometry remains supported')
assert.match(menu, /<NestedActionSheet/, 'mobile nested playlist selection keeps its existing sheet')
assert.match(menu, /<SongPlaylistPanel/, 'desktop and mobile playlist selection paths remain mounted')

assert.match(row, /data-playlist-action=\\{dataPlaylistAction\\}/, 'action markers reach the real button')
assert.match(row, /\\{@render children\\?\\.\\(\\)\\}/, 'supplementary artist, album and busy information is rendered')
assert.match(row, /iconWrapperClass/, 'shared row supports existing icon wrapper geometry')
assert.match(handle, /use:mobileDrag=\\{\\{ close, panel: true \\}\\}/, 'shared handle keeps mobile drag-to-dismiss semantics')

console.log('Song context menu actions and platform-specific sheet behavior are shared')
