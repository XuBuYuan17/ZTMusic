/**
 * 音源解析器（Source Resolver）
 *
 * 职责：
 * - 统一音源调度和失败回退
 * - 管理音源优先级
 * - 匹配和缓存跨平台音源
 * - 请求合并（避免重复匹配）
 *
 * 使用：
 *   const resolver = new SourceResolver()
 *   const result = await resolver.resolvePlayableSource(song, quality)
 */

import { matchSong, getMatchStrategy, type MatchCandidate, type MatchResult } from '../music/matcher.ts'
import { musicService, musicProviders } from '../music/service.ts'
import { getSourceMappings, getSourceMappingByProvider, saveSourceMapping } from '../db/mappings.ts'
import { debugLog } from '../utils/logging.ts'
import { getSetting, setSetting } from '../utils/settings.ts'
import type { Song, SongId, PlayStream } from '../types/music.ts'

export interface PlayableSourceResult {
  success: boolean
  url?: string
  level?: string
  loudnessAttenuationDb?: number
  providerId?: string
  sourceId?: SongId
  matchScore?: number
  versionTag?: string
  error?: string
}

interface PendingRequest {
  promise: Promise<PlayableSourceResult>
  signal: AbortController
}

/**
 * 音源设置
 */
export interface SourceSettings {
  /** 启用的音源列表（按优先级排序） */
  enabledProviders: string[]
  /** 智能音源选择（自动失败回退） */
  autoFallback: boolean
  /** 下一首预解析 */
  prefetchNext: boolean
}

const DEFAULT_SOURCE_SETTINGS: SourceSettings = {
  enabledProviders: ['netease'], // 默认只启用网易云
  autoFallback: true,
  prefetchNext: true,
}

export class SourceResolver {
  private pendingRequests = new Map<SongId, PendingRequest>()

  /**
   * 获取音源设置
   */
  getSettings(): SourceSettings {
    const stored = getSetting('source_settings')
    if (stored) {
      try {
        return { ...DEFAULT_SOURCE_SETTINGS, ...JSON.parse(stored) }
      } catch {
        return DEFAULT_SOURCE_SETTINGS
      }
    }
    return DEFAULT_SOURCE_SETTINGS
  }

  /**
   * 保存音源设置
   */
  saveSettings(settings: Partial<SourceSettings>): void {
    const current = this.getSettings()
    const updated = { ...current, ...settings }
    setSetting('source_settings', JSON.stringify(updated))
  }

  /**
   * 检查 Provider 是否启用
   */
  private isProviderEnabled(providerId: string): boolean {
    const settings = this.getSettings()
    return settings.enabledProviders.includes(providerId)
  }

  /**
   * 获取启用的 Provider 列表（按优先级排序）
   */
  private getEnabledProviders(): string[] {
    const settings = this.getSettings()
    const available = musicProviders.list().map(p => p.id)
    return settings.enabledProviders.filter(id => available.includes(id))
  }

  /**
   * 尝试从指定 Provider 获取音源
   */
  private async tryProvider(
    providerId: string,
    sourceId: SongId,
    quality: string,
    signal?: AbortSignal
  ): Promise<PlayableSourceResult> {
    if (signal?.aborted) {
      return { success: false, error: 'Aborted' }
    }

    try {
      // 切换到目标 Provider
      const previousProvider = musicProviders.getActive().id
      if (previousProvider !== providerId) {
        musicProviders.setActive(providerId)
      }

      // 获取流
      const stream = await musicService.getStream(sourceId, { level: quality, signal })

      // 恢复原 Provider
      if (previousProvider !== providerId) {
        musicProviders.setActive(previousProvider)
      }

      if (!stream?.url) {
        return { success: false, error: 'No URL returned' }
      }

      return {
        success: true,
        url: stream.url,
        level: stream.level,
        loudnessAttenuationDb: stream.loudnessAttenuationDb,
        providerId,
        sourceId,
      }
    } catch (error) {
      debugLog('source-resolver', 'provider failed', {
        providerId,
        sourceId,
        error: error instanceof Error ? error.message : String(error),
      })
      return {
        success: false,
        error: error instanceof Error ? error.message : 'Unknown error',
      }
    }
  }

