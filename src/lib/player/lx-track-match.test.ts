import assert from 'node:assert/strict'
import { restrictNeteaseSearchResults } from './lx-track-match.ts'

const url = new URL('https://resolver.example.com/api?types=search&source=netease')
const wrong = { id: '3440441479', name: '晴天', artist: ['Jay'], source: 'netease' }
const cover = { id: '2668397359', name: '晴天 (原唱 周杰伦)', artist: ['RyaVocal'], source: 'netease' }
const original = { id: '186016', name: '晴天', artist: ['周杰伦'], source: 'netease' }
assert.throws(() => restrictNeteaseSearchResults(url, [wrong, cover], 186016), /不包含当前歌曲/)
assert.deepEqual(restrictNeteaseSearchResults(url, [wrong, original, cover], 186016), [original])
assert.throws(() => restrictNeteaseSearchResults(url, [{ ...original, source: 'tencent' }], 186016), /不包含当前歌曲/)
assert.throws(() => restrictNeteaseSearchResults(url, [], 186016), /不包含当前歌曲/)
assert.deepEqual(restrictNeteaseSearchResults(url, [wrong], undefined), [wrong])
assert.deepEqual(restrictNeteaseSearchResults(new URL('https://resolver.example.com/?types=search&source=tencent'), [wrong], 186016), [wrong])
console.log('LX same-provider identity checks: passed')
