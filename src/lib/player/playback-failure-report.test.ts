// node src/lib/player/playback-failure-report.test.ts
import assert from 'node:assert/strict'
import { reportPlaybackError, reportNoUrlError } from './playback-failure-report.ts'
import { ERROR_MESSAGES } from '../utils/constants.ts'

let passed = 0
const test = (name: string, run: () => void) => { run(); passed++; console.log(`PASS: ${name}`) }

function fixture() {
  const calls = {
    snapshots: [] as Array<{ context: string; err: unknown; extra: Record<string, unknown> }>,
    logs: [] as Array<{ scope: string; type: string; payload: unknown }>,
    failures: [] as Array<{ id: number; context: string; kind?: string }>,
    marks: [] as number[],
    toasts: [] as string[],
  }
  const host = {
    id: 42, title: '歌名', artist: '艺人', queueIndex: 3, _playRequestId: 9, error: '',
    _fallback: { getState: () => ({ index: 1, total: 4 }) },
    _diagnosticNativeTarget: null as { accepted?: boolean } | null,
  }
  const deps = {
    createErrorSnapshot: (context: string, err: unknown, extra: Record<string, unknown>) => {
      calls.snapshots.push({ context, err, extra }); return { kind: 'network' }
    },
    debugLog: (scope: string, type: string, payload: unknown) => { calls.logs.push({ scope, type, payload }) },
    recordFailure: (id: number, context: string, err: unknown, kind?: string) => { calls.failures.push({ id, context, kind }) },
    markFailed: (id: number) => { calls.marks.push(id) },
    toastError: (message: string) => { calls.toasts.push(message) },
    isNativeEngine: () => false,
  }
  return { host, deps, calls }
}

test('上报会带上定位所需的上下文字段', () => {
  const { host, deps, calls } = fixture()
  reportPlaybackError(host, deps, 'EngineErrorNoFallback', { message: 'boom' })
  const extra = calls.snapshots[0]?.extra ?? {}
  assert.deepEqual(
    { trackId: extra.trackId, queueIndex: extra.queueIndex, playRequestId: extra.playRequestId, currentUrlIndex: extra.currentUrlIndex, urlCount: extra.urlCount },
    { trackId: 42, queueIndex: 3, playRequestId: 9, currentUrlIndex: 1, urlCount: 4 },
  )
  assert.equal(calls.logs[0]?.type, 'error')
})

test('silent 只留日志，绝不写 error 也不弹 toast', () => {
  const { host, deps, calls } = fixture()
  host.error = '上一次的错误'
  reportPlaybackError(host, deps, 'BackgroundFill', { message: 'x' }, undefined, { silent: true })
  assert.equal(host.error, '上一次的错误', 'error 被 PlayerBar 当艺术家名渲染，silent 时不能碰')
  assert.deepEqual(calls.toasts, [])
  assert.deepEqual(calls.failures, [])
})

test('非 silent 时写入文案、记账失败并标记 failed', () => {
  const { host, deps, calls } = fixture()
  reportPlaybackError(host, deps, 'EngineError', { message: 'x' }, '自定义文案')
  assert.equal(host.error, '自定义文案')
  assert.deepEqual(calls.toasts, ['自定义文案'])
  assert.deepEqual(calls.failures, [{ id: 9, context: 'EngineError', kind: 'network' }])
  assert.deepEqual(calls.marks, [9])
})

test('没有 userMessage 时回落到通用播放失败文案', () => {
  const { host, deps, calls } = fixture()
  reportPlaybackError(host, deps, 'EngineError', { message: 'x' })
  assert.equal(host.error, ERROR_MESSAGES.PLAY_FAILED)
  assert.deepEqual(calls.toasts, [ERROR_MESSAGES.PLAY_FAILED])
})

test('原生引擎上只有 NativePlayback 或被接受的诊断目标才标 failed', () => {
  const { host, deps, calls } = fixture()
  deps.isNativeEngine = () => true
  reportPlaybackError(host, deps, 'EngineError', { message: 'x' })
  assert.deepEqual(calls.marks, [], 'native 的普通错误不该标 failed')
  reportPlaybackError(host, deps, 'NativePlayback', { message: 'x' })
  assert.deepEqual(calls.marks, [9])
  calls.marks.length = 0
  host._diagnosticNativeTarget = { accepted: true }
  reportPlaybackError(host, deps, 'EngineError', { message: 'x' })
  assert.deepEqual(calls.marks, [9], '已接受的原生诊断目标要记账')
})

test('reportNoUrlError 映射成无可用音源的 kind 与文案', () => {
  const { host, deps, calls } = fixture()
  reportNoUrlError(host, deps)
  assert.equal(calls.snapshots[0]?.context, 'PlayerNoUrl')
  assert.equal(host.error, ERROR_MESSAGES.NO_URL)
  assert.equal((calls.snapshots[0]?.err as { message?: string })?.message, ERROR_MESSAGES.NO_URL)
  reportNoUrlError(host, deps, 'RestoreNoUrl', { silent: true })
  assert.equal(calls.snapshots[1]?.context, 'RestoreNoUrl')
  assert.equal(calls.toasts.length, 1, 'silent 的那次不该弹 toast')
})

console.log(`Playback failure report: ${passed} checks passed`)
