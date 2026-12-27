// node src/lib/player/playback-failure-guard.test.ts
import assert from 'node:assert/strict'
import {
  armTimeout, clearLoadingTimer, cancelAdvance, scheduleAdvance,
  decideFailureAdvance, failureAdvanceNotice, isStaleSourceError,
} from './playback-failure-guard.ts'

let passed = 0
const test = (name: string, run: () => void) => { run(); passed++; console.log(`PASS: ${name}`) }

// 假计时器用「数组下标 + 1」当句柄，但 GuardTimers 的句柄类型是真实的 setTimeout 返回值，
// 所以这里统一按那个类型转一次，断言里再按数字读回来。
type Handle = ReturnType<typeof setTimeout>
const asHandle = (index: number): Handle => index as unknown as Handle

interface FakeSlot { cb: () => void; ms: number }
const timers = () => {
  const queued: FakeSlot[] = []
  return {
    queued,
    set: (cb: () => void, ms: number): Handle => { queued.push({ cb, ms }); return asHandle(queued.length) },
    clear: (handle: Handle) => { const slot = queued[Number(handle) - 1]; if (slot) slot.cb = () => {} },
    fire: (index: number) => { queued[index - 1]?.cb() },
  }
}
const host = () => ({
  _loadingTimer: null as Handle | null, _playRequestId: 7, _advanceTimer: null as Handle | null,
  _advanceLock: false, _shouldAutoPlay: false, queue: [1, 2, 3] as unknown[],
  mode: 'list', _consecutivePlayFailures: 0,
})

test('armTimeout 只认当前句柄与当前请求号，并复用 _loadingTimer 槽位', () => {
  const h = host(), t = timers()
  let fired = 0
  armTimeout(h, t, 100, () => true, () => { fired++ })
  assert.equal(h._loadingTimer, 1)
  armTimeout(h, t, 100, () => true, () => { fired++ })
  assert.equal(h._loadingTimer, 2, '第二次应换到新句柄')
  t.fire(1)
  assert.equal(fired, 0, '过期句柄的回调必须丢弃')
  h._playRequestId = 8
  t.fire(2)
  assert.equal(fired, 0, '换了播放请求也要丢弃')
  h._playRequestId = 7
  t.fire(2)
  assert.equal(fired, 1, '请求号换回来且句柄仍是当前的，就该正常触发')
  t.fire(2)
  assert.equal(fired, 1, '触发过一次后槽位已清空，重复触发无效')
})

test('armTimeout 在 isActive 为假时不动作，且 isActive 为真时执行一次', () => {
  const h = host(), t = timers()
  let fired = 0
  armTimeout(h, t, 100, () => false, () => { fired++ })
  t.fire(1)
  assert.equal(fired, 0)
  armTimeout(h, t, 100, () => true, () => { fired++ })
  t.fire(2)
  assert.equal(fired, 1)
})

test('clearLoadingTimer 清空槽位并可重复调用', () => {
  const h = host(), t = timers()
  h._loadingTimer = asHandle(1)
  clearLoadingTimer(h, t)
  assert.equal(h._loadingTimer, null)
  clearLoadingTimer(h, t)
  assert.equal(h._loadingTimer, null)
})

test('scheduleAdvance 在锁住或空队列时不安排', () => {
  const h = host(), t = timers()
  h._advanceLock = true
  scheduleAdvance(h, t, () => { throw new Error('不该跳') }, 80)
  assert.equal(t.queued.length, 0)
  h._advanceLock = false
  h.queue = []
  scheduleAdvance(h, t, () => { throw new Error('不该跳') }, 80)
  assert.equal(t.queued.length, 0)
})

test('scheduleAdvance 会置播放意图，并在请求号变化后不再跳歌', () => {
  const h = host(), t = timers()
  let next = 0
  scheduleAdvance(h, t, () => { next++ }, 80)
  assert.equal(h._advanceLock, true)
  assert.equal(h._shouldAutoPlay, true, '跳歌后要自动播')
  assert.equal(t.queued[0]?.ms, 80)
  h._playRequestId += 1
  t.fire(1)
  assert.equal(next, 0)
})

test('scheduleAdvance 正常到点就跳，并且 cancelAdvance 撤销后不再触发', () => {
  const h = host(), t = timers()
  let next = 0
  scheduleAdvance(h, t, () => { next++ }, 900)
  t.fire(1)
  assert.equal(next, 1)
  assert.equal(h._advanceLock, false, '跳完应释放锁')
  scheduleAdvance(h, t, () => { next++ }, 900)
  cancelAdvance(h, t)
  assert.equal(h._advanceLock, false)
  t.fire(2)
  assert.equal(next, 1, '撤销之后到点也不该跳')
})

test('decideFailureAdvance 挡住原地重播与没得可跳的情况', () => {
  assert.deepEqual(decideFailureAdvance({ ...host(), mode: 'repeat' }), { action: 'report' })
  assert.deepEqual(decideFailureAdvance({ ...host(), queue: [1] }), { action: 'report' })
  assert.deepEqual(decideFailureAdvance({ ...host(), _advanceLock: true }), { action: 'report' })
})

test('decideFailureAdvance 到上限转成 stop，否则 attempt 递增', () => {
  assert.deepEqual(decideFailureAdvance({ ...host() }, 3), { action: 'skip', attempt: 1 })
  assert.deepEqual(decideFailureAdvance({ ...host(), _consecutivePlayFailures: 2 }, 3), { action: 'skip', attempt: 3 })
  assert.deepEqual(decideFailureAdvance({ ...host(), _consecutivePlayFailures: 3 }, 3), { action: 'stop', failures: 3 })
})

test('failureAdvanceNotice 三种决策各有说法，report 不额外提示', () => {
  const skip = failureAdvanceNotice({ action: 'skip', attempt: 2 }, 3)
  assert.match(skip?.text ?? '', /已自动切到下一首（2\/3）/)
  assert.equal(skip?.level, 'info')
  const stop = failureAdvanceNotice({ action: 'stop', failures: 3 }, 3)
  assert.match(stop?.text ?? '', /已停止自动切换/)
  assert.equal(stop?.level, 'warning')
  assert.equal(failureAdvanceNotice({ action: 'report' }, 3), null)
})

test('isStaleSourceError 拦掉空源与来自被替换掉的源的事件', () => {
  assert.equal(isStaleSourceError('', null), true, '没有当前 URL 时无从判断，按陈旧处理')
  assert.equal(isStaleSourceError('https://a.test/x', null), false)
  assert.equal(isStaleSourceError('https://a.test/x', { src: 'https://a.test/y' }), true)
  assert.equal(isStaleSourceError('https://a.test/x', { src: 'https://a.test/x' }), false, '同一字符串直接短路')
  assert.equal(
    isStaleSourceError('http://a.test/x', { src: 'http://a.test:80/x' }), false,
    '比较的是规范化 href，默认端口这种写法差异不算换源',
  )
  assert.equal(isStaleSourceError('https://a.test/x#t', { src: 'https://a.test/x' }), true, '片段属于 URL 的一部分，不同就是不同资源')
  assert.equal(isStaleSourceError('https://a.test/x', { src: 'not a url' }), true, '解析不了就按陈旧处理')
})

console.log(`Playback failure guard: ${passed} checks passed`)
