import assert from 'node:assert/strict'
import { summarizeLibraryAccount, type LibraryAccountSource } from './library-account.ts'

const profile = {
  nickname: '测试用户', avatarUrl: '', identityLabel: '',
  signature: '', level: 9, listenSongs: 16000,
}
const library: LibraryAccountSource = {
  stats: { follow: 64, fans: 5 },
  profile,
  likedPlaylist: { id: 'liked', trackCount: 222 },
  createdPlaylists: [{ id: 'liked' }, { id: 'created' }],
  savedPlaylists: [{ id: 'liked' }, { id: 'saved' }, { id: 'other' }],
}

const summary = summarizeLibraryAccount('1', library, {}, { cloudCount: 710, biliPlaylistCount: 2 })
assert.equal(summary.follow, '64')
assert.equal(summary.fans, '5')
assert.deepEqual(summary.stats.map(item => item.label), ['累计听歌', '云盘曲目', '跨源歌单'])
assert.deepEqual(summary.stats.map(item => item.value), ['1.6万', '710', '6'])
assert.deepEqual(summary.stats.map(item => item.icon), ['music', 'cloud', 'folder'])
assert.equal(summary.profile.level, 9)

const empty = summarizeLibraryAccount('2', null, { nickname: '兜底用户' })
assert.equal(empty.profile.nickname, '兜底用户')
assert.deepEqual(empty.stats.map(item => item.value), ['—', '—', '—'])

const zero = summarizeLibraryAccount('3', { ...library, likedPlaylist: { id: 'liked', trackCount: 0 } }, {}, { cloudCount: 0 })
assert.equal(zero.stats[1]?.value, '0')
assert.equal(zero.stats[2]?.value, '4', 'liked playlist is not counted twice in cross-source playlists')
console.log('library account summary: real metrics, liked exclusion and empty fallback passed')
