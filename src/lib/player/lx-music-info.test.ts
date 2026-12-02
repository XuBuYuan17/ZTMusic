import assert from 'node:assert/strict'
import { adaptNeteaseMusicInfo } from './lx-music-info.ts'
import type { Song } from '../types/music.ts'

const song: Song = {
  id: 42, providerId: 'netease', sourceId: 42, name: '测试',
  artists: [{ id: 1, name: '歌手甲' }, { id: 2, name: '歌手乙' }],
  album: { id: 3, name: '专辑' }, durationMs: 215000, coverUrl: 'https://example.test/cover',
  ar: [], al: {}, dt: 215000, picUrl: '',
}
const adapted = adaptNeteaseMusicInfo(song)
assert.equal(adapted.original, song)
assert.equal(adapted.musicInfo.singer, '歌手甲、歌手乙')
assert.equal(adapted.musicInfo.interval, '03:35')
assert.equal(adapted.musicInfo.songmid, 42)
assert.equal(adapted.musicInfo.meta.songId, 42)
assert.deepEqual(adapted.musicInfo.meta.qualitys, [])
assert.throws(() => adaptNeteaseMusicInfo({ ...song, providerId: 'qq' }), /不是网易云/)
assert.throws(() => adaptNeteaseMusicInfo({ ...song, source: 'webdav' }), /不是网易云/)
assert.throws(() => adaptNeteaseMusicInfo({ ...song, sourceId: '' }), /歌曲 ID/)
console.log('LX NetEase music information adapter: passed')
