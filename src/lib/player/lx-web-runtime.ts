import { parseLxDeclarations, parseLxScriptInfo, type LxDeclarations } from './lx-protocol.ts'
import type { LxMusicUrlRequest } from './lx-playback.ts'
import type { LxSourceRecord } from './lx-sources.ts'
import type { SongId } from '../types/music.ts'
import { restrictNeteaseSearchResults } from './lx-track-match.ts'

const MAX_BYTES = 1024 * 1024
const MAX_REQUESTS = 12

export function validateLxNetworkUrl(raw: string): URL {
  let url: URL
  try { url = new URL(raw) } catch { throw new Error('音源网络地址无效') }
  const host = url.hostname.toLowerCase()
  if (url.protocol === 'http:') throw new Error(`音源请求了 HTTP 地址（${host}），网页音源只支持 HTTPS`)
  if (url.protocol !== 'https:' || url.username || url.password || !host.includes('.') ||
      /^\d+[.\d]*$/.test(host) || host.startsWith('[') ||
      /(?:^|\.)(localhost|localdomain|local|lan|internal|home|test|invalid)$/.test(host) ||
      /(?:^|\.)(?:home\.arpa|nip\.io|sslip\.io|xip\.io|localtest\.me|lvh\.me|vcap\.me)$/.test(host)) {
    throw new Error('音源网络地址必须是 HTTPS 域名，不能使用本机或 IP 地址')
  }
  if (typeof location !== 'undefined' && url.origin === location.origin) throw new Error('音源不能请求应用自身地址')
  return url
}

export function parseAllowedLxHosts(input: string): string[] {
  const hosts = input.split(/[\s,，]+/).filter(Boolean).map(value => {
    if (/[/?#@]/.test(value)) throw new Error('允许的域名只能填写主机名，可包含端口')
    const url = validateLxNetworkUrl(`https://${value}`)
    return url.host.toLowerCase()
  })
  if (hosts.length > 20) throw new Error('最多允许 20 个音源域名')
  return [...new Set(hosts)]
}

async function readLimited(response: Response): Promise<Uint8Array> {
  if (!response.body) return new Uint8Array()
  const reader = response.body.getReader()
  const chunks: Uint8Array[] = []
  let size = 0
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      size += value.length
      if (size > MAX_BYTES) { await reader.cancel(); throw new Error('音源响应超过大小限制') }
      chunks.push(value)
    }
  } finally { reader.releaseLock() }
  const bytes = new Uint8Array(size)
  let offset = 0
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length }
  return bytes
}

export async function downloadLxScript(raw: string, signal?: AbortSignal): Promise<string> {
  const url = validateLxNetworkUrl(raw)
  let response: Response
  try { response = await fetch(url, { credentials: 'omit', redirect: 'error', cache: 'no-store', referrerPolicy: 'no-referrer', signal }) }
  catch (error) {
    if (error instanceof TypeError) throw new Error('下载音源失败，请检查网络、跨域权限及重定向')
    throw error
  }
  if (!response.ok) throw new Error(`下载音源失败：HTTP ${response.status}`)
  const script = new TextDecoder('utf-8', { fatal: true }).decode(await readLimited(response))
  parseLxScriptInfo(script)
  return script
}

type WorkerOutput = { type: string; payload?: string; id?: number; url?: string; options?: string }

async function browserRequest(raw: string, optionsJson: string, allowed: Set<string>, signal: AbortSignal, songId?: SongId): Promise<unknown> {
  if (raw.length > 2048 || optionsJson.length > 65536) throw new Error('音源请求过大')
  const url = validateLxNetworkUrl(raw)
  if (!allowed.has(url.host.toLowerCase())) throw new Error(`音源请求的域名未获允许：${url.host}`)
  let options: Record<string, unknown>
  try { options = JSON.parse(optionsJson) as Record<string, unknown> } catch { throw new Error('音源请求参数无效') }
  if (!options || typeof options !== 'object' || Array.isArray(options)) throw new Error('音源请求参数无效')
  const method = String(options.method || 'GET').toUpperCase()
  // ponytail: 网页仅支持 GET/POST 与少量请求头；需要更多协议能力时应先设计可验证的网络权限与跨域策略。
  if (method !== 'GET' && method !== 'POST') throw new Error('音源请求方法不受支持')
  if (options.formData) throw new Error('网页暂不支持音源 multipart 请求')
  const headers = new Headers()
  if (options.headers && typeof options.headers === 'object' && !Array.isArray(options.headers)) {
    for (const [key, value] of Object.entries(options.headers)) {
      if (['accept', 'content-type'].includes(key.toLowerCase()) && typeof value === 'string' && value.length <= 1024) headers.set(key, value)
    }
  }
  let body: string | undefined
  if (typeof options.body === 'string') body = options.body
  else if (options.form && typeof options.form === 'object' && !Array.isArray(options.form)) {
    body = new URLSearchParams(options.form as Record<string, string>).toString()
    headers.set('content-type', 'application/x-www-form-urlencoded')
  }
  if (body && body.length > 65536) throw new Error('音源请求内容过大')
  let response: Response
  try { response = await fetch(url, { method, headers, body: method === 'POST' ? body : undefined, credentials: 'omit', redirect: 'error', cache: 'no-store', referrerPolicy: 'no-referrer', signal }) }
  catch (error) {
    if (error instanceof TypeError) throw new Error('音源接口请求失败，请检查网络、跨域权限及重定向')
    throw error
  }
  const bytes = await readLimited(response)
  const text = new TextDecoder().decode(bytes)
  let value: unknown = text
  try { value = JSON.parse(text) } catch { /* non-JSON responses are strings */ }
  const matched = restrictNeteaseSearchResults(url, value, songId)
  const responseBytes = matched === value ? bytes : new TextEncoder().encode(JSON.stringify(matched))
  const responseHeaders: Record<string, string> = {}
  response.headers.forEach((value, key) => { responseHeaders[key] = value })
  if (matched !== value) delete responseHeaders['content-length']
  return { statusCode: response.status, statusMessage: response.statusText, headers: responseHeaders, bytes: responseBytes.length, raw: Array.from(responseBytes), body: matched }
}

