import assert from 'node:assert/strict'
import { downloadLxScript, parseAllowedLxHosts, validateLxNetworkUrl } from './lx-web-runtime.ts'

Object.defineProperty(globalThis, 'location', { configurable: true, value: new URL('https://app.example.com/') })
assert.throws(() => validateLxNetworkUrl('http://example.com/'), /HTTP 地址.*example\.com/)
for (const url of ['http://example.com/', 'https://127.0.0.1/', 'https://[::1]/', 'https://localhost/', 'https://localhost.localdomain/', 'https://127.0.0.1.nip.io/', 'https://host.local/', 'https://app.example.com/a', 'https://user:pass@example.com/']) {
  assert.throws(() => validateLxNetworkUrl(url), `rejects ${url}`)
}
assert.deepEqual(parseAllowedLxHosts('API.EXAMPLE.COM, api.example.com music.example.com:8443'), ['api.example.com', 'music.example.com:8443'])
assert.throws(() => parseAllowedLxHosts('example.com/path'), /域名/)
assert.throws(() => parseAllowedLxHosts('localhost'), /本机/)

const originalFetch = globalThis.fetch
let options: RequestInit | undefined
globalThis.fetch = (async (_input, init) => {
  options = init
  return new Response('/**\n * @name 测试音源\n */\n')
}) as typeof fetch
try {
  assert.match(await downloadLxScript('https://source.example.com/a.js'), /测试音源/)
  assert.equal(options?.credentials, 'omit')
  assert.equal(options?.redirect, 'error')
  assert.equal(options?.referrerPolicy, 'no-referrer')
  globalThis.fetch = (async () => new Response(new Uint8Array(1024 * 1024 + 1))) as typeof fetch
  await assert.rejects(downloadLxScript('https://source.example.com/a.js'), /大小限制/)
  globalThis.fetch = (async () => { throw new TypeError('Failed to fetch') }) as typeof fetch
  await assert.rejects(downloadLxScript('https://source.example.com/a.js'), /跨域/)
} finally { globalThis.fetch = originalFetch }
console.log('LX web network boundaries and script download: passed')
