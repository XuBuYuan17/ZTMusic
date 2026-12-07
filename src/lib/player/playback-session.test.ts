import assert from 'node:assert/strict'
import { createPlaybackSession } from './playback-session.ts'
function deferred() {
  let resolve!: () => void, reject!: (error: Error) => void
  const promise = new Promise<void>((yes, no) => { resolve = yes; reject = no })
  return { promise, resolve, reject }
}
const session = createPlaybackSession()
const first = session.begin()
session.setIntent(true)
const a = deferred()
const engine = { src: 'a', play: () => a.promise }
const pending = session.play(engine, first.requestId)
session.setIntent(false)
assert.equal(first.signal.aborted, false, 'pause preserves preparation')
session.setIntent(true)
const b = deferred()
engine.play = () => b.promise
const latest = session.play(engine, first.requestId)
a.reject(new Error('interrupted'))
assert.equal(await pending, false)
b.resolve()
assert.equal(await latest, true)
const c = deferred()
engine.play = () => c.promise
const old = session.play(engine, first.requestId)
const second = session.begin()
assert.equal(first.signal.aborted, true)
assert.equal(second.signal.aborted, false)
c.reject(new Error('stale'))
assert.equal(await old, false)
engine.play = () => Promise.reject(new Error('current error'))
await assert.rejects(session.play(engine, second.requestId), /current error/)
const d = deferred()
engine.play = () => d.promise
const switched = session.play(engine, second.requestId)
engine.src = 'b'
d.reject(new Error('old URL'))
assert.equal(await switched, false)
session.cancel()
assert.equal(second.signal.aborted, true)
assert.equal(session.wantsPlay, false)
assert.equal(await session.play(engine, second.requestId), false)
const third = session.begin()
assert.equal(third.signal.aborted, false)
console.log('playback session: request ownership, pause/resume and stale promise guards passed')
