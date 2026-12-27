/**
 * 跨端统一音源契约（前端镜像；Rust 侧见 src-tauri/src/sources/contract.rs）。
 * 字段命名与 Rust serde camelCase 输出一一对应，供 Provider 适配与 Android 直连解析对齐。
 */

export const SOURCE_KINDS = ['ncm', 'qq', 'kuwo', 'bili', 'local', 'webdav'] as const
export type ContractSourceKind = typeof SOURCE_KINDS[number]
export const DEFAULT_SOURCE_VERSION = 1

export interface TrackKey {
  source: ContractSourceKind
  sourceId: string
  sourceVersion?: number
}

export interface StreamInfo {
  trackUid: string
  url: string
  quality: string
  format: string
  headers: Array<[string, string]>
  expiresAtMs: number
}

export type SourceErrorCode =
  | 'unsupported'
  | 'timeout'
  | 'network'
  | 'http_status'
  | 'auth_expired'
  | 'upstream'
  | 'no_playable_stream'
  | 'parse'
  | 'storage'
  | 'exhausted'

export interface SourceError {
  code: SourceErrorCode
  message: string
  /** http_status 时的 HTTP 状态码 */
  status?: number
  /** upstream 时的上游业务码 */
  upstreamCode?: number
  retryable: boolean
}

/** 前端 provider id ↔ 契约 sourceKind（Rust `SourceKind` serde 名）。 */
export const PROVIDER_SOURCE_KIND: Readonly<Record<string, ContractSourceKind>> = Object.freeze({
  netease: 'ncm',
  bilibili: 'bili',
})

export function sourceKindForProvider(providerId: string): ContractSourceKind | null {
  return PROVIDER_SOURCE_KIND[providerId] ?? null
}

export function isContractSourceKind(value: string): value is ContractSourceKind {
  return (SOURCE_KINDS as readonly string[]).includes(value)
}

/** 解析 `{source}:{source_id}`；只按第一个冒号切分，未知源或空 id 返回 null。 */
export function parseTrackKey(trackUid: string): TrackKey | null {
  if (typeof trackUid !== 'string') return null
  const separator = trackUid.indexOf(':')
  if (separator <= 0 || separator === trackUid.length - 1) return null
  const source = trackUid.slice(0, separator)
  if (!isContractSourceKind(source)) return null
  return { source, sourceId: trackUid.slice(separator + 1), sourceVersion: DEFAULT_SOURCE_VERSION }
}

export function formatTrackKey(key: TrackKey): string {
  return `${key.source}:${key.sourceId}`
}

export function trackKeyOfStream(stream: Pick<StreamInfo, 'trackUid'>): TrackKey | null {
  return parseTrackKey(stream.trackUid)
}

const UNIT_CODES: Record<string, SourceErrorCode> = {
  Timeout: 'timeout',
  AuthExpired: 'auth_expired',
  NoPlayableStream: 'no_playable_stream',
  Exhausted: 'exhausted',
}

function retryableFor(code: SourceErrorCode, status?: number): boolean {
  if (code === 'timeout' || code === 'no_playable_stream' || code === 'upstream') return true
  if (code === 'http_status') return status === 403 || status === 404 || status === 429 || (status !== undefined && status >= 500 && status <= 599)
  return false
}

/**
 * 解析 Rust `SourceError` 的 serde 外部标签形状：
 * 单元变体为字符串（"Timeout"），newtype 为 {Network: "..."}，元组为 {Upstream: [code, "..."]}。
 * 无法识别时返回 null，由调用方回退到通用错误展示。
 */
export function parseSourceError(value: unknown): SourceError | null {
  if (typeof value === 'string') {
    const code = UNIT_CODES[value]
    return code ? { code, message: value, retryable: retryableFor(code) } : null
  }
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  const entries = Object.entries(value as Record<string, unknown>)
  if (entries.length !== 1) return null
  const [variant, payload] = entries[0]!
  switch (variant) {
    case 'Unsupported':
      return { code: 'unsupported', message: String(payload ?? ''), retryable: false }
    case 'Network':
    case 'Parse':
    case 'Storage': {
      const code = variant.toLowerCase() as SourceErrorCode
      return { code, message: String(payload ?? ''), retryable: false }
    }
    case 'HttpStatus': {
      const status = typeof payload === 'number' ? payload : Number(payload)
      if (!Number.isFinite(status)) return null
      return { code: 'http_status', message: `HTTP ${status}`, status, retryable: retryableFor('http_status', status) }
    }
    case 'Upstream': {
      if (!Array.isArray(payload) || payload.length < 2) return null
      const upstreamCode = Number(payload[0])
      if (!Number.isFinite(upstreamCode)) return null
      return { code: 'upstream', message: String(payload[1] ?? ''), upstreamCode, retryable: true }
    }
    default:
      return null
  }
}
