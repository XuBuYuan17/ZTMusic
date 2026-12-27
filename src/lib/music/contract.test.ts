import assert from 'node:assert/strict'
import {
  DEFAULT_SOURCE_VERSION,
  PROVIDER_SOURCE_KIND,
  SOURCE_KINDS,
  formatTrackKey,
  parseSourceError,
  parseTrackKey,
  sourceKindForProvider,
  trackKeyOfStream,
} from './contract.ts'
import { musicProviders } from './service.ts'

// TrackKey 与 Rust TrackKey::parse 规则一致：只按第一个冒号切分，含冒号的 id 原样保留
const webdav = parseTrackKey('webdav:https://host:8443/a.mp3')
assert.deepEqual(webdav, { source: 'webdav', sourceId: 'https://host:8443/a.mp3', sourceVersion: DEFAULT_SOURCE_VERSION })
assert.equal(formatTrackKey(webdav!), 'webdav:https://host:8443/a.mp3')
assert.equal(parseTrackKey('ncm:186016')?.sourceId, '186016')
for (const source of SOURCE_KINDS) assert.equal(parseTrackKey(`${source}:42`)?.source, source)
assert.equal(parseTrackKey('nocolon'), null)
assert.equal(parseTrackKey('ncm:'), null)
assert.equal(parseTrackKey(':42'), null)
assert.equal(parseTrackKey('tidal:1'), null)
assert.equal(trackKeyOfStream({ trackUid: 'qq:003ah1aS0yUWT' })?.source, 'qq')

// Rust SourceError 外部标签 serde 形状 → 前端错误码
assert.deepEqual(parseSourceError('Timeout'), { code: 'timeout', message: 'Timeout', retryable: true })
assert.deepEqual(parseSourceError('AuthExpired'), { code: 'auth_expired', message: 'AuthExpired', retryable: false })
assert.deepEqual(parseSourceError('NoPlayableStream'), { code: 'no_playable_stream', message: 'NoPlayableStream', retryable: true })
assert.deepEqual(parseSourceError('Exhausted'), { code: 'exhausted', message: 'Exhausted', retryable: false })
assert.deepEqual(parseSourceError({ Unsupported: 'search' }), { code: 'unsupported', message: 'search', retryable: false })
assert.deepEqual(parseSourceError({ Network: 'dns failed' }), { code: 'network', message: 'dns failed', retryable: false })
assert.deepEqual(parseSourceError({ Parse: 'bad json' }), { code: 'parse', message: 'bad json', retryable: false })
assert.deepEqual(parseSourceError({ Storage: 'disk full' }), { code: 'storage', message: 'disk full', retryable: false })
assert.deepEqual(parseSourceError({ HttpStatus: 403 }), { code: 'http_status', message: 'HTTP 403', status: 403, retryable: true })
assert.equal(parseSourceError({ HttpStatus: 400 })?.retryable, false)
assert.equal(parseSourceError({ HttpStatus: 502 })?.retryable, true)
assert.deepEqual(parseSourceError({ Upstream: [404, 'no copyright'] }), { code: 'upstream', message: 'no copyright', upstreamCode: 404, retryable: true })
assert.equal(parseSourceError({ Unknown: 1 }), null)
assert.equal(parseSourceError(null), null)

// 基础注册：前端 registry 的内置 provider 都能映射到契约 sourceKind
const ids = musicProviders.list().map(provider => provider.id).sort()
assert.deepEqual(ids, ['bilibili', 'netease'])
for (const id of ids) {
  const kind = sourceKindForProvider(id)
  assert.ok(kind && (SOURCE_KINDS as readonly string[]).includes(kind), `${id} maps to a contract source kind`)
}
assert.equal(sourceKindForProvider('netease'), PROVIDER_SOURCE_KIND.netease)
assert.equal(sourceKindForProvider('bilibili'), PROVIDER_SOURCE_KIND.bilibili)
assert.equal(sourceKindForProvider('unknown'), null)

console.log('music contract: track key, Rust SourceError decoding and provider registration mapping passed')
