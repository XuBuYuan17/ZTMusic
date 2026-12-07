import assert from 'node:assert/strict'
import {
  filterAndSortPlaylistTracks, filterPlaylistTracks, sortPlaylistTracks,
  playlistAriaSort,
  playlistSortDirectionLabel,
  playlistSortLabel,
} from './playlist-sort.ts'

const tracks = [
  { name: 'Bravo', ar: [{ name: 'Charlie' }], dt: 200, addTime: 20, playlistIndex: 0 },
  { name: 'alpha', ar: [{ name: 'Delta' }], dt: 100, addTime: 10, playlistIndex: 1 },
  { name: 'Charlie', ar: [{ name: 'Alpha' }], dt: 300, playlistIndex: 2 },
]

assert.deepEqual(filterAndSortPlaylistTracks(tracks, '', 'title', 'asc').map(track => track.name), ['alpha', 'Bravo', 'Charlie'])
assert.deepEqual(filterAndSortPlaylistTracks(tracks, '', 'artist', 'asc').map(track => track.name), ['Charlie', 'Bravo', 'alpha'])
assert.deepEqual(filterAndSortPlaylistTracks(tracks, '', 'duration', 'desc').map(track => track.name), ['Charlie', 'Bravo', 'alpha'])
assert.deepEqual(filterAndSortPlaylistTracks(tracks, '', 'added', 'asc').map(track => track.name), ['alpha', 'Bravo', 'Charlie'])
assert.deepEqual(filterAndSortPlaylistTracks(tracks, '', 'added', 'desc').map(track => track.name), ['Bravo', 'alpha', 'Charlie'])
assert.deepEqual(filterAndSortPlaylistTracks(tracks, 'DELTA', 'title', 'asc').map(track => track.name), ['alpha'])

// 工具栏与表头共用的标签函数
assert.equal(playlistSortLabel('added'), '加入时间')
assert.equal(playlistSortLabel('duration'), '时长')
assert.equal(playlistSortDirectionLabel('added', 'desc'), '最新优先')
assert.equal(playlistSortDirectionLabel('added', 'asc'), '最早优先')
assert.equal(playlistSortDirectionLabel('title', 'asc'), 'A 到 Z')
assert.equal(playlistAriaSort('title', 'desc', 'title'), 'descending')
assert.equal(playlistAriaSort('title', 'desc', 'artist'), 'none')

console.log('playlist-sort: 13 checks passed')

const duplicates = [
  { name: 'Alpha', ar: [{ name: ' 张三 ' }], dt: 100, playlistIndex: 2 },
  { name: 'alpha', ar: [{ name: '张三' }], dt: 100, playlistIndex: 0 },
  { name: 'Beta', artists: [{ name: '李四' }], addTime: 30, playlistIndex: 1 },
  { name: 'No artist', playlistIndex: 3 },
]
for (const sort of ['title', 'artist', 'duration', 'added'] as const) {
  for (const direction of ['asc', 'desc'] as const) {
    const sorted = sortPlaylistTracks(duplicates, sort, direction)
    for (const query of ['', 'alpha', '张三', 'missing']) {
      assert.deepEqual(filterPlaylistTracks(sorted, query), filterAndSortPlaylistTracks(duplicates, query, sort, direction))
    }
  }
}
let artistReads = 0
const many = Array.from({ length: 1000 }, (_, i) => ({
  name: String(i),
  get ar() { artistReads++; return [{ name: String((i * 7919) % 1000) }] },
  playlistIndex: i,
}))
const ordered = sortPlaylistTracks(many, 'artist', 'asc')
// playlistArtistText reads ar twice for an ar-backed track, but only once per sort key.
assert.equal(artistReads, many.length * 2)
assert.equal(ordered.length, many.length)
assert.equal(filterPlaylistTracks(ordered, ''), ordered, 'empty search reuses the sorted array')
assert.deepEqual(duplicates.map(track => track.playlistIndex), [2, 0, 1, 3], 'source order is never mutated')
console.log('playlist sort: stable filtering, key evaluation and source immutability passed')
