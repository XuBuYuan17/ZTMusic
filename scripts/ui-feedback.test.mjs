import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
const read = path => readFile(new URL('../'+path, import.meta.url), 'utf8')
const [like,menu,core,controls,row,list] = await Promise.all(['src/lib/composables/useLike.svelte.ts','src/lib/components/SongContextMenu.svelte','src/lib/components/PlayerCore.svelte','src/lib/components/PlaybackControls.svelte','src/lib/components/SongRow.svelte','src/lib/components/SongList.svelte'].map(read))
assert.match(like, /put\(entryKey, pending\)[\s\S]*await ncm.like/)
assert.match(like, /catch \{[\s\S]*put\(entryKey, before\)/)
assert.match(menu, /useTrackLike\(/)
assert.match(core, /player.retryPlayback\(\)/)
assert.match(controls, /aria-busy=\{loading\}/)
assert.match(list, /sameTrack\(row.source/)
assert.doesNotMatch(list, /stores\/player/)
assert.match(row, /prefers-reduced-motion/)
console.log('UI feedback: shared optimistic like state, loading/retry and provider-aware playback indicators')
