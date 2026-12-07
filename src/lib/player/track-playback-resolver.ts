import { biliCall } from './bilibili-transport.ts'
import { resolveBoundSource } from './cross-source.ts'
import { getPlayableUrls, getOriginalPlayableUrls } from './url-resolver.ts'
import { resolveLxPlayback } from './lx-playback.ts'
import { runWebLxSource } from './lx-web-runtime.ts'
import { isSelectedLxSourceCurrent, loadLxSources, type LxSourceConfig } from './lx-sources.ts'
import { LX_TRACK_MISMATCH } from './lx-track-match.ts'
import { isTauriRuntime } from '../utils/runtime.ts'
import { getBooleanSetting } from '../utils/settings.ts'
import { debugLog } from '../utils/error.ts'
import { toast } from '../stores/toast.svelte.js'
import type { CompactTrack } from './queue.ts'
import type { SongId } from '../types/music.ts'

/** 等价于 err?.message || fallback，但 catch 变量是 unknown，需要收窄 */
export function errorMessage(err: unknown, fallback: string): string {
  if (err && typeof err === 'object' && 'message' in err) {
    const message = (err as { message: unknown }).message
    if (typeof message === 'string' && message) return message
  }
  return fallback
}

let lxConfigWarningShown = false

function getWebLxConfig(): LxSourceConfig | null {
  if (typeof window === 'undefined' || isTauriRuntime() || !getBooleanSetting('lx_sources_enabled', 'false')) return null
  try {
    const config = loadLxSources()
    lxConfigWarningShown = false
    return config
  } catch (error) {
    debugLog('player', 'lx-config-unavailable', { message: errorMessage(error, '音源配置读取失败') })
    if (!lxConfigWarningShown) {
      toast.warning('音源配置读取失败，新请求将使用默认播放链')
      lxConfigWarningShown = true
    }
    return null
  }
}

export function usesWebLxSource(): boolean {
  return !!getWebLxConfig()?.selectedId
}

export function isLxOrOriginalLevel(level: string): boolean {
  return level.startsWith('manual:') || level.startsWith('lx:') || level.startsWith('lx-original:') || level.startsWith('cross:') || level === 'bilibili'
}

export async function getTrackPlayableUrls(
  track: CompactTrack | null, id: SongId, level: string, cache: Map<SongId, string[]>, requestId: number,
  authOpts: Parameters<typeof getPlayableUrls>[4], signal: AbortSignal, forceRefresh = false, useBinding = true,
): ReturnType<typeof getPlayableUrls> {
  if (useBinding) { const bound = await resolveBoundSource(track, authOpts, signal); if (bound) return bound }
  if (track?.source === 'bilibili') {
    const result = await biliCall<{ url: string }>('bili_resolve', { bvid: String(track.id) })
    signal.throwIfAborted()
    const url = new URL(result.url, window.location.origin)
    // 浏览器开发走本地辅助服务的同源流；桌面端走 Rust 的 biliaudio 协议（它补 Referer 转发 CDN）
    const viaPreview = url.origin === window.location.origin && url.pathname.startsWith('/__bili_preview/stream/')
    const viaDesktop = url.pathname.startsWith('/audio/') && (url.protocol === 'biliaudio:' || url.hostname === 'biliaudio.localhost')
    if (!viaPreview && !viaDesktop) throw new Error('B 站播放地址无效')
    return { urls: [url.href], firstUrlLevel: 'bilibili', isTrial: false }
  }
  const initial = track ? getWebLxConfig() : null
  if (track && initial?.selectedId) {
    const selected = initial.sources.find(source => source.id === initial.selectedId && source.enabled)
    const sourceIsCurrent = () => !!selected && getBooleanSetting('lx_sources_enabled', 'false') && isSelectedLxSourceCurrent(selected)
    try {
      const result = await resolveLxPlayback({
        id: track.id, providerId: 'netease', sourceId: track.id, name: track.name,
        artists: track.ar, album: { id: track.al.id ?? '', name: track.al.name },
        durationMs: track.dt, coverUrl: track.picUrl, ar: track.ar.map(artist => ({ ...artist })), al: { ...track.al },
        dt: track.dt, picUrl: track.picUrl,
      }, level, runWebLxSource, { signal, config: initial })
      if (result) return { urls: [result.url], firstUrlLevel: `lx:${result.quality}`, isTrial: false }
    } catch (error) {
      if (signal.aborted) throw new DOMException('播放解析已取消', 'AbortError')
      if (!sourceIsCurrent()) throw new Error('音源已更改，请重新播放')
      if (error && typeof error === 'object' && 'name' in error && error.name === 'AbortError') throw error
      const original = await getOriginalPlayableUrls(id, level, authOpts, signal)
      if (signal.aborted) throw new DOMException('播放解析已取消', 'AbortError')
      if (!sourceIsCurrent()) throw new Error('音源已更改，请重新播放')
      if (original) return { ...original, firstUrlLevel: `lx-original:${original.firstUrlLevel}` }
      if (errorMessage(error, '') === LX_TRACK_MISMATCH) throw new Error('音源未找到原曲，网易云也未返回可播放地址')
      throw new Error(`${errorMessage(error, '音源解析失败')}；网易云也未返回可播放地址`)
    }
  }
  return getPlayableUrls(id, level, cache, requestId, authOpts, signal, forceRefresh)
}

