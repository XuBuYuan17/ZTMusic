import assert from 'node:assert/strict'
import { excludedRecommendations, normalizeExclusions } from './recommendation-exclusions.ts'
assert.deepEqual(normalizeExclusions(['1', '1', 2, '', '2']), ['1','2'])
assert.equal(normalizeExclusions(Array.from({length: 600},(_,i)=>String(i))).length, 500)
assert.deepEqual(excludedRecommendations([{id:1},{id:'2'},{id:null},{id:3}],new Set(['2'])),[{id:1},{id:3}])
console.log('local recommendation exclusion normalization and filtering passed')