  /**
   * 匹配并解析音源
   */
  private async matchAndResolve(
    song: Song,
    targetProviderId: string,
    quality: string,
    signal?: AbortSignal
  ): Promise<PlayableSourceResult> {
    if (signal?.aborted) {
      return { success: false, error: 'Aborted' }
    }

    debugLog('source-resolver', 'matching song', {
      songId: song.id,
      songName: song.name,
      targetProvider: targetProviderId,
    })

    try {
      // 1. 搜索候选
      const previousProvider = musicProviders.getActive().id
      if (previousProvider !== targetProviderId) {
        musicProviders.setActive(targetProviderId)
      }

      const searchQuery = `${song.name} ${song.artists[0]?.name || ''}`
      const searchResult = await musicService.search(searchQuery, { songLimit: 10 })

      if (previousProvider !== targetProviderId) {
        musicProviders.setActive(previousProvider)
      }

      if (signal?.aborted) {
        return { success: false, error: 'Aborted' }
      }

      // 2. 匹配评分
      const candidates: MatchCandidate[] = searchResult.songs.map(s => ({
        providerId: targetProviderId,
        sourceId: s.sourceId,
        title: s.name,
        artist: s.artists[0]?.name || '',
        durationMs: s.durationMs,
      }))

      const matches = matchSong(
        {
          name: song.name,
          artists: song.artists,
          durationMs: song.durationMs,
        },
        candidates
      )

      if (matches.length === 0) {
        return { success: false, error: 'No matches found' }
      }

      // 3. 尝试得分最高的候选（按策略筛选）
      for (const match of matches) {
        if (signal?.aborted) {
          return { success: false, error: 'Aborted' }
        }

        const strategy = getMatchStrategy(match.score)

        // 只自动尝试高置信度和中等置信度的候选
        // 低置信度需要用户手动确认（由 UI 处理）
        if (strategy === 'low' || strategy === 'reject') {
          continue
        }

        const result = await this.tryProvider(
          targetProviderId,
          match.candidate.sourceId,
          quality,
          signal
        )

        if (result.success) {
          // 保存映射
          await saveSourceMapping(song.id as number, {
            providerId: targetProviderId,
            sourceId: String(match.candidate.sourceId),
            matchScore: match.score,
            matchMethod: 'auto',
            metadata: {
              title: match.candidate.title,
              artist: match.candidate.artist,
              durationMs: match.candidate.durationMs,
              versionTag: match.versionTag,
            },
          })

          return {
            ...result,
            matchScore: match.score,
            versionTag: match.versionTag,
          }
        }
      }

      return { success: false, error: 'All candidates failed' }
    } catch (error) {
      debugLog('source-resolver', 'match and resolve failed', {
        songId: song.id,
        error: error instanceof Error ? error.message : String(error),
      })
      return {
        success: false,
        error: error instanceof Error ? error.message : 'Match failed',
      }
    }
  }

  /**
   * 解析可播放音源（核心入口）
   */
  async resolvePlayableSource(
    song: Song,
    quality: string,
    options: {
      signal?: AbortSignal
      preferredProviderId?: string
    } = {}
  ): Promise<PlayableSourceResult> {
    const { signal, preferredProviderId } = options

    // 检查是否已有进行中的请求（请求合并）
    const existing = this.pendingRequests.get(song.id)
    if (existing) {
      debugLog('source-resolver', 'reusing pending request', { songId: song.id })
      return existing.promise
    }

    // 创建新的请求
    const abortController = new AbortController()
    const mergedSignal = signal
      ? (() => {
          const merged = new AbortController()
          signal.addEventListener('abort', () => merged.abort(signal.reason))
          abortController.signal.addEventListener('abort', () => merged.abort(abortController.signal.reason))
          return merged.signal
        })()
      : abortController.signal

    const promise = this._resolvePlayableSource(song, quality, preferredProviderId, mergedSignal)

    this.pendingRequests.set(song.id, { promise, signal: abortController })

    promise.finally(() => {
      this.pendingRequests.delete(song.id)
    })

    return promise
  }

  /**
   * 实际的解析逻辑
   */
  private async _resolvePlayableSource(
    song: Song,
    quality: string,
    preferredProviderId: string | undefined,
    signal: AbortSignal
  ): Promise<PlayableSourceResult> {
    // 1. 如果指定了首选 Provider，先尝试
    if (preferredProviderId && this.isProviderEnabled(preferredProviderId)) {
      debugLog('source-resolver', 'trying preferred provider', {
        songId: song.id,
        providerId: preferredProviderId,
      })

      // 如果是本平台，直接获取
      if (preferredProviderId === song.providerId) {
        const result = await this.tryProvider(preferredProviderId, song.sourceId, quality, signal)
        if (result.success) return result
      } else {
        // 跨平台，先查缓存
        const cached = await getSourceMappingByProvider(song.id as number, preferredProviderId)
        if (cached) {
          const result = await this.tryProvider(preferredProviderId, cached.sourceId, quality, signal)
          if (result.success) {
            return {
              ...result,
              matchScore: cached.matchScore,
              versionTag: cached.metadata.versionTag,
            }
          }
        }

        // 缓存失效或不存在，重新匹配
        const result = await this.matchAndResolve(song, preferredProviderId, quality, signal)
        if (result.success) return result
      }
    }

    // 2. 查询已验证的音源映射缓存
    const mappings = await getSourceMappings(song.id as number)
    for (const mapping of mappings) {
      if (!this.isProviderEnabled(mapping.providerId)) continue
      if (signal.aborted) break

      const result = await this.tryProvider(mapping.providerId, mapping.sourceId, quality, signal)
      if (result.success) {
        return {
          ...result,
          matchScore: mapping.matchScore,
          versionTag: mapping.metadata.versionTag,
        }
      }
    }

    // 3. 按优先级尝试启用的 Provider
    const providers = this.getEnabledProviders()
    for (const providerId of providers) {
      if (signal.aborted) break

      // 如果是本平台，直接获取
      if (providerId === song.providerId) {
        const result = await this.tryProvider(providerId, song.sourceId, quality, signal)
        if (result.success) return result
      } else {
        // 跨平台匹配
        const result = await this.matchAndResolve(song, providerId, quality, signal)
        if (result.success) return result
      }
    }

    // 4. 所有音源均失败
    return {
      success: false,
      error: 'No playable source available',
    }
  }

  /**
   * 取消指定歌曲的解析请求
   */
  cancelResolve(songId: SongId): void {
    const pending = this.pendingRequests.get(songId)
    if (pending) {
      pending.signal.abort('Cancelled by user')
      this.pendingRequests.delete(songId)
    }
  }

  /**
   * 取消所有进行中的请求
   */
  cancelAll(): void {
    for (const [songId, pending] of this.pendingRequests) {
      pending.signal.abort('Cancelled all')
    }
    this.pendingRequests.clear()
  }
}

// 单例实例
export const sourceResolver = new SourceResolver()
