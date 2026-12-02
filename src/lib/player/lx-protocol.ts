export const LX_SOURCES = ['wy', 'kw', 'kg', 'tx', 'mg', 'local'] as const
export const LX_QUALITIES = ['128k', '320k', 'flac', 'flac24bit'] as const

export type LxSource = typeof LX_SOURCES[number]
export type LxQuality = typeof LX_QUALITIES[number]
export type LxAction = 'musicUrl' | 'lyric' | 'pic'

export interface LxScriptInfo {
  name: string
  description: string
  version: string
  author: string
  homepage: string
}

export interface LxSourceDeclaration {
  name: string
  type: 'music'
  actions: LxAction[]
  qualitys: LxQuality[]
}

export type LxDeclarations = Partial<Record<LxSource, LxSourceDeclaration>>

export function parseLxScriptInfo(script: string): LxScriptInfo {
  const header = /^\uFEFF?\s*\/\*([\s\S]*?)\*\//.exec(script)?.[1]
  if (!header) throw new Error('音源脚本缺少开头的元数据注释')
  const fields: Record<string, string> = Object.create(null)
  for (const line of header.split(/\r?\n/)) {
    const match = /^\s*\*?\s*@([a-z]+)(?:\s+(.*?))?\s*$/i.exec(line)
    if (match && ['name', 'description', 'version', 'author', 'homepage'].includes(match[1]!)) {
      fields[match[1]!] = (match[2] || '').trim()
    }
  }
  if (!fields.name || fields.name.length > 256) throw new Error('音源名称缺失或过长')
  return {
    name: fields.name,
    description: fields.description || '',
    version: fields.version || '',
    author: fields.author || '',
    homepage: fields.homepage || '',
  }
}

export function parseLxDeclarations(value: unknown): LxDeclarations {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('音源初始化信息无效')
  const message = value as Record<string, unknown>
  if (message.status === false) throw new Error('音源初始化失败')
  if (!message.sources || typeof message.sources !== 'object' || Array.isArray(message.sources)) {
    throw new Error('音源未声明支持的平台')
  }

  const sources = message.sources as Record<string, unknown>
  const result: LxDeclarations = {}
  for (const source of LX_SOURCES) {
    if (!Object.hasOwn(sources, source)) continue
    const input = sources[source]
    if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error(`音源平台 ${source} 声明无效`)
    const entry = input as Record<string, unknown>
    if (entry.type !== 'music' || !Array.isArray(entry.actions) || !Array.isArray(entry.qualitys)) {
      throw new Error(`音源平台 ${source} 声明无效`)
    }
    const allowedActions: readonly string[] = source === 'local' ? ['musicUrl', 'lyric', 'pic'] : ['musicUrl']
    const rawActions = entry.actions
    const rawQualitys = entry.qualitys
    const actions = allowedActions.filter(action => rawActions.includes(action)) as LxAction[]
    if (!actions.length || (source !== 'local' && !actions.includes('musicUrl'))) {
      throw new Error(`音源平台 ${source} 的操作无效`)
    }
    const qualitys = LX_QUALITIES.filter(quality => rawQualitys.includes(quality))
    if (source !== 'local' && qualitys.length === 0) {
      throw new Error(`音源平台 ${source} 的音质声明无效`)
    }
    if (entry.name !== undefined && (typeof entry.name !== 'string' || entry.name.length > 256)) {
      throw new Error(`音源平台 ${source} 的名称无效`)
    }
    result[source] = {
      name: typeof entry.name === 'string' ? entry.name : '',
      type: 'music',
      actions,
      qualitys: source === 'local' ? [] : qualitys,
    }
  }
  if (!Object.keys(result).length) throw new Error('音源未声明受支持的平台')
  return result
}
