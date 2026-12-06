import { parseLxDeclarations, parseLxScriptInfo, type LxDeclarations, type LxScriptInfo } from './lx-protocol.ts'

export const LX_SOURCE_STORAGE_KEY = 'lx_sources_v1'
const MAX_SCRIPT_BYTES = 1024 * 1024
const MAX_SOURCES = 10

export interface LxSourceRecord {
  id: string
  url: string
  script: string
  info: LxScriptInfo
  declarations: LxDeclarations
  enabled: boolean
  allowedHosts: string[]
}

export interface LxSourceConfig {
  sources: LxSourceRecord[]
  selectedId: string | null
}

function store(): Storage {
  try {
    if (typeof localStorage !== 'undefined') return localStorage
  } catch { /* local storage access can be denied */ }
  throw new Error('无法访问音源存储')
}

function normalizeUrl(raw: string): string {
  let url: URL
  try { url = new URL(raw) } catch { throw new Error('音源地址无效') }
  if (url.protocol !== 'https:' || url.username || url.password) throw new Error('音源地址必须是无凭据的 HTTPS 地址')
  url.hash = ''
  return url.toString()
}

function validateRecord(value: unknown): LxSourceRecord {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('音源配置无效')
  const record = value as Record<string, unknown>
  if (typeof record.id !== 'string' || !/^[a-z0-9-]{1,64}$/.test(record.id) ||
      typeof record.url !== 'string' || typeof record.script !== 'string' || typeof record.enabled !== 'boolean') {
    throw new Error('音源配置无效')
  }
  if (new TextEncoder().encode(record.script).length > MAX_SCRIPT_BYTES) throw new Error('音源脚本超过大小限制')
  if (record.allowedHosts !== undefined && (!Array.isArray(record.allowedHosts) || record.allowedHosts.length > 20 ||
      record.allowedHosts.some(host => typeof host !== 'string' || host.length > 253))) throw new Error('音源域名配置无效')
  return {
    id: record.id,
    url: normalizeUrl(record.url),
    script: record.script,
    info: parseLxScriptInfo(record.script),
    declarations: parseLxDeclarations({ sources: record.declarations }),
    enabled: record.enabled,
    allowedHosts: Array.isArray(record.allowedHosts) ? [...record.allowedHosts] as string[] : [],
  }
}

export function loadLxSources(): LxSourceConfig {
  const raw = store().getItem(LX_SOURCE_STORAGE_KEY)
  if (!raw) return { sources: [], selectedId: null }
  let parsed: unknown
  try { parsed = JSON.parse(raw) } catch { throw new Error('音源配置无法解析') }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error('音源配置无效')
  const config = parsed as Record<string, unknown>
  if (!Array.isArray(config.sources) || config.sources.length > MAX_SOURCES ||
      (config.selectedId !== null && typeof config.selectedId !== 'string')) throw new Error('音源配置无效')
  const sources = config.sources.map(validateRecord)
  if (new Set(sources.map(source => source.id)).size !== sources.length ||
      (config.selectedId !== null && !sources.some(source => source.id === config.selectedId && source.enabled))) {
    throw new Error('音源配置无效')
  }
  return { sources, selectedId: config.selectedId as string | null }
}

export function isSelectedLxSourceCurrent(source: LxSourceRecord): boolean {
  // 异步解析期间音源可能被停用或更新，旧结果不能继续用于播放。
  const config = loadLxSources()
  return config.selectedId === source.id && config.sources.some(item => item.id === source.id && item.enabled &&
    item.script === source.script && item.url === source.url && item.allowedHosts.length === source.allowedHosts.length &&
    item.allowedHosts.every((host, index) => host === source.allowedHosts[index]))
}

function save(config: LxSourceConfig): LxSourceConfig {
  try { store().setItem(LX_SOURCE_STORAGE_KEY, JSON.stringify(config)) }
  catch { throw new Error('音源配置保存失败，原配置未更新') }
  return config
}

export function saveLxSource(input: { id: string; url: string; script: string; initialization: unknown; allowedHosts?: string[]; activate?: boolean }): LxSourceConfig {
  const config = loadLxSources()
  const old = config.sources.find(source => source.id === input.id)
  const record = validateRecord({
    ...input,
    declarations: parseLxDeclarations(input.initialization),
    enabled: input.activate || old?.enabled || false,
  })
  if (!old && config.sources.length >= MAX_SOURCES) throw new Error('音源数量已达上限')
  const sources = old ? config.sources.map(source => source.id === old.id ? record : source) : [...config.sources, record]
  return save({ sources, selectedId: input.activate ? record.id : config.selectedId })
}

export function setLxSourceEnabled(id: string, enabled: boolean): LxSourceConfig {
  const config = loadLxSources()
  if (!config.sources.some(source => source.id === id)) throw new Error('音源不存在')
  return save({
    sources: config.sources.map(source => source.id === id ? { ...source, enabled } : source),
    selectedId: !enabled && config.selectedId === id ? null : config.selectedId,
  })
}

export function selectLxSource(id: string | null): LxSourceConfig {
  const config = loadLxSources()
  if (id !== null && !config.sources.some(source => source.id === id && source.enabled)) throw new Error('音源不存在或未启用')
  return save({ ...config, selectedId: id })
}

export function setLxSourceHosts(id: string, allowedHosts: string[]): LxSourceConfig {
  const config = loadLxSources()
  if (!config.sources.some(source => source.id === id)) throw new Error('音源不存在')
  return save({ ...config, sources: config.sources.map(source => source.id === id ? validateRecord({ ...source, allowedHosts }) : source) })
}

export function removeLxSource(id: string): LxSourceConfig {
  const config = loadLxSources()
  if (!config.sources.some(source => source.id === id)) throw new Error('音源不存在')
  return save({ sources: config.sources.filter(source => source.id !== id), selectedId: config.selectedId === id ? null : config.selectedId })
}
