import assert from 'node:assert/strict'
import { afterLayout } from './after-layout.ts'
let next = 0, runs = 0
const pending = new Map<number, FrameRequestCallback>()
const host = {
  request(callback: FrameRequestCallback) { pending.set(++next, callback); return next },
  cancel(id: number) { pending.delete(id) },
}
function take() {
  const [id, callback] = [...pending][0]!
  pending.delete(id)
  return callback
}
let cancel = afterLayout(() => runs++, host)
const first = take()
cancel(); first(0)
assert.equal(pending.size, 0, 'cancel before first callback blocks new frame')
cancel = afterLayout(() => runs++, host)
take()(0)
const second = take()
cancel(); second(16)
assert.equal(runs, 0, 'already queued second callback cannot execute after cleanup')
cancel = afterLayout(() => runs++, host)
take()(0); take()(16); cancel()
assert.equal(runs, 1)
assert.equal(pending.size, 0)
console.log('after layout: cancel before/after first frame, stale callbacks and completion passed')
