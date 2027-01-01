import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [pc, mobile, menu, nested, focus, dialog] = await Promise.all([
  'src/lib/components/PCPlayer.svelte',
  'apps/mobile/src/components/AppleMusicPlayer.svelte',
  'src/lib/components/PlayerMoreMenu.svelte',
  'src/lib/components/NestedActionSheet.svelte',
  'src/lib/app/menu-focus.ts',
  'src/lib/app/desktop-motion.ts',
].map(read))

assert.match(pc, /menuReturnLabel = menuOriginLabel\[view\] \?\? null/, 'PC remembers the originating action when a playlist subview opens')
assert.match(pc, /add: '添加到歌单', remove: '从歌单移除'/, 'PC has explicit playlist submenu return targets')
assert.match(pc, /if \(!showLyricTools \|\| menuView !== view\) return/, 'stale desktop tick cannot steal focus after closing or switching views')
assert.match(pc, /focusVisibleMenuItem\(menuEl, view === 'main' \? menuReturnLabel : null\)/, 'PC restores focus to the origin or a visible subview control')
assert.match(pc, /if \(menuView !== 'main'\) \{ menuView = 'main'; return \}/, 'Escape backs out of the playlist subview before closing the menu')
assert.match(pc, /function openLyricSettings\(\): void \{[\s\S]*?closeLyricTools\(\);\s*panelState\.open\('lyrics'\)/, 'PC lyric settings open the shared secondary sheet')
assert.doesNotMatch(pc, /SourceSelectionPanel|SongContextStrip|pc-menu-subhead|pc-theme-list/, 'PC secondary panels live in PlayerSecondarySheet, not the action menu')

assert.match(mobile, /playlistTrack = null;\s*closeSecondaryPanel\(\);/, 'dismissing the mobile menu clears nested picker and panel state')
assert.match(mobile, /if \(!showMoreMenu \|\| playlistTrack\?\.id !== id \|\| playlistTrack\.mode !== mode\) return/, 'stale playlist focus waits are ignored after closing')
assert.match(mobile, /if \(showMoreMenu && !playlistTrack\) focusVisibleMenuItem\(moreMenuElement, label\)/, 'non-mobile playlist picker uses the same focus helper as PC')
assert.match(mobile, /if \(\$responsive\.isMobile\) return;\s*await tick\(\)/, 'Android nested picker does not use the desktop DOM focus path')
assert.match(mobile, /if \(playlistTrack\) closePlaylistPicker\(\);\s*else if \(panelState\.panel\) closeSecondaryPanel\(\);\s*else closeMoreMenu\(\)/, 'mobile Escape still walks nested, secondary and parent panels in order')
assert.match(mobile, /blocked: \(\) => !!\(panelState\.panel \|\| showMoreMenu \|\| showLocalQueue\)/, 'mobile gesture gating is unchanged')

assert.match(menu, /use:dialogFocus=\{\(\) => \(onDismiss \?\? onClose\)\?\.\(\)\}/, 'parent menu continues using shared dialog focus/escape')
assert.match(nested, /use:dialogFocus=\{onBack\}/, 'nested Android sheet handles its own back/focus lifecycle')
assert.match(dialog, /if \(top && previous\?\.isConnected\) queueMicrotask/, 'dialog restores focus to a surviving trigger')
assert.match(focus, /item\.getClientRects\(\)\.length > 0 && !item\.closest\('\[hidden\], \[inert\]'\)/, 'focus utility respects hidden and inert actions')
assert.match(focus, /if \(!menu\?\.isConnected\) return false/, 'focus utility rejects detached menus')

console.log('Player menu back stack and cross-runtime focus restoration contracts passed')
