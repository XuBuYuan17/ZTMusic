import assert from 'node:assert/strict'
import { createSourceHealth, SOURCE_COOLDOWN_MS } from './source-health.ts'
let time = 100
const health = createSourceHealth(() => time)
const fail = (key: string) => health.begin(key)!('failure')
fail('a'); fail('a')
health.begin('a')!('cancelled')
fail('a')
assert.equal(health.begin('a'), null)
health.begin('b')!('reachable')
assert.equal(health.begin('a'), null, 'another source cannot reset this one')
time += SOURCE_COOLDOWN_MS - 1
assert.equal(health.begin('a'), null)
time++
const probe = health.begin('a')!
assert.ok(probe)
assert.equal(health.begin('a'), null, 'only one automatic half-open probe')
probe('cancelled')
const retry = health.begin('a')!
retry('failure')
assert.equal(health.begin('a'), null)
health.begin('a', true)!('reachable')
assert.ok(health.begin('a'), 'manual recovery clears cooldown')
const older = health.begin('race')!
const newer = health.begin('race')!
newer('reachable'); older('failure')
fail('race'); fail('race')
assert.ok(health.begin('race'), 'late failed request cannot override newer recovery')
const once = health.begin('once')!
once('failure'); once('failure'); once('failure')
assert.ok(health.begin('once'))
console.log('source health: cooldown, single probe, manual recovery and cancellation passed')
