import assert from 'node:assert/strict'
import { guestPlayerUrl } from './bilibili-guest.ts'

assert.equal(guestPlayerUrl('BV1B7411m7LV'), 'https://player.bilibili.com/player.html?bvid=BV1B7411m7LV&autoplay=0')
assert.equal(guestPlayerUrl('https://www.bilibili.com/video/BV1B7411m7LV/?foo=1'), guestPlayerUrl('BV1B7411m7LV'))
for (const input of ['https://bilibili.com.evil.test/video/BV1B7411m7LV', 'http://www.bilibili.com/video/BV1B7411m7LV', 'BV1B7411m7LV&autoplay=1']) assert.throws(() => guestPlayerUrl(input))
console.log('Bilibili guest player: BV identifiers, official URLs and invalid origins passed')
