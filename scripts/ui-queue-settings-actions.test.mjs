import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [queue, actions, settings, toggle] = await Promise.all([
  'src/lib/components/QueuePanel.svelte',
  'src/lib/components/ui/IconActionButton.svelte',
  'src/lib/pages/Settings.svelte',
  'src/lib/components/ui/ToggleSwitch.svelte',
].map(read))

assert.equal((queue.match(/<IconActionButton\b/g) ?? []).length, 2, 'queue header uses shared icon actions')
assert.match(queue, /class="queue-close-btn" icon="music"/, 'locate-current control keeps its selector')
assert.match(queue, /class="queue-close-btn" icon="close"/, 'close control keeps its selector')
assert.doesNotMatch(queue, /<button class="queue-close-btn"/, 'no copied queue icon buttons')
assert.match(queue, /<SheetHandle/, 'queue retains the shared dismissal handle')
assert.match(queue, /<button class="queue-drag-handle"/, 'Android queue item drag gesture remains native to the row')
assert.match(queue, /queueEdits\.askClear/, 'queue clearing still uses the undo-aware action')
assert.match(actions, /class: className = ''/, 'shared button accepts local layout class without changing defaults')

assert.equal((settings.match(/<ToggleSwitch\b/g) ?? []).length, 3, 'settings reuse one switch component')
assert.doesNotMatch(settings, /<button class="m-switch"|\.m-switch::before/, 'settings no longer copy switch markup or CSS')
assert.match(settings, /onText=\{t\('common.on'\)\}/, 'localized labels are retained')
assert.match(settings, /disabled=\{loudnessBusy\}/, 'async audio setting remains guarded')
assert.match(settings, /checked=\{wallpaper\.videoPlaying\}/, 'video wallpaper state is retained')
assert.match(toggle, /aria-pressed=\{checked\}/, 'toggle-button semantics are unchanged')
assert.match(toggle, /\{checked \? onText : offText\}/, 'screen-reader on/off text is retained')
assert.match(toggle, /\.m-switch\.on::after/, 'the moving thumb keeps its on-state styling')
assert.match(toggle, /prefers-reduced-motion: reduce/, 'the switch respects reduced motion')

console.log('Shared queue icon actions and settings toggle contracts passed')
