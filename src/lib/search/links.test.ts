import assert from 'node:assert/strict'
import { parseMusicLink } from './links.ts'

assert.deepEqual(parseMusicLink('BV1B7411m7LV'), { kind: 'bilibili', bvid: 'BV1B7411m7LV' })
assert.deepEqual(parseMusicLink(' https://www.bilibili.com/video/BV1B7411m7LV?p=2 '), { kind: 'bilibili', bvid: 'BV1B7411m7LV' })
assert.deepEqual(parseMusicLink('https://m.bilibili.com/video/BV1B7411m7LV'), { kind: 'bilibili', bvid: 'BV1B7411m7LV' })
assert.equal(parseMusicLink('https://evil.example/video/BV1B7411m7LV'), null)
assert.equal(parseMusicLink('http://bilibili.com.evil.example/video/BV1B7411m7LV'), null)
assert.equal(parseMusicLink('BV1B7411m7L'), null)

assert.deepEqual(parseMusicLink('https://music.163.com/song?id=1901371647'), { kind: 'netease-song', id: '1901371647' })
assert.deepEqual(parseMusicLink('https://music.163.com/#/song?id=1901371647'), { kind: 'netease-song', id: '1901371647' })
assert.deepEqual(parseMusicLink('https://y.music.163.com/m/playlist?id=24381616'), { kind: 'netease-playlist', id: '24381616' })
assert.deepEqual(parseMusicLink('https://music.163.com/playlist?id=24381616'), { kind: 'netease-playlist', id: '24381616' })
assert.equal(parseMusicLink('https://music.163.com/song?id=abc')?.kind, 'unsupported')
assert.equal(parseMusicLink('https://music.163.com/song')?.kind, 'unsupported')
assert.equal(parseMusicLink('https://evil.example/song?id=1'), null)

assert.equal(parseMusicLink('https://b23.tv/abcdE12')?.kind, 'unsupported')
assert.equal(parseMusicLink('红昭愿'), null)
assert.equal(parseMusicLink(''), null)
console.log('search links: bilibili, netease and rejection cases passed')
