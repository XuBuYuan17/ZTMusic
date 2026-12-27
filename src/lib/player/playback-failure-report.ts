/**
 * 播放失败的对外上报：快照、诊断记账、错误文案与 toast。
 *
 * 从 stores/player.svelte.ts 拆出来的动机有两条：
 *   1. 架构预算棘轮（scripts/architecture-budget.test.mjs）不许 1400 行的 store 继续长大；
 *   2. 这段原本在测试里总是被实例覆盖（harness 直接塞一个 `_setPlayerError` 进去），
 *      也就是说**它一直是零覆盖**——挪成依赖注入的纯函数之后反而可以被真实断言。
 *
 * 刻意不 import `toast`（那是 svelte store，仓库的测试不依赖 node_modules，见 CLAUDE.md），
 * 全部副作用由 deps 传入。
 */

// 只引 error-core，不引 utils/error.ts —— 后者会带进 stores/toast.svelte.ts（内含 $state），
// 纯 node 测试环境下直接 ReferenceError。
import { ERROR_KIND } from '../utils/error-core.ts'
import { ERROR_MESSAGES } from '../utils/constants.ts'

export interface FailureReportHost {
  id: number | string
  title: string
  artist: string
  queueIndex: number
  readonly _playRequestId: number
  /** 上屏的错误文案；写空串即清除 */
  error: string
  _fallback: { getState(): { index: number; total: number } }
  _diagnosticNativeTarget: { accepted?: boolean } | null
}

export interface FailureReportDeps {
  createErrorSnapshot: (context: string, err: unknown, extra: Record<string, unknown>) => { kind?: string }
  debugLog: (scope: string, type: string, payload: unknown) => void
  recordFailure: (requestId: number, context: string, err: unknown, kind?: string) => void
  markFailed: (requestId: number) => void
  toastError: (message: string) => void
  isNativeEngine: () => boolean
}

export function reportPlaybackError(
  host: FailureReportHost,
  deps: FailureReportDeps,
  context: string,
  err: unknown,
  userMessage?: string,
  extra: { silent?: boolean } & Record<string, unknown> = {},
): void {
  const fbState = host._fallback.getState()
  const snapshot = deps.createErrorSnapshot(context, err, {
    trackId: host.id,
    title: host.title,
    queueIndex: host.queueIndex,
    playRequestId: host._playRequestId,
    currentUrlIndex: fbState.index,
    urlCount: fbState.total,
    ...extra,
  })
  deps.debugLog('player', 'error', snapshot)
  // silent = 后台失败（补链等），歌还在正常放，只留日志不上屏。
  // 以前只挡 toast 却照样写 error，而 PlayerBar 把它当艺术家名渲染 → 整首歌挂着「播放失败」
  if (extra?.silent) return
  deps.recordFailure(host._playRequestId, context, err, snapshot.kind)
  if (!deps.isNativeEngine() || context === 'NativePlayback' || host._diagnosticNativeTarget?.accepted) {
    deps.markFailed(host._playRequestId)
  }
  host.error = userMessage || ERROR_MESSAGES.PLAY_FAILED
  deps.toastError(host.error)
}

export function reportNoUrlError(
  host: FailureReportHost,
  deps: FailureReportDeps,
  context = 'PlayerNoUrl',
  extra: { silent?: boolean } = {},
): void {
  reportPlaybackError(
    host,
    deps,
    context,
    { kind: ERROR_KIND.NO_URL, message: ERROR_MESSAGES.NO_URL },
    ERROR_MESSAGES.NO_URL,
    extra,
  )
}
