import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const [source, layout] = await Promise.all([
  readFile(new URL('./PlaylistHero.svelte', import.meta.url), 'utf8'),
  readFile(new URL('../../../apps/mobile/src/styles/mobile/playlist-layout.css', import.meta.url), 'utf8'),
])

assert.match(source, /trackIds\?: unknown\[\]/, 'playlist detail exposes full track ids to the hero')
assert.match(source, /detail\?\.trackIds\?\.length \? detail\.trackIds : detail\?\.tracks \|\| \[\]/, 'full playlist ids win over partially loaded tracks')
assert.match(source, /const containsCurrentTrack = \$derived\(/, 'hero derives playback ownership from the current player track')
// 暂停/继续的语义已抽到 playlist-hero-content.ts（行为由 playlist-hero-content.test.ts 覆盖）
assert.match(source, /heroPlayback\(\{/, 'playback semantics come from the tested pure helper')
assert.match(source, /if \(playback\.mode === 'toggle'\) player\.togglePlay\(\)/, 'current playlist track toggles the shared player instead of replaying the queue')
assert.match(source, /disabled=\{playback\.disabled\}/, 'pause and resume remain available even when a search hides all rows')
assert.doesNotMatch(source, /ownsPlayback/, 'hero must not keep a local playback ownership flag that goes stale after external track changes')

assert.match(source, /class="editorial-hero playlist-detail-hero[^"]*"/, 'playlist hero follows the shared editorial layout')
assert.match(source, /class="editorial-back"[\s\S]*BackButton tone="overlay"/, 'back control sits on the left inside the hero')
assert.match(source, /class="editorial-actions playlist-hero-actions"/, 'primary and secondary actions share the editorial action row')
assert.match(source, /class:editorial-hero--compact=\{mobile\}/, 'mobile hero uses the compact editorial variant')
assert.match(layout, /playlist-hero-actions[\s\S]*gap: 8px/, 'mobile action controls keep compact spacing')
assert.match(layout, /playlist-play-btn[\s\S]*min-height: 42px/, 'primary play target remains comfortable in the compact hero')

console.log('Playlist hero: playback state and compact mobile hierarchy are guarded')
