import assert from 'node:assert/strict'
import { createPlaybackDiagnostics } from './playback-diagnostics.ts'

let time = 100
const diagnostics = createPlaybackDiagnostics(() => time)
diagnostics.begin(1, 'netease', false)
assert.equal(diagnostics.snapshot().attempts.length, 0)
diagnostics.setEnabled(true)
assert.equal(diagnostics.isEnabled(), true)
diagnostics.begin(1, 'netease', false)
time += 100
diagnostics.mark(1, 'resolved', 'lx:https://secret.example/token')
time += 50
diagnostics.mark(1, 'ready')
diagnostics.mark(1, 'ready')
time += 50
diagnostics.mark(1, 'playing')
diagnostics.mark(1, 'source-failed')
diagnostics.mark(1, 'fallback')
assert.equal(diagnostics.snapshot().attempts[0]?.resolveMs, 100)
assert.equal(diagnostics.snapshot().attempts[0]?.readyMs, 150)
assert.equal(diagnostics.snapshot().attempts[0]?.playingMs, 200)
assert.equal(diagnostics.snapshot().attempts[0]?.fallbacks, 1)
assert.equal(diagnostics.snapshot().attempts[0]?.events.filter(e => e.event === 'ready').length, 1)
assert.ok(!diagnostics.report().includes('secret.example'))
diagnostics.begin(2, 'https://private.example/song', true)
diagnostics.mark(1, 'failed')
diagnostics.mark(2, 'native-ack')
time += 20
diagnostics.mark(2, 'native-playing')
assert.equal(diagnostics.snapshot().attempts[0]?.resolveMs, null)
assert.equal(diagnostics.snapshot().attempts[0]?.playingMs, 20)
assert.equal(diagnostics.snapshot().attempts[1]?.events.at(-1)?.event, 'superseded')
assert.ok(!diagnostics.report().includes('private.example'))
const snapshot = diagnostics.snapshot()
snapshot.attempts[0]?.events.pop()
assert.equal(diagnostics.snapshot().attempts[0]?.events.at(-1)?.event, 'native-playing')
for (let i = 0; i < 40; i++) diagnostics.mark(2, 'fallback')
assert.equal(diagnostics.snapshot().attempts[0]?.events.length, 32)
assert.equal(diagnostics.snapshot().attempts[0]?.fallbacks, 40)
for (let i = 3; i < 40; i++) diagnostics.begin(i, 'local', false)
assert.equal(diagnostics.snapshot().attempts.length, 24)
diagnostics.clear()
diagnostics.mark(39, 'playing')
assert.equal(diagnostics.snapshot().attempts.length, 0)
diagnostics.begin(40, 'webdav', false)
diagnostics.setEnabled(false)
assert.equal(diagnostics.isEnabled(), false)
assert.equal(diagnostics.snapshot().attempts.length, 0)
console.log('playback diagnostics: privacy, request isolation, bounds and timing passed')

diagnostics.setEnabled(true)
diagnostics.begin(41,'bilibili',false,'BV12jSUBzE6D')
diagnostics.recordFailure(41,'ResolvePlayableUrlsFailed','获取播放地址失败：-404')
diagnostics.recordFailure(41,'EngineErrorNoFallback',{code:3,readyState:1,networkState:2,message:'https://secret.example/cookie'})
diagnostics.recordFailure(40,'WrongRequest','当前视频没有可用音频')
const row=diagnostics.snapshot().attempts[0]!
assert.equal(row.bvid,'BV12jSUBzE6D')
assert.equal(row.errorDetails.length,2)
assert.equal(row.errorDetails[0]?.reason,'获取播放地址失败：-404')
assert.equal(row.errorDetails[1]?.code,3)
assert.ok(!diagnostics.report().includes('secret.example'))

// The optional API error-code suffix uses an ASCII non-capturing group and a fullwidth colon.
diagnostics.begin(42,'bilibili',false,'BV12jSUBzE6D')
for (const reason of ['获取视频信息失败','获取视频信息失败：-404','获取播放地址失败','获取播放地址失败：-10403']) {
  diagnostics.recordFailure(42,'ResolvePlayableUrlsFailed',reason)
}
diagnostics.recordFailure(42,'ResolvePlayableUrlsFailed','获取播放地址失败：https://secret.example/audio')
assert.deepEqual(diagnostics.snapshot().attempts[0]?.errorDetails.map(x=>x.reason),['获取视频信息失败','获取视频信息失败：-404','获取播放地址失败','获取播放地址失败：-10403',undefined])
