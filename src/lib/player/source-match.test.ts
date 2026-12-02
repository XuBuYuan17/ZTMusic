import assert from 'node:assert/strict'
import { rankSourceMatches, scoreSourceMatch } from './source-match.ts'

const song = { title: '晴天', artists: ['周杰伦'], durationMs: 269000 }
const original = { id: '1', ...song, trusted: true }
assert.deepEqual(scoreSourceMatch(song, original), { score: 100, decision: 'automatic' })
assert.notEqual(scoreSourceMatch(song, { ...original, title: '晴天 Live' }).decision, 'automatic')
assert.notEqual(scoreSourceMatch(song, { ...original, title: '晴天 翻唱', artists: ['其他人'] }).decision, 'automatic')
assert.notEqual(scoreSourceMatch(song, { ...original, artists: ['其他人'] }).decision, 'automatic')
assert.notEqual(scoreSourceMatch(song, { ...original, durationMs: undefined }).decision, 'automatic')
assert.notEqual(scoreSourceMatch(song, { ...original, durationMs: 300000 }).decision, 'automatic')
assert.notEqual(scoreSourceMatch(song, { ...original, trusted: false }).decision, 'automatic')
assert.equal(scoreSourceMatch({ title: 'ＡＢＣ', artists: ['Artist'], durationMs: 120000 }, { id: '2', title: 'abc', artists: ['artist'], durationMs: 120000, trusted: true }).decision, 'automatic')
assert.equal(rankSourceMatches(song, [{ ...original, id: 'wrong', artists: ['其他人'] }, original])[0]!.candidate.id, '1')
console.log('Source matching: ranking, identity, version and duration guards passed')
