import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const source = await readFile(new URL('./PlaylistHand.svelte', import.meta.url), 'utf8')
assert.match(source, /preloadCover\(card\.cover, size\)/, 'hand deck warms neighboring covers in the background')
assert.match(source, /requestIdleCallback\(run, \{ timeout: 900 \}\)/, 'cover warmup yields to idle time')
assert.match(source, /:global\(html\.mobile-runtime\) \.hand-enter-hint\s*\{[^}]*backdrop-filter:\s*none/, 'mobile hand hint drops backdrop blur')
console.log('playlist hand: neighbor cover preload and mobile hint blur removal passed')
