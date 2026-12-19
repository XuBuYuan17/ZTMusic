import assert from 'node:assert/strict'
import { setTimeout as delay } from 'node:timers/promises'
import { createTimeoutSignal } from './timeout-signal.ts'

const expired = createTimeoutSignal(1)
await new Promise(resolve => expired.signal.addEventListener('abort', resolve, { once: true }))
assert.equal(expired.signal.aborted, true)
expired.clear()

const parent = new AbortController()
const combined = createTimeoutSignal(1000, parent.signal)
parent.abort()
assert.equal(combined.signal.aborted, true)
combined.clear()

const cleared = createTimeoutSignal(1)
cleared.clear()
await delay(5)
assert.equal(cleared.signal.aborted, false)

console.log('Timeout signal: expiry, parent cancellation and cleanup passed')
