import { newQuickJSWASMModule, newVariant, RELEASE_SYNC, type QuickJSContext, type QuickJSRuntime } from 'quickjs-emscripten'
import { lxCrypto } from './lx-crypto.ts'

type WorkerMessage = { type: string; script?: string; info?: unknown; request?: unknown; id?: number; payload?: unknown }
const channel = self as unknown as { postMessage(message: unknown): void; onmessage: ((event: MessageEvent<WorkerMessage>) => void) | null }
let runtime: QuickJSRuntime | null = null
let context: QuickJSContext | null = null
let deadline = 0
let eventCount = 0
let timerCount = 0
const hostTimers = new Map<number, ReturnType<typeof setTimeout>>()

const bootstrap = `
(() => {
  let handler = null, inited = false, nextId = 0, nextTimerId = 0
  const callbacks = new Map()
  const timers = new Map()
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  const encode64 = bytes => {
    let output = ''
    for (let i = 0; i < bytes.length; i += 3) {
      const a = bytes[i], b = bytes[i + 1], c = bytes[i + 2]
      output += alphabet[a >> 2] + alphabet[((a & 3) << 4) | ((b || 0) >> 4)] +
        (b === undefined ? '=' : alphabet[((b & 15) << 2) | ((c || 0) >> 6)]) +
        (c === undefined ? '=' : alphabet[c & 63])
    }
    return output
  }
  const decode64 = value => {
    const clean = value.replace(/\\s/g, '')
    if (!/^[A-Za-z0-9+/]*={0,2}$/.test(clean) || clean.length % 4 === 1) throw new Error('Invalid base64')
    const output = []; let bits = 0, accumulator = 0
    for (const char of clean.replace(/=+$/, '')) {
      accumulator = (accumulator << 6) | alphabet.indexOf(char); bits += 6
      if (bits >= 8) { bits -= 8; output.push((accumulator >> bits) & 255) }
    }
    return output
  }
  const utf8Bytes = value => {
    const encoded = encodeURIComponent(value), output = []
    for (let i = 0; i < encoded.length; i++) {
      if (encoded[i] === '%') { output.push(parseInt(encoded.slice(i + 1, i + 3), 16)); i += 2 }
      else output.push(encoded.charCodeAt(i))
    }
    return output
  }
  const bufferString = (bytes, encoding = 'utf8') => {
    if (bytes.length > 1048576) throw new Error('Buffer exceeds limit')
    switch (String(encoding).toLowerCase().replace('-', '')) {
      case 'base64': return encode64(bytes)
      case 'hex': return Array.from(bytes, n => n.toString(16).padStart(2, '0')).join('')
      case 'binary': case 'latin1': return Array.from(bytes, n => String.fromCharCode(n)).join('')
      case 'utf8': return decodeURIComponent(Array.from(bytes, n => '%' + n.toString(16).padStart(2, '0')).join(''))
      default: throw new Error('Unsupported buffer encoding')
    }
  }
  class LxBuffer extends Uint8Array { toString(encoding = 'utf8') { return bufferString(this, encoding) } }
  const bufferFrom = (value, encoding = 'utf8') => {
    if (value == null || value.length > 1048576 || value.byteLength > 1048576) throw new Error('Buffer exceeds limit')
    if (typeof value !== 'string') return new LxBuffer(value)
    switch (String(encoding).toLowerCase().replace('-', '')) {
      case 'utf8': return new LxBuffer(utf8Bytes(value))
      case 'base64': return new LxBuffer(decode64(value))
      case 'hex': {
        if (value.length % 2 || !/^[a-f0-9]*$/i.test(value)) throw new Error('Invalid hex')
        return new LxBuffer(value.match(/../g)?.map(pair => parseInt(pair, 16)) || [])
      }
      case 'binary': case 'latin1': return new LxBuffer(Array.from(value, char => char.charCodeAt(0) & 255))
      default: throw new Error('Unsupported buffer encoding')
    }
  }
  const EVENT_NAMES = Object.freeze({ request: 'request', inited: 'inited', updateAlert: 'updateAlert' })
  const lx = Object.freeze({
    EVENT_NAMES, env: 'desktop', version: '2.0.0', currentScriptInfo: JSON.parse(__script_info),
    // ponytail: 压缩接口尚未实现，需要时应先增加有大小上限的异步桥接。
    utils: Object.freeze({
      buffer: Object.freeze({ from: bufferFrom, bufToString: bufferString }),
      crypto: Object.freeze(Object.fromEntries(['aesEncrypt', 'rsaEncrypt', 'randomBytes', 'md5'].map(name => [name, (...args) => {
        const result = JSON.parse(__host_crypto(name, JSON.stringify(args.map(value => value instanceof Uint8Array ? Array.from(value) : value))))
        return Array.isArray(result) ? new LxBuffer(result) : result
      }]))),
    }),
    on(event, fn) {
      if (event !== 'request' || typeof fn !== 'function') return Promise.reject(new Error('Unsupported event'))
      handler = fn; return Promise.resolve()
    },
    send(event, data) {
      if (event !== 'inited' || inited) return Promise.reject(new Error('Unsupported or duplicate event'))
      inited = true; __host_event('init', JSON.stringify(data)); return Promise.resolve()
    },
    request(url, options, callback) {
      if (typeof callback !== 'function') throw new TypeError('callback required')
      const id = ++nextId; callbacks.set(id, callback)
      __host_request(id, String(url), JSON.stringify(options || {}))
      return () => { callbacks.delete(id); __host_cancel(id) }
    },
  })
  globalThis.lx = lx; globalThis.window = globalThis
  globalThis.btoa = value => encode64(bufferFrom(String(value), 'binary'))
  globalThis.atob = value => bufferString(decode64(String(value)), 'binary')
  globalThis.console = Object.freeze({ log() {}, info() {}, warn() {}, error() {}, debug() {}, group() {}, groupEnd() {} })
  const schedule = (fn, ms, repeat, args) => {
    if (typeof fn !== 'function') throw new TypeError('Timer callback must be a function')
    const id = ++nextTimerId
    const delay = Math.min(15000, Math.max(10, Number(ms) || 0))
    timers.set(id, { fn, delay, repeat, args }); __host_timer(id, delay)
    return id
  }
  globalThis.setTimeout = (fn, ms, ...args) => schedule(fn, ms, false, args)
  globalThis.setInterval = (fn, ms, ...args) => schedule(fn, ms, true, args)
  globalThis.clearTimeout = globalThis.clearInterval = id => { timers.delete(id); __host_clear_timer(id) }
  globalThis.__lx_timer = id => {
    const timer = timers.get(id); if (!timer) return
    if (!timer.repeat) timers.delete(id)
    timer.fn(...timer.args)
    if (timer.repeat && timers.has(id)) __host_timer(id, timer.delay)
  }
  globalThis.__lx_respond = (id, raw) => {
    const callback = callbacks.get(id); if (!callback) return
    callbacks.delete(id); const result = JSON.parse(raw)
    if (result.error) {
      // 音源可能忽略 err 并读取空响应；这时保留原始网络错误，便于定位。
      try { callback(new Error(result.error), null, null) } catch { throw new Error(result.error) }
    }
    else callback(null, result.response, result.response.body)
  }
  globalThis.__lx_invoke = raw => {
    if (!handler) throw new Error('音源未注册请求事件')
    let result = handler(JSON.parse(raw))
    if (!result || typeof result.then !== 'function') throw new Error('音源请求必须返回 Promise')
    result.then(value => __host_event('result', JSON.stringify(value)), error => __host_event('error', String(error?.message || error)))
  }
  globalThis.__lx_check = () => { if (!inited || typeof handler !== 'function') throw new Error('音源未注册请求事件'); __host_event('validated', 'true') }
})()
`

