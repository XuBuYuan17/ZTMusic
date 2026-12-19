import assert from 'node:assert/strict'
import { cloudCapacityLabel, cloudHasMore, cloudSummary, cloudTracks, formatCloudSize } from './cloud-disk.ts'

// simpleSong 形态：完整歌曲对象直接用
const rich = cloudTracks({
  data: [{
    songId: 111,
    addTime: 1700000000000,
    simpleSong: { id: 111, name: '云盘歌曲', dt: 215000, ar: [{ id: 9, name: '歌手' }], al: { name: '专辑', picUrl: 'https://p1.music.126.net/a.jpg' } },
  }],
})
const richTrack = rich[0]
assert.ok(richTrack)
assert.equal(richTrack.id, 111)
assert.equal(richTrack.name, '云盘歌曲')
assert.deepEqual(richTrack.ar, [{ id: 9, name: '歌手' }])
assert.equal(richTrack.al.picUrl, 'https://p1.music.126.net/a.jpg')
assert.equal(richTrack.dt, 215000)
assert.equal(richTrack.addTime, 1700000000000)

// 平铺形态：只有 songName / artist / album，不编造时长与封面
const flat = cloudTracks({ data: [{ songId: 222, songName: '平铺歌曲', artist: '某歌手', album: '某专辑' }] })
const flatTrack = flat[0]
assert.ok(flatTrack)
assert.deepEqual(flatTrack, { id: 222, name: '平铺歌曲', ar: [{ id: '', name: '某歌手' }], al: { name: '某专辑' }, dt: 0, addTime: undefined })

// 脏数据：没有可用 id 的条目丢掉，不产生空行
assert.deepEqual(cloudTracks({ data: [{ songName: '没有 id' }, null, 'x', { songId: 0 }] }), [])
assert.deepEqual(cloudTracks(null), [])
assert.deepEqual(cloudTracks({ code: 200 }), [])

assert.equal(cloudHasMore({ hasMore: true }, 3, 200), true)
assert.equal(cloudHasMore({ hasMore: false }, 200, 200), false)
assert.equal(cloudHasMore({}, 200, 200), true, '缺 hasMore 时满页算还有下一页')
assert.equal(cloudHasMore({}, 12, 200), false, '缺 hasMore 时不满页算到底')

const summary = cloudSummary({
  count: 710,
  size: 13156402321,
  maxSize: 64424509440,
  data: [
    { songId: 1, songName: '旧上传', addTime: 100, fileName: 'old.mp3', privateCloud: { bitrate: 320, fileName: 'old.mp3' } },
    { songId: 2, songName: '最新上传', addTime: 200, privateCloud: { bitrate: 888, fileName: 'new.flac' }, simpleSong: { id: 2, name: '最新上传' } },
  ],
})
assert.equal(summary.count, 710)
assert.equal(summary.usedBytes, 13156402321)
assert.equal(summary.totalBytes, 64424509440)
assert.deepEqual(summary.latest, { name: '最新上传', quality: 'FLAC' })
assert.equal(cloudSummary(null).latest, null)
assert.equal(cloudSummary({}).count, null)
assert.equal(formatCloudSize(64424509440), '60 GB')
assert.equal(formatCloudSize(13156402321), '12.3 GB')
assert.equal(cloudCapacityLabel(13156402321, 64424509440), '12.3 / 60 GB')
assert.equal(cloudCapacityLabel(0, 0), '')

console.log('cloud disk: simpleSong/flat mapping, dirty items, paging and real capacity summary passed')
