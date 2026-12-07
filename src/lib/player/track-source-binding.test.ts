import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { crossSourceChoice, isCrossSourceFor, readTrackSourceBinding, saveTrackSourceBinding, TRACK_SOURCE_BINDINGS_KEY } from './track-source-binding.ts'

const values = new Map<string, string>()
const store = { getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => { values.set(key, value) } }
const ncm = { id: 1 }
const bili = { id: 'BV1xx411c7mD', source: 'bilibili' as const }
const choice = 'bilibili:BV1xx411c7mD' as const
assert.equal(crossSourceChoice(choice), choice)
assert.equal(crossSourceChoice('bilibili:https://bad.example'), null)
assert.equal(isCrossSourceFor(ncm, choice), true)
assert.equal(isCrossSourceFor(bili, choice), false)
assert.equal(isCrossSourceFor(bili, 'netease:1'), true)
assert.equal(isCrossSourceFor({ id: 1, source: 'local' }, choice), false)
saveTrackSourceBinding(ncm, { choice, quality: 'standard', title: 'Original', artist: 'Artist' }, store)
assert.equal(readTrackSourceBinding(ncm, store)?.choice, choice)
assert.equal(readTrackSourceBinding({ id: '1' }, store)?.choice, choice)
assert.equal(readTrackSourceBinding(bili, store), null)
assert.throws(() => saveTrackSourceBinding(ncm, { choice: 'netease:2', quality: 'standard', title: '', artist: '' }, store))
assert.equal(readTrackSourceBinding(ncm, store)?.choice, choice)
saveTrackSourceBinding(ncm, null, store)
assert.equal(readTrackSourceBinding(ncm, store), null)
values.set(TRACK_SOURCE_BINDINGS_KEY, '{"netease:1":{"choice":"bilibili:bad","quality":"standard"}}')
assert.equal(readTrackSourceBinding(ncm, store), null)

// Shared panel must track a primitive identity, not the repeatedly recreated Android metadata object.
const panel = readFileSync(new URL('../components/LyricMatchPanel.svelte', import.meta.url), 'utf8')
assert.match(panel, /const trackKey = \$derived\(track \? track\.source/)
assert.match(panel, /if \(enabled && key && initializedKey === key\) return/)
assert.match(panel, /if \(!query\) \{ searching = false; return \}/)
assert.match(panel, /searchLyricCandidates\(target, query, filter/)
assert.match(panel, /oninput=\{\(\) => \{ generation\+\+/)
console.log('Track bindings and lyric search draft guards passed')

const component = (name: string) => readFileSync(new URL('../components/' + name + '.svelte', import.meta.url), 'utf8')
const unified = component('SourceSelectionPanel')
const audio = component('AudioSourcePanel')
assert.match(unified, /audioVisited/)
assert.match(unified, /lyricsVisited/)
assert.match(unified, /hidden=\{tab !== 'audio'\}/)
assert.match(unified, /hidden=\{tab !== 'lyrics'\}/)
assert.match(component('PCPlayer'), /<SourceSelectionPanel/)
assert.match(component('PlayerSecondarySheet'), /<SourceSelectionPanel/)
assert.match(audio, /onclick=\{\(\) => chooseOrdinary\(option\.id\)\}/)
assert.match(audio, /<footer class="source-actions">/)
assert.match(audio, /if pendingCross/)
assert.match(panel, /\{@render candidateRow\(item\)\}/)
assert.match(panel, /<footer class="lyric-actions">/)
assert.match(panel, /!event\.isComposing/)
console.log('Unified selector: tab lifecycle, immediate source choice, inline preview and separate action regions')

const service = readFileSync(new URL('../../../plugins/tauri-plugin-zt-player/android/src/main/java/PlaybackService.kt', import.meta.url), 'utf8')
assert.match(service, /if \(playbackState == Player\.STATE_READY\)[\s\S]*?if \(pending\.remember\) resolver\.rememberBinding/)
const switchCommand = service.slice(service.indexOf('private fun switchSource('), service.indexOf('private fun applyMode('))
assert.doesNotMatch(switchCommand, /resolver\.rememberBinding\(/)
assert.match(switchCommand, /rollbackSourceSwitch\(pending\)/)
assert.match(switchCommand, /15000L/)
assert.match(service, /put\("sourceSwitchStatus", sourceSwitchStatus\)/)
console.log('Native source transaction: binding commit, timeout and acknowledgement guards')

assert.match(component('PCPlayer'), /menuView === 'quality' \|\| menuView === 'lyrics' \? 560 : 300/)
assert.match(unified, /repeating-radial-gradient/)
const shell = readFileSync(new URL('../../styles/shell.css', import.meta.url), 'utf8')
assert.match(shell, /\.app-shell\s*\{[\s\S]*?padding: 0;\s*gap: 10px;/)
assert.match(shell, /\.sidebar\s*\{[\s\S]*?border-radius: 0 var\(--radius-lg\) var\(--radius-lg\) 0;/)
assert.match(shell, /\.main-area\s*\{[\s\S]*?border-radius: var\(--radius-lg\) 0 0 var\(--radius-lg\);/)
