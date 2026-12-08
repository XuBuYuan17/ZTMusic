import assert from 'node:assert/strict'
import { playbackRoute, sourceRecoveryPolicy } from './source-recovery-policy.ts'
for (const level of ['', 'standard', 'lossless', 'match', 'old-api', 'quality-switch', 'standard+unblock', 'source-plugin']) {
  assert.equal(playbackRoute(level), 'online')
  assert.equal(sourceRecoveryPolicy(level).onlineFallback, true)
}
for (const level of ['local', 'webdav', 'bilibili', 'lx:128k', 'lx-original:standard', 'cross:netease:123', 'manual:plugin:abc', 'manual:netease']) {
  assert.equal(sourceRecoveryPolicy(level).onlineFallback, false)
  assert.ok(sourceRecoveryPolicy(level).message)
}
assert.equal(playbackRoute('lx-original:lossless'), 'lx-original')
assert.equal(playbackRoute('cross:bilibili:BV1234567890'), 'cross-source')
console.log('source recovery policy: dedicated routes and automatic online fallback passed')
