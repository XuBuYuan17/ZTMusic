import { downloadLxScript, initializeWebLxSource, runWebLxSource } from '../../src/lib/player/lx-web-runtime.ts'
import { parseLxScriptInfo } from '../../src/lib/player/lx-protocol.ts'
import type { LxSourceRecord } from '../../src/lib/player/lx-sources.ts'
import type { LxMusicUrlRequest } from '../../src/lib/player/lx-playback.ts'

const output = document.querySelector('#result')!
const script = `/**
 * @name Test source
 */
lx.on(lx.EVENT_NAMES.request, ({info}) => Promise.resolve('https://example.com/' + info.type))
lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}})`
const source: LxSourceRecord = { id: 'test', url: 'https://example.com/source.js', script, info: parseLxScriptInfo(script), declarations: {}, enabled: true, allowedHosts: [] }
const request = { source: 'wy', action: 'musicUrl', info: { type: '128k', musicInfo: {} } } as LxMusicUrlRequest
try {
  const declarations = await initializeWebLxSource(source)
  if (!declarations.wy?.qualitys.includes('128k')) throw new Error('initialization failed')
  const result = await runWebLxSource({ ...source, declarations }, request, new AbortController().signal)
  if (result !== 'https://example.com/128k') throw new Error('resolution failed')
  const cryptoScript = `/**\n * @name Crypto test\n */
const { crypto, buffer } = lx.utils
lx.on(lx.EVENT_NAMES.request, () => {
  const key = buffer.from('0123456789abcdef')
  const encrypted = crypto.aesEncrypt(buffer.from('hello'), 'aes-128-ecb', key, null)
  return Promise.resolve('https://example.com/' + crypto.md5('hello') + '/' + buffer.bufToString(encrypted, 'hex') + '/' + crypto.randomBytes(16).length)
})
lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}})`
  const cryptoResult = await runWebLxSource({ ...source, script: cryptoScript }, request, new AbortController().signal)
  if (cryptoResult !== 'https://example.com/5d41402abc4b2a76b9719d911017c592/674c7ef38e78cabd9cec9c125823a639/16') throw new Error('crypto bridge failed')
  const badHttpScript = `/**\n * @name HTTP test\n */
lx.request('http://example.com/api', {}, (error, response) => response.statusCode)`
  let networkError = ''
  try { await initializeWebLxSource({ ...source, script: badHttpScript }) } catch (error) { networkError = String(error) }
  if (!networkError.includes('HTTP 地址')) throw new Error('initialization network error was lost')
  if (new URLSearchParams(location.search).has('local')) {
    output.textContent = 'PASS: browser QuickJS, crypto bridge, HTTP error reporting, and mock URL resolution. Audio playback not tested.'
  } else {
  const networkScript = `/**\n * @name Network test\n */
lx.on(lx.EVENT_NAMES.request, () => new Promise((resolve, reject) => lx.request('https://api.github.com/zen', {}, (error, response) => error ? reject(error) : resolve(response.statusCode === 200 ? 'https://example.com/ok' : 'failed'))))
lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}})`
  const networkSource = { ...source, script: networkScript, allowedHosts: ['api.github.com'] }
  const networkResult = await runWebLxSource(networkSource, request, new AbortController().signal)
  if (networkResult !== 'https://example.com/ok') throw new Error('HTTPS bridge request failed')
  let blocked = false
  try { await runWebLxSource({ ...networkSource, allowedHosts: [] }, request, new AbortController().signal) } catch { blocked = true }
  if (!blocked) throw new Error('unapproved network host was not blocked')
  const timerScript = `/**\n * @name Timer test\n */
lx.on(lx.EVENT_NAMES.request, () => new Promise(resolve => setTimeout(() => resolve('https://example.com/timer'), 20)))
lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}})`
  const timerResult = await runWebLxSource({ ...source, script: timerScript }, request, new AbortController().signal)
  if (timerResult !== 'https://example.com/timer') throw new Error('timer bridge failed')
  const bufferScript = `/**\n * @name Buffer test\n */
lx.on(lx.EVENT_NAMES.request, () => Promise.resolve('https://example.com/' + lx.utils.buffer.bufToString(lx.utils.buffer.from('测试', 'utf-8'), 'base64')))
lx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}})`
  const bufferResult = await runWebLxSource({ ...source, script: bufferScript }, request, new AbortController().signal)
  if (bufferResult !== 'https://example.com/5rWL6K+V') throw new Error('buffer conversion failed')
  let missingHandler = false
  try { await initializeWebLxSource({ ...source, script: `/**\n * @name No handler\n */\nlx.send(lx.EVENT_NAMES.inited, {sources:{wy:{type:'music',actions:['musicUrl'],qualitys:['128k']}}})` }) } catch { missingHandler = true }
  if (!missingHandler) throw new Error('source without a request handler was accepted')
  const publicUrl = 'https://raw.githubusercontent.com/luanmuc/lx-music-source/master/lx-source.js'
  const publicScript = await downloadLxScript(publicUrl, AbortSignal.timeout(15000))
  const publicSource = { ...source, url: publicUrl, script: publicScript, info: parseLxScriptInfo(publicScript) }
  const publicDeclarations = await initializeWebLxSource(publicSource)
  if (!publicDeclarations.wy?.actions.includes('musicUrl')) throw new Error('public source lacks NetEase playback')
  let interrupted = false
  try { await initializeWebLxSource({ ...source, script: '/**\n * @name Loop\n */\nwhile(true) {}' }) } catch { interrupted = true }
  if (!interrupted) throw new Error('infinite loop was not interrupted')
  output.textContent = 'PASS: browser QuickJS, crypto, HTTPS bridge, network errors, domain restriction, timers, buffer, public source initialization, mock URL resolution, and loop interruption. Audio playback not tested.'
  }
} catch (error) {
  output.textContent = `FAIL: ${error instanceof Error ? error.message : String(error)}`
}