async function execute(source: LxSourceRecord, request?: LxMusicUrlRequest, signal?: AbortSignal): Promise<LxDeclarations | string> {
  if (signal?.aborted) throw new DOMException('已取消', 'AbortError')
  const allowed = new Set([validateLxNetworkUrl(source.url).host.toLowerCase(), ...source.allowedHosts])
  const worker = new Worker(new URL('./lx-web-worker.ts', import.meta.url), { type: 'module' })
  const pending = new Map<number, AbortController>()
  let count = 0
  let initialized: LxDeclarations | undefined
  let ready = false
  let validationRequested = false
  let playbackStarted = false
  return await new Promise((resolve, reject) => {
    let settled = false
    const finish = (error?: Error, result?: LxDeclarations | string) => {
      if (settled) return
      settled = true; clearTimeout(timer); signal?.removeEventListener('abort', abort)
      for (const controller of pending.values()) controller.abort()
      worker.terminate()
      if (error) reject(error); else resolve(result!)
    }
    const abort = () => finish(new DOMException('已取消', 'AbortError'))
    const timer = setTimeout(() => finish(new Error('音源运行超时')), 15000)
    signal?.addEventListener('abort', abort, { once: true })
    const onReady = () => {
      if (!ready || !initialized) return
      if (!validationRequested) { validationRequested = true; worker.postMessage({ type: 'validate' }) }
    }
    worker.onerror = () => finish(new Error('音源运行时加载失败'))
    worker.onmessage = (event: MessageEvent<WorkerOutput>) => {
      const message = event.data
      try {
        if (message.type === 'ready') { ready = true; onReady(); return }
        if (message.type === 'init') { initialized = parseLxDeclarations(JSON.parse(message.payload || '')); onReady(); return }
        if (message.type === 'validated') {
          if (!validationRequested || !initialized) throw new Error('音源初始化状态无效')
          if (request) { playbackStarted = true; worker.postMessage({ type: 'invoke', request }) }
          else finish(undefined, initialized)
          return
        }
        if (message.type === 'error') { finish(new Error(message.payload || '音源运行失败')); return }
        if (message.type === 'result') {
          const result: unknown = JSON.parse(message.payload || 'null')
          if (typeof result !== 'string') throw new Error('音源返回的播放地址无效')
          finish(undefined, result); return
        }
        if (message.type === 'cancel' && typeof message.id === 'number') { pending.get(message.id)?.abort(); return }
        if (message.type === 'http' && typeof message.id === 'number' && typeof message.url === 'string' && typeof message.options === 'string') {
          const id = message.id
          if (++count > MAX_REQUESTS || pending.size >= 3 || pending.has(id)) throw new Error('音源请求次数过多')
          const controller = new AbortController()
          pending.set(id, controller)
          const timeout = setTimeout(() => controller.abort(), 8000)
          const songId = playbackStarted && request?.source === 'wy' ? request.info.musicInfo.meta?.songId : undefined
          void browserRequest(message.url, message.options, allowed, controller.signal, songId).then(
            response => worker.postMessage({ type: 'httpResult', id, payload: { response } }),
            error => worker.postMessage({ type: 'httpResult', id, payload: { error: error instanceof Error ? error.message : '网络请求失败' } }),
          ).finally(() => { clearTimeout(timeout); pending.delete(id) })
        }
      } catch (error) { finish(error instanceof Error ? error : new Error('音源响应无效')) }
    }
    const info = { ...parseLxScriptInfo(source.script), rawScript: source.script }
    worker.postMessage({ type: 'start', script: source.script, info })
    if (signal?.aborted) abort()
  })
}

export async function initializeWebLxSource(source: LxSourceRecord, signal?: AbortSignal): Promise<LxDeclarations> {
  return await execute(source, undefined, signal) as LxDeclarations
}

export async function runWebLxSource(source: LxSourceRecord, request: LxMusicUrlRequest, signal: AbortSignal): Promise<string> {
  return await execute(source, request, signal) as string
}
