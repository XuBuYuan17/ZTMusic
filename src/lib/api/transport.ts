/**
 * API 传输层：超时 / 重试 / 缓存写入 / 登录态失效判定 / Tauri IPC 与浏览器两条链路。
 * 端点定义在 `client.ts` 的 `ncm` 对象里，这里只管「怎么发请求」。
 */
import {
  createApiCacheKey,
  getApiCacheTtl,
  isCacheableResponse,
  readApiCache,
  writeApiCache,
} from './cache-policy.ts'
import { apiSession, DEFAULT_API_BASE, DEV_PROXY_API_BASE } from './session.ts'
import { AppError, normalizeError } from '../utils/error-core.ts'
import { isTauriRuntime } from '../utils/runtime.ts'
import type { ApiInvokeResult, ApiRequestOptions, HttpMethod, RequestParams } from '../types/api.ts'

/** invoke 动态导入 / __TAURI_INTERNALS__ 兜底后的统一函数类型 */
type InvokeFn = (cmd: string, args?: Record<string, unknown>) => Promise<unknown>
type WindowWithTauri = Window & { __TAURI_INTERNALS__?: { invoke?: unknown } }

let tauriInvokePromise: Promise<InvokeFn | null> | undefined

function isBrowserDevRuntime(): boolean {
  if (typeof window === 'undefined') return false
  const h = window.location?.hostname
  return (h === '127.0.0.1' || h === 'localhost') && !isTauriRuntime()
}

function getRequestBase(base: string): string {
  return isBrowserDevRuntime() && base === DEFAULT_API_BASE ? DEV_PROXY_API_BASE : base
}

const DEFAULT_TIMEOUT = 15000

async function getTauriInvoke(): Promise<InvokeFn | null> {
  if (!isTauriRuntime()) return null
  if (!tauriInvokePromise) {
    tauriInvokePromise = import('@tauri-apps/api/core')
      .then(mod => mod.invoke as unknown as InvokeFn)
      .catch(() => {
        // ponytail: 动态导入失败时直接从 __TAURI_INTERNALS__ 拿 invoke
        if (typeof window !== 'undefined') {
          const internals = (window as WindowWithTauri).__TAURI_INTERNALS__
          if (typeof internals?.invoke === 'function') return internals.invoke as InvokeFn
        }
        return null
      })
  }
  return tauriInvokePromise
}

function throwIfAborted(signal?: AbortSignal): void {
  if (signal?.aborted) throw signal.reason ?? new DOMException('Aborted', 'AbortError')
}

async function withRequestTimeout<T>(
  operation: (signal: AbortSignal) => Promise<T>,
  timeout: number = DEFAULT_TIMEOUT,
  signal?: AbortSignal,
): Promise<T> {
  throwIfAborted(signal)
  const controller = new AbortController()
  let rejectStopped!: (reason: unknown) => void
  const stopped = new Promise<never>((_, reject) => { rejectStopped = reject })
  const timer = setTimeout(() => {
    rejectStopped(new Error('API request timeout'))
    controller.abort()
  }, timeout)
  const onAbort = () => {
    rejectStopped(signal?.reason ?? new DOMException('Aborted', 'AbortError'))
    controller.abort(signal?.reason)
  }
  signal?.addEventListener('abort', onAbort, { once: true })
  try {
    return await Promise.race([operation(controller.signal), stopped])
  } finally {
    clearTimeout(timer)
    signal?.removeEventListener('abort', onAbort)
  }
}

async function fetchWithTimeout(
  url: string | URL,
  opts: RequestInit = {},
  timeout: number = DEFAULT_TIMEOUT,
  signal?: AbortSignal,
): Promise<Response> {
  return withRequestTimeout(requestSignal => fetch(url, { ...opts, signal: requestSignal }), timeout, signal)
}

export { fetchWithTimeout }

const WRITE_ENDPOINTS = new Set([
  '/playlist/tracks', '/playlist/create', '/playlist/name/update', '/playlist/desc/update',
  '/playlist/delete', '/playlist/subscribe', '/follow', '/artist/sub', '/comment',
  '/login/cellphone', '/login', '/logout', '/like', '/song/like', '/scrobble/v1',
  '/send/text', '/send/song', '/send/album', '/send/playlist',
])

function isProxyBadGateway(err: unknown, status?: number): boolean {
  if (status === 502 || status === 503 || status === 504) return true
  const rec = err && typeof err === 'object' ? err as { message?: unknown } : null
  const m = (typeof err === 'string' ? err : rec && typeof rec.message === 'string' ? rec.message : '').toLowerCase()
  return m.includes('502') || m.includes('bad gateway') || m.includes('econnreset') || m.includes('socket hang up')
}

/**
 * 301/302 = 未登录或登录态失效。这类错误不能被过期缓存兜住，否则界面一直显示旧数据，
 * 用户永远看不到「需要重新登录」。桌面端是 api.rs 拼的 `API error: 301 Moved Permanently {...}`
 * （invoke 直接 reject 这个字符串），浏览器端是 `API error: 301`，两种都要能认出来。
 */
function isAuthError(err: unknown): boolean {
  const message = typeof err === 'string'
    ? err
    : err && typeof err === 'object' && typeof (err as { message?: unknown }).message === 'string'
      ? (err as { message: string }).message
      : ''
  return /API error: 30[12]\b/.test(message)
}

