import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
const read = path => readFile(new URL('../'+path, import.meta.url), 'utf8')
const [progress,lyrics,menu,queue] = await Promise.all(['src/lib/components/ProgressBar.svelte','src/lib/components/PlayerLyrics.svelte','src/lib/components/SongContextMenu.svelte','src/lib/components/QueuePanel.svelte'].map(read))
assert.match(progress, /if \(commit\) commitSeek\(\)/)
assert.doesNotMatch(progress, /requestAnimationFrame\(/)
assert.match(progress, /setBooleanSetting\('player_show_remaining'/)
assert.match(lyrics, /if \(browsing\) return;/)
assert.match(lyrics, /cancelLyricScroll\(lyricsEl\)/)
assert.match(lyrics, /onclick=\{resumeFollow\}/)
assert.match(menu, /player\.playNext\(item\)/)
assert.match(menu, /player\.appendQueue\(\[item\]\)/)
assert.match(queue, /aria-label="定位当前歌曲"/)
console.log('UI polish: shared scrub preview, lyrics follow, single-track queue actions and queue locator')
