import assert from 'node:assert/strict'
import { biliCover, visibleBiliFolders } from './bilibili-library.ts'

assert.equal(biliCover('http://i1.hdslb.com/bfs/archive/a.jpg'), 'https://i1.hdslb.com/bfs/archive/a.jpg')
assert.equal(biliCover('//i2.hdslb.com/bfs/archive/b.jpg'), 'https://i2.hdslb.com/bfs/archive/b.jpg')
assert.equal(biliCover('https://i0.hdslb.com/bfs/archive/c.jpg'), 'https://i0.hdslb.com/bfs/archive/c.jpg')
assert.equal(biliCover('https://evil.example/a.jpg'), '')
assert.equal(biliCover('https://i3.hdslb.com/a.jpg'), '')
assert.equal(biliCover('javascript:alert(1)'), '')
assert.equal(biliCover(undefined), '')

const folders = [{ id: 1, title: 'a', count: 1 }, { id: 2, title: 'b', count: 2 }]
assert.deepEqual(visibleBiliFolders(folders, []).map(f => f.id), [1, 2])
assert.deepEqual(visibleBiliFolders(folders, [1]).map(f => f.id), [2])
console.log('Bilibili library: cover allowlist and folder visibility passed')