export async function request(
  endpoint: string,
  params: RequestParams = {},
  method: HttpMethod = 'GET',
  body: RequestParams | null = null,
  options: ApiRequestOptions = {},
): Promise<unknown> {
  const signal = options.signal
  throwIfAborted(signal)
  const sessionVersion = apiSession.getVersion()
  const apiBase = apiSession.getBase()
  const provider = options.provider || 'netease'
  const cookie = options.noCookie ? '' : apiSession.getCookie()
  const invoke = await getTauriInvoke()
  throwIfAborted(signal)
  const maxRetries = WRITE_ENDPOINTS.has(endpoint) ? 0 : 2
  const withRandomCNIP = options.randomCNIP !== false
  const requestParams = withRandomCNIP ? { randomCNIP: true, ...params } : params
  const requestBody = body ? (withRandomCNIP ? { randomCNIP: true, ...body } : body) : body
  const cacheTtl = getApiCacheTtl(endpoint, method, options)
  const cacheKey = createApiCacheKey({
    base: `${provider}:${apiBase}`,
    endpoint,
    params: requestParams,
    body: requestBody,
    cookie,
    ttl: cacheTtl,
  })
  if (cacheKey && !options.refresh) {
    const cached = await readApiCache(cacheKey).catch(() => null)
    throwIfAborted(signal)
    if (cached) return cached
  }
  if (invoke) {
    let attempt = 0
    while (attempt <= maxRetries) {
      try {
        throwIfAborted(signal)
        // ponytail: 取消只停止 JS 等待与回写，Rust 请求仍会完成；真要释放网络资源需增加 requestId/cancel IPC。
        const result = await withRequestTimeout(() => invoke('api_request', {
          request: {
            provider,
            base: apiBase,
            endpoint,
            params: requestParams,
            method,
            body: requestBody,
            cookie,
            allowErrorBody: !!options.allowErrorBody,
          },
        }), DEFAULT_TIMEOUT, signal) as ApiInvokeResult
        throwIfAborted(signal)
        if (options.saveCookie !== false) apiSession.saveCookieFromResponse(result.data, result.cookie, sessionVersion)
        if (isCacheableResponse(result.data)) writeApiCache(cacheKey, result.data, cacheTtl).catch(() => {})
        return result.data
      } catch (error) {
        throwIfAborted(signal)
        if (attempt < maxRetries && isProxyBadGateway(error)) {
          attempt++
          await new Promise(r => setTimeout(r, 200 * attempt))
          continue
        }
        // 登录态失效不能拿过期缓存顶替：那会让界面显示旧数据、掩盖「要重新登录」这件事
        if (!isAuthError(error)) {
          const stale = cacheKey ? await readApiCache(cacheKey, { allowExpired: true }).catch(() => null) : null
          throwIfAborted(signal)
          if (stale) return stale
        }
        throw normalizeError(error, 'api_request')
      }
    }
  }

  const requestBase = getRequestBase(apiBase)
  const url = requestBase.startsWith('http')
    ? new URL(`${requestBase}${endpoint}`)
    : new URL(`${requestBase}${endpoint}`, window.location.origin)
  // params 两条路径都要拼进 query，POST 也是：api.rs 对 POST 同样调 append_query_pairs。
  // 原来只拼 GET，POST 的 params 被静默丢弃（/login/status 的 timestamp、ua 一直没发出去）。
  // cookie 只有 GET 拼进 query——POST 的 cookie 走下面的表单字段，附两份会把登录态多泄一处。
  Object.entries(requestParams).forEach(([k, v]) => {
    if (v !== undefined && v !== null) url.searchParams.set(k, String(v))
  })
  if (method === 'GET' && cookie) url.searchParams.set('cookie', cookie)
  const opts: RequestInit = { method, credentials: options.browserCredentials || 'same-origin' }
  if (requestBody) {
    const formBody: Record<string, string> = {}
    if (cookie) formBody.cookie = cookie
    // 与原实现一致：不剔除 null/undefined，URLSearchParams 会把它们字符串化
    for (const [k, v] of Object.entries(requestBody)) formBody[k] = String(v)
    opts.headers = { 'Content-Type': 'application/x-www-form-urlencoded' }
    opts.body = new URLSearchParams(formBody).toString()
  }

  let attempt = 0
  while (attempt <= maxRetries) {
    try {
      throwIfAborted(signal)
      const data = await withRequestTimeout(async (requestSignal) => {
        const res = await fetch(url, { ...opts, signal: requestSignal })
        if (!res.ok && !options.allowErrorBody) {
          throw new AppError(`API error: ${res.status}`, {
            code: res.status,
            kind: res.status === 301 || res.status === 302 ? 'auth' : 'unknown',
          })
        }
        try {
          return await res.json()
        } catch (error) {
          throwIfAborted(requestSignal)
          // JSON 解析失败用 code:-1 标记，取消和超时继续向外抛出。
          return {
            code: res.ok ? -1 : res.status,
            message: res.ok ? `API response not JSON: ${res.status}` : `API error: ${res.status}`,
          }
        }
      }, DEFAULT_TIMEOUT, signal)
      throwIfAborted(signal)
      if (options.saveCookie !== false) apiSession.saveCookieFromResponse(data, '', sessionVersion)
      if (isCacheableResponse(data)) writeApiCache(cacheKey, data, cacheTtl).catch(() => {})
      return data
    } catch (error) {
      throwIfAborted(signal)
      if (attempt < maxRetries && isProxyBadGateway(error)) {
        attempt++
        await new Promise(r => setTimeout(r, 200 * attempt))
        continue
      }
      if (!isAuthError(error)) {
        const stale = cacheKey ? await readApiCache(cacheKey, { allowExpired: true }).catch(() => null) : null
        throwIfAborted(signal)
        if (stale) return stale
      }
      throw normalizeError(error, 'fetch')
    }
  }
}
