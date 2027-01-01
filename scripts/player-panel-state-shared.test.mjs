import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [controller, pc, mobile, sheet, handle] = await Promise.all([
  'src/lib/composables/useSurfacePanelState.svelte.ts',
  'src/lib/components/PCPlayer.svelte',
  'apps/mobile/src/components/AppleMusicPlayer.svelte',
  'src/lib/components/PlayerSecondarySheet.svelte',
  'src/lib/components/ui/SheetHandle.svelte',
].map(read))

assert.match(controller, /export type SurfaceContextPanel = 'songs' \| 'playlists' \| 'comments'/)
assert.match(controller, /export type SurfacePanel = SurfaceContextPanel \| 'quality' \| 'theme' \| 'lyrics'/)
assert.match(controller, /context = isSurfaceContextPanel\(next\) \? next : null/, 'non-context panels must not inherit stale context')
assert.match(controller, /function close\(\) \{\s*panel = null\s*context = null/, 'closing clears secondary panel and context together')
assert.match(controller, /function setContext\(next: SurfaceContextPanel \| null\) \{\s*context = next/, 'context tabs do not force nested sheet dismissal')

for (const [name, source] of [['PC', pc], ['mobile', mobile]]) {
  assert.match(source, /useSurfacePanelState\(\)/, name + ' player uses the same state controller')
  assert.doesNotMatch(source, /let contextPanelRequest = \$state/, name + ' player has no legacy context state')
}
assert.match(pc, /panelState\.open\(type\)/, 'PC context actions open through shared state')
assert.match(pc, /if \(menuView !== 'main'\) \{ menuView = 'main'; return \}/, 'desktop Escape still backs out of child view first')
assert.match(pc, /<PlayerSecondarySheet/, 'desktop mounts the shared secondary sheet instead of a separate context panel')
assert.doesNotMatch(pc, /SongContextStrip|ly-context-detail|SourceSelectionPanel/, 'desktop has no bespoke secondary panel implementation')
assert.match(pc, /panel=\{panelState\.panel\}/, 'desktop secondary sheet renders the shared active panel')
assert.match(pc, /contextPanel=\{panelState\.context\}/, 'desktop secondary sheet receives shared context')

assert.match(mobile, /panelState\.open\(panel\)/, 'mobile secondary panels use shared state')
assert.match(mobile, /panelState\.close\(\)/, 'mobile closes both panel and context')
assert.match(mobile, /if \(playlistTrack\) closePlaylistPicker\(\);\s*else if \(panelState\.panel\) closeSecondaryPanel\(\);\s*else closeMoreMenu\(\)/, 'mobile Escape still prioritizes playlist, secondary panel then menu')
assert.match(mobile, /blocked: \(\) => !!\(panelState\.panel \|\| showMoreMenu \|\| showLocalQueue\)/, 'Android cover gestures stay blocked by overlays')
assert.match(mobile, /panel=\{panelState\.panel\}/, 'secondary sheet renders shared active panel')
assert.match(mobile, /contextPanel=\{panelState\.context\}/, 'secondary sheet receives shared context')
assert.doesNotMatch(mobile, /let secondaryPanel = \$state|let contextPanelRequest = \$state/, 'old mobile panel stores are gone')

assert.match(sheet, /export type Panel = SurfacePanel/, 'secondary sheet uses the single panel vocabulary')
assert.match(sheet, /export type StripPanel = SurfaceContextPanel/, 'context panel types no longer drift')
assert.match(sheet, /<NestedActionSheet\b/, 'Android nested sheet remains unchanged')
assert.match(sheet, /<SheetHandle onClose=/, 'non-nested sheet uses shared handle')
assert.doesNotMatch(sheet, /use:mobileDrag/, 'no independent drag handler remains in secondary sheet')
assert.match(handle, /use:mobileDrag=\{\{ close, panel: true \}\}/, 'shared handle still preserves Android drag-to-close')

console.log('Player context/secondary state and platform-specific back/gesture contracts passed')
