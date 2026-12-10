import assert from 'node:assert/strict'
import { restoreRemovedRow } from './queue-undo.ts'
assert.deepEqual(restoreRemovedRow(['a','c'],1,'b',1), {queue:['a','b','c'],index:2})
assert.deepEqual(restoreRemovedRow(['a','c'],0,'b',1), {queue:['a','b','c'],index:0})
assert.deepEqual(restoreRemovedRow([], -1,'a',0), {queue:['a'],index:0})
assert.deepEqual(restoreRemovedRow(['same','same'],1,'same',0), {queue:['same','same','same'],index:2})
console.log('queue undo preserves the current occurrence including duplicate ids')
