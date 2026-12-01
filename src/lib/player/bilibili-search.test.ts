import assert from 'node:assert/strict'
import { signWbi, wbiMixin } from './bilibili-search.ts'

const image = 'https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png'
const sub = 'https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png'
const mixin = wbiMixin(image, sub)
assert.equal(mixin, 'ea1db124af3c7062474693fa704f4ff8')
assert.equal(signWbi({ foo: '114', bar: '514', zab: '1919810' }, mixin, 1702204169), 'bar=514&foo=114&wts=1702204169&zab=1919810&w_rid=8f6f2b5b3d485fe1886cec6a0be8c5d4')
assert.match(signWbi({ keyword: '晴天 test!' }, mixin, 1), /^keyword=%E6%99%B4%E5%A4%A9%20test&wts=1&w_rid=[a-f0-9]{32}$/)
assert.throws(() => wbiMixin('https://attacker.example/a.png', sub))
console.log('Bilibili WBI: mixin, signature, encoding and key origin passed')