function evaluate(code: string): void {
  if (!context || !runtime) throw new Error('音源运行时不可用')
  deadline = Date.now() + 3000
  const result = context.evalCode(code)
  if (result.error) {
    const error = context.dump(result.error)
    result.error.dispose()
    throw new Error(typeof error === 'string' ? error : error?.message || '音源脚本执行失败')
  }
  result.value.dispose()
  for (let count = 0; count < 1024 && runtime.hasPendingJob(); count++) {
    if (Date.now() >= deadline) throw new Error('音源脚本执行超时')
    const jobs = runtime.executePendingJobs(1)
    if (jobs.error) {
      const error = context.dump(jobs.error)
      jobs.error.dispose()
      throw new Error(error?.message || '音源异步任务失败')
    }
  }
  if (runtime.hasPendingJob()) throw new Error('音源异步任务过多')
}

async function start(message: WorkerMessage): Promise<void> {
  if (context || typeof message.script !== 'string') throw new Error('音源初始化失败')
  const memory = new WebAssembly.Memory({ initial: 256, maximum: 512 })
  const module = await newQuickJSWASMModule(newVariant(RELEASE_SYNC, { wasmMemory: memory }))
  if (module.getWasmMemory() !== memory) throw new Error('音源内存限制不可用')
  runtime = module.newRuntime()
  runtime.setMemoryLimit(24 * 1024 * 1024)
  runtime.setMaxStackSize(256 * 1024)
  runtime.setInterruptHandler(() => Date.now() >= deadline)
  context = runtime.newContext()
  const info = context.newString(JSON.stringify(message.info || {}))
  context.setProp(context.global, '__script_info', info); info.dispose()
  const event = context.newFunction('__host_event', (type, payload) => {
    const name = context!.getString(type), data = context!.getString(payload)
    if (++eventCount > 64 || name.length > 32 || data.length > 65536) throw new Error('音源消息超出限制')
    channel.postMessage({ type: name, payload: data })
  })
  context.setProp(context.global, '__host_event', event); event.dispose()
  const cryptoBridge = context.newFunction('__host_crypto', (name, payload) => {
    const operation = context!.getString(name), raw = context!.getString(payload)
    if (++eventCount > 64 || raw.length > 300000) throw new Error('音源加密请求超出限制')
    const args: unknown = JSON.parse(raw)
    if (!Array.isArray(args)) throw new Error('音源加密参数无效')
    return context!.newString(JSON.stringify(lxCrypto(operation, args)))
  })
  context.setProp(context.global, '__host_crypto', cryptoBridge); cryptoBridge.dispose()
  const request = context.newFunction('__host_request', (id, url, options) => {
    const target = context!.getString(url), data = context!.getString(options)
    if (++eventCount > 64 || target.length > 2048 || data.length > 65536) throw new Error('音源请求超出限制')
    channel.postMessage({ type: 'http', id: context!.getNumber(id), url: target, options: data })
  })
  context.setProp(context.global, '__host_request', request); request.dispose()
  const cancel = context.newFunction('__host_cancel', id => {
    if (++eventCount > 64) throw new Error('音源消息超出限制')
    channel.postMessage({ type: 'cancel', id: context!.getNumber(id) })
  })
  context.setProp(context.global, '__host_cancel', cancel); cancel.dispose()
  const timer = context.newFunction('__host_timer', (idHandle, delayHandle) => {
    const id = context!.getNumber(idHandle), delay = context!.getNumber(delayHandle)
    if (++timerCount > 128 || hostTimers.size >= 32 || hostTimers.has(id)) throw new Error('音源定时器超出限制')
    hostTimers.set(id, setTimeout(() => {
      hostTimers.delete(id)
      try { evaluate(`__lx_timer(${JSON.stringify(id)})`) }
      catch (error) { channel.postMessage({ type: 'error', payload: error instanceof Error ? error.message : '音源定时器失败' }) }
    }, delay))
  })
  context.setProp(context.global, '__host_timer', timer); timer.dispose()
  const clearTimer = context.newFunction('__host_clear_timer', idHandle => {
    const id = context!.getNumber(idHandle), timer = hostTimers.get(id)
    if (timer) clearTimeout(timer)
    hostTimers.delete(id)
  })
  context.setProp(context.global, '__host_clear_timer', clearTimer); clearTimer.dispose()
  evaluate(bootstrap)
  evaluate(message.script)
  channel.postMessage({ type: 'ready' })
}

channel.onmessage = event => {
  const message = event.data
  void (async () => {
    if (message.type === 'start') return start(message)
    if (message.type === 'validate') return evaluate('__lx_check()')
    if (message.type === 'invoke') return evaluate(`__lx_invoke(${JSON.stringify(JSON.stringify(message.request))})`)
    if (message.type === 'httpResult') return evaluate(`__lx_respond(${JSON.stringify(message.id)}, ${JSON.stringify(JSON.stringify(message.payload))})`)
  })().catch(error => channel.postMessage({ type: 'error', payload: error instanceof Error ? error.message : '音源运行失败' }))
}
