/**
 * 播放失败路径的决策与守护逻辑，从 stores/player.svelte.ts 拆出来。
 *
 * 拆的理由有两个：
 *   1. 架构预算棘轮（scripts/architecture-budget.test.mjs）不许巨型文件继续长大，新逻辑得开新模块；
 *   2. 这几段本身是纯决策 / 纯时序原语，留在 1400 行的 store 里根本没法单测，拆出来就能直接断言。
 *
 * 约定：host 参数只声明本模块需要读写的字段（结构化类型），store 传 `this` 进来即可，
 * 模块不反向依赖 PlayerState，也不碰 engine / toast —— 副作用都由调用方以回调传入。
 */

import { PLAYBACK } from '../utils/constants.ts'

type GuardHandle = ReturnType<typeof setTimeout>

export interface GuardTimers {
  set: (callback: () => void, ms: number) => GuardHandle
  clear: (handle: GuardHandle) => void
}

/** 带超时守护的宿主：只需一个 `_loadingTimer` 槽位 + 请求号 */
export interface TimeoutHost {
  _loadingTimer: GuardHandle | null
  readonly _playRequestId: number
}

/** 到点动作的公共骨架：句柄或请求号变了就说明这次超时已经过期，直接丢弃 */
export function armTimeout(
  host: TimeoutHost,
  timers: GuardTimers,
  ms: number,
  isActive: () => boolean,
  onFire: () => void,
): void {
  clearLoadingTimer(host, timers)
  const requestId = host._playRequestId
  const handle = timers.set(() => {
    if (host._loadingTimer !== handle || requestId !== host._playRequestId) return
    host._loadingTimer = null
    if (!isActive()) return
    onFire()
  }, ms)
  host._loadingTimer = handle
}

export function clearLoadingTimer(host: TimeoutHost, timers: GuardTimers): void {
  if (host._loadingTimer) {
    timers.clear(host._loadingTimer)
    host._loadingTimer = null
  }
}

/** 自动切歌的宿主（_handleEnded / _cancelAdvance 用到的那几个字段） */
export interface AdvanceHost extends TimeoutHost {
  queue: unknown[]
  _advanceLock: boolean
  _advanceTimer: GuardHandle | null
  _shouldAutoPlay: boolean
}

export function cancelAdvance(host: AdvanceHost, timers: GuardTimers): void {
  host._advanceLock = false
  if (host._advanceTimer != null) timers.clear(host._advanceTimer)
  host._advanceTimer = null
}

/**
 * 安排一次自动前进。播完继续与「失败后跳歌」共用这一条，从而继承同样的撤销语义：
 * 锁未释放、换了新歌（requestId 变了）、或用户已取消播放意图，都不会再跳。
 */
export function scheduleAdvance(
  host: AdvanceHost,
  timers: GuardTimers,
  next: () => void,
  delay: number,
): void {
  if (host._advanceLock || host.queue.length === 0) return
  host._advanceLock = true
  host._shouldAutoPlay = true
  const requestId = host._playRequestId
  const handle = timers.set(() => {
    if (host._advanceTimer !== handle || !host._advanceLock) return
    cancelAdvance(host, timers)
    if (requestId === host._playRequestId && host._shouldAutoPlay) next()
  }, delay)
  host._advanceTimer = handle
}

export interface AdvanceCandidateHost {
  mode: string
  queue: unknown[]
  _advanceLock: boolean
  _consecutivePlayFailures: number
}

export type FailureAdvance =
  | { action: 'skip'; attempt: number }
  | { action: 'stop'; failures: number }
  | { action: 'report' }

/**
 * URL 链耗尽之后要不要自动跳下一首。
 *
 * 不跳的三种情况各有各的原因：
 *   - `_advanceLock`：已经有一次待跳，别叠；
 *   - `mode === 'repeat'`：单曲循环时「下一首」就是这一首，跳过去等于原地重播坏源，宁可报错；
 *   - `queue.length < 2`：没得跳。
 * 到上限返回 stop，让调用方明确告诉用户「别再自动跳了」，而不是静默停在无声上。
 */
export function decideFailureAdvance(
  host: AdvanceCandidateHost,
  max = PLAYBACK.MAX_CONSECUTIVE_PLAY_FAILURES,
): FailureAdvance {
  if (host._advanceLock || host.mode === 'repeat' || host.queue.length < 2) return { action: 'report' }
  if (host._consecutivePlayFailures >= max) return { action: 'stop', failures: host._consecutivePlayFailures }
  return { action: 'skip', attempt: host._consecutivePlayFailures + 1 }
}

/**
 * 把跳歌决策翻译给用户：skip 说「已切下一首」，stop 说「停止自动切换」，
 * report 不额外提示（由调用方按原有的"没有可用音源"报错路径处理）。
 */
export function failureAdvanceNotice(
  decision: FailureAdvance,
  max = PLAYBACK.MAX_CONSECUTIVE_PLAY_FAILURES,
): { level: 'info' | 'warning'; text: string } | null {
  if (decision.action === 'stop') return { level: 'warning', text: `连续 ${decision.failures} 首都播不了，已停止自动切换` }
  if (decision.action !== 'skip') return null
  return { level: 'info', text: `这首歌没有可用音源，已自动切到下一首（${decision.attempt}/${max}）` }
}

/**
 * 这条 error 是不是来自已经被换掉的源。
 * 迟到事件必须丢掉，但丢掉要有记录 —— 见 store 里调用处，静默 return 是「突然没声音」最难查的一条路径。
 */
export function isStaleSourceError(url: string, error: unknown): boolean {
  if (!url) return true
  if (error && typeof error === 'object' && 'src' in error && typeof error.src === 'string' && error.src && error.src !== url) {
    try { return new URL(error.src).href !== new URL(url).href } catch { return true }
  }
  return false
}
