import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const source = await readFile(new URL('./SongRow.svelte', import.meta.url), 'utf8')
assert.match(source, /\.song-row-quality\s*\{[^}]*display:\s*none/, 'mobile keeps its page-specific badge visibility')
assert.match(source, /:global\(html:not\(\.mobile-runtime\)\) \.song-row-quality\s*\{[^}]*display:\s*inline-flex/, 'desktop lists share the mobile quality badge')
assert.match(source, /data-quality="Hi-Res"/, 'Hi-Res badge keeps its distinct tone')
assert.match(source, /data-quality="FLAC"/, 'FLAC badge follows the shared accent token')
console.log('song row quality: desktop lists now show the mobile quality badge')
