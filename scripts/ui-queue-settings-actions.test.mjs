import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [queue, actions, settings, toggle, plugins, bilibili, lx, login] = await Promise.all([
  'src/lib/components/QueuePanel.svelte',
  'src/lib/components/ui/IconActionButton.svelte',
  'src/lib/pages/Settings.svelte',
  'src/lib/components/ui/ToggleSwitch.svelte',
  'src/lib/components/SourcePluginSettings.svelte',
  'src/lib/components/BilibiliSettings.svelte',
  'src/lib/components/LxSourceSettings.svelte',
  'src/lib/components/LoginOverlay.svelte',
].map(read))

assert.equal((queue.match(/<IconActionButton\b/g) ?? []).length, 2, 'queue header uses shared icon actions')
assert.match(queue, /class="queue-close-btn" icon="music"/, 'locate-current control keeps its selector')
assert.match(queue, /class="queue-close-btn" icon="close"/, 'close control keeps its selector')
assert.doesNotMatch(queue, /<button class="queue-close-btn"/, 'no copied queue icon buttons')
assert.match(queue, /<SheetHandle/, 'queue retains the shared dismissal handle')
assert.match(queue, /<button class="queue-drag-handle"/, 'Android queue item drag gesture remains native to the row')
assert.match(queue, /queueEdits\.askClear/, 'queue clearing still uses the undo-aware action')
assert.doesNotMatch(queue, /@media\s*\([^)]*width:/, 'queue layout follows runtime rather than viewport width')
assert.match(queue, /@media \(prefers-reduced-motion: no-preference\)\s*\{\s*:global\(html:not\(\.mobile-runtime\)\) \.queue-panel\s*\{\s*animation: slideIn/, 'desktop-only queue entrance respects reduced motion')
assert.doesNotMatch(queue, /transition:\s*all\b/, 'queue transitions name their properties')
assert.match(actions, /class: className = ''/, 'shared button accepts local layout class without changing defaults')

assert.equal((settings.match(/<ToggleSwitch\b/g) ?? []).length, 3, 'settings reuse one switch component')
assert.doesNotMatch(settings, /<button class="m-switch"|\.m-switch::before/, 'settings no longer copy switch markup or CSS')
assert.match(settings, /onText=\{t\('common.on'\)\}/, 'localized labels are retained')
assert.match(settings, /disabled=\{loudnessBusy\}/, 'async audio setting remains guarded')
assert.match(settings, /checked=\{wallpaper\.videoPlaying\}/, 'video wallpaper state is retained')
assert.match(toggle, /role="switch"/, 'shared switch uses switch semantics')
assert.match(toggle, /aria-checked=\{checked\}/, 'shared switch exposes aria-checked state')
assert.doesNotMatch(toggle, /aria-pressed/, 'shared switch does not mix toggle-button aria-pressed')
assert.match(toggle, /event\.key === ' '[\s\S]*stopPropagation\(\)/, 'space toggles switch without triggering global playback shortcut')
assert.match(toggle, /\{checked \? onText : offText\}/, 'screen-reader on/off text is retained')
assert.match(toggle, /\.m-switch\.on::after/, 'the moving thumb keeps its on-state styling')
assert.match(toggle, /prefers-reduced-motion: reduce/, 'the switch respects reduced motion')

assert.equal((plugins.match(/<ToggleSwitch\b/g) ?? []).length, 2, 'source plugin settings reuse ToggleSwitch on both layouts')
assert.doesNotMatch(plugins, /\.source-toggle\b|class="source-toggle"/, 'source plugin settings do not define custom switch markup or CSS')
assert.match(bilibili, /<ToggleSwitch\b/, 'Bilibili folder visibility reuses ToggleSwitch')
assert.doesNotMatch(bilibili, /bili-settings__switch/, 'Bilibili settings do not define custom switch markup or CSS')
assert.match(lx, /<ToggleSwitch\b/, 'LX source toggle reuses ToggleSwitch')
assert.doesNotMatch(lx, /lx-toggle/, 'LX source settings do not define custom switch markup or CSS')

assert.match(login, /<SheetHandle\b/, 'login overlay uses shared SheetHandle')
assert.doesNotMatch(login, /class="m-sheet-handle"/, 'login overlay does not hand-roll m-sheet-handle')

console.log('Shared queue icon actions, settings toggles and login handle contracts passed')
