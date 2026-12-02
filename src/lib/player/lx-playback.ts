import type { Song } from '../types/music.ts'
import { adaptNeteaseMusicInfo, type LxNeteaseMusicInfo } from './lx-music-info.ts'
import type { LxQuality } from './lx-protocol.ts'
import { isSelectedLxSourceCurrent, loadLxSources, type LxSourceConfig, type LxSourceRecord } from './lx-sources.ts'
import { validateLxNetworkUrl } from './lx-web-runtime.ts'

export interface LxMusicUrlRequest {
  source: 'wy'
  action: 'musicUrl'
  info: { type: LxQuality; musicInfo: LxNeteaseMusicInfo }
}

export type LxPlaybackRunner = (source: LxSourceRecord, request: LxMusicUrlRequest, signal: AbortSignal) => Promise<string>

function qualityFor(level: string): LxQuality {
  switch (level) {
    case 'standard':
    case 'higher': return '128k'
    case 'exhigh': return '320k'
    case 'lossless': return 'flac'
    default: throw new Error('当前音质无法转换为 LX 音质')
  }
}

export async function resolveLxPlayback(
  song: Song,
  level: string,
  run: LxPlaybackRunner,
  options: { signal?: AbortSignal; timeoutMs?: number; config?: LxSourceConfig } = {},
): Promise<{ url: string; quality: LxQuality; sourceName: string } | null> {
  const config = options.config ?? loadLxSources()
  if (!config.selectedId) return null
  const source = config.sources.find(item => item.id === config.selectedId && item.enabled)
  if (!source) throw new Error('当前音源不可用')
  const declaration = source.declarations.wy
  if (!declaration?.actions.includes('musicUrl')) throw new Error('当前音源不支持网易云音乐')
  const quality = qualityFor(level)
  if (!declaration.qualitys.includes(quality)) throw new Error(`当前音源不支持 ${quality} 音质`)
  const { musicInfo } = adaptNeteaseMusicInfo(song)
  const signal = options.signal
  if (signal?.aborted) throw new DOMException('播放解析已取消', 'AbortError')
  const controller = new AbortController()
  const timeoutMs = Math.min(30000, Math.max(100, options.timeoutMs ?? 10000))
  let timer: ReturnType<typeof setTimeout> | undefined
  let onAbort: (() => void) | undefined
  try {
    const interruption = new Promise<never>((_, reject) => {
      timer = setTimeout(() => {
        controller.abort()
        reject(new Error('音源解析超时'))
      }, timeoutMs)
      onAbort = () => {
        controller.abort()
        reject(new DOMException('播放解析已取消', 'AbortError'))
      }
      signal?.addEventListener('abort', onAbort, { once: true })
      if (signal?.aborted) onAbort()
    })
    const request: LxMusicUrlRequest = { source: 'wy', action: 'musicUrl', info: { type: quality, musicInfo } }
    const raw = await Promise.race([Promise.resolve().then(() => {
      if (controller.signal.aborted) throw new DOMException('播放解析已取消', 'AbortError')
      return run(source, request, controller.signal)
    }), interruption])
    if (signal?.aborted || controller.signal.aborted) throw new DOMException('播放解析已取消', 'AbortError')
    if (!isSelectedLxSourceCurrent(source)) {
      throw new Error('音源已更改，播放解析结果已丢弃')
    }
    if (typeof raw !== 'string' || raw.length > 2048) throw new Error('音源返回的播放地址无效')
    let url: URL
    try { url = validateLxNetworkUrl(raw) } catch { throw new Error('音源返回的播放地址无效') }
    return { url: url.toString(), quality, sourceName: source.info.name }
  } finally {
    if (timer !== undefined) clearTimeout(timer)
    if (onAbort) signal?.removeEventListener('abort', onAbort)
  }
}
