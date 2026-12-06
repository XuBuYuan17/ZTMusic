import assert from 'node:assert/strict'
import { biliTrack, bilibiliInput } from './bilibili-track.ts'
import { compactTrack } from './queue.ts'

const result = biliTrack({ bvid: 'BV1B7411m7LV', title: '<em>歌曲</em>', uploader: '作者', duration: '3:04', cover: '//i0.hdslb.com/test.jpg' })
assert.ok(result)
assert.equal(result.name, '歌曲')
assert.equal(result.dt, 184000)
assert.equal(compactTrack(result)?.source, 'bilibili')
assert.equal(biliTrack({ bvid: 'invalid', title: '', uploader: '', duration: 0 }), null)
assert.equal(biliTrack({ bvid: 'BV1B7411m7LV', title: '', uploader: '', duration: 30, cover: 'https://evil.example/a' })?.al && (biliTrack({ bvid: 'BV1B7411m7LV', title: '', uploader: '', duration: 30, cover: 'https://evil.example/a' })?.al as { picUrl: string }).picUrl, '')
assert.deepEqual(bilibiliInput('BV1B7411m7LV'), { bvid: 'BV1B7411m7LV' })
assert.deepEqual(bilibiliInput(' https://www.bilibili.com/video/BV1B7411m7LV?p=2 '), { bvid: 'BV1B7411m7LV' })
assert.deepEqual(bilibiliInput('https://m.bilibili.com/video/BV1B7411m7LV'), { bvid: 'BV1B7411m7LV' })
assert.equal(bilibiliInput('https://evil.example/video/BV1B7411m7LV'), null)
assert.equal(bilibiliInput('http://bilibili.com.evil.example/video/BV1B7411m7LV'), null)
assert.equal(bilibiliInput('BV1B7411m7L'), null)
assert.equal(bilibiliInput('普通搜索词'), null)
console.log('Bilibili track mapping: identity, duration, cover validation and BV/link import passed')
