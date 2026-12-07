/**
 * PlayerState — 播放器核心状态管理
 *
 * 职责：整合各子模块（engine、queue、url-resolver、prefetch、history、native-media），
 * 提供统一的播放控制 API。
 *
 * 用法：
 *   import { player } from './player.svelte.ts'
 *   player.playTrack(track, 0)
 *   player.next()
 *   player.pause()
 */

import { engine } from '../player/engine.ts'
import { playbackDiagnostics } from '../player/playback-diagnostics.ts'
import { biliCall } from '../player/bilibili-transport.ts'
import { resolveBoundSource, resolveCrossSource } from '../player/cross-source.ts'
import { isCrossSourceFor } from '../player/track-source-binding.ts'
import { resolveWithSourcePlugins } from '../player/source-plugins.ts'
import { setStorage } from '../utils/storage.ts'
import { normalizeImageUrl, coverUrl } from '../utils/image.ts'
import { getPlayableUrls, getOriginalPlayableUrls, fillFallbackUrls, invalidatePlayableUrl } from '../player/url-resolver.ts'
import { resolveLxPlayback } from '../player/lx-playback.ts'
import { runWebLxSource } from '../player/lx-web-runtime.ts'
import { isSelectedLxSourceCurrent, loadLxSources, type LxSourceConfig } from '../player/lx-sources.ts'
import { LX_TRACK_MISMATCH } from '../player/lx-track-match.ts'
import { isTauriRuntime } from '../utils/runtime.ts'
import { getTrialPlaybackMessage } from '../player/trial-message.ts'
import {
  compactTrack,
  compactQueue,
  appendQueueState,
  createShuffleState,
  restoreShuffleState,
  replaceQueueState,
  resolveQueueSelection,
  moveQueueItemState,
  removeQueueItemState,
  getNextIndex,
  getPrevIndex,
  commitNextIndex,
  commitPrevIndex,
} from '../player/queue.ts'
import type { CompactTrack, CompactTrackInput, QueueState } from '../player/queue.ts'
import { dbHistory } from '../db/history.ts'
import { beginListening, initializeListening, installListeningRecorder, observeListening } from '../services/listening-recorder.ts'
import { initNativeMedia, syncNativeMedia, destroyNativeMedia, shouldUseWebMediaSession } from '../player/native-media.ts'
import { createPrefetchManager } from '../player/prefetch.ts'
import { readPersistedSession, writePersistedNowPlaying, writePersistedQueue, writePersistedSession, writePersistedShuffle, writePersistedTime } from '../player/persisted-state.ts'
import { PLAYBACK, QUALITY_ORDER, ERROR_MESSAGES, STORAGE_KEYS } from '../utils/constants.ts'
import { ERROR_KIND, createErrorSnapshot, debugLog, swallowError } from '../utils/error.ts'
import { getBooleanSetting, getSetting, setSetting } from '../utils/settings.ts'
import { createFallbackController } from '../player/fallback.ts'
import { abortAllRequests } from '../utils/request.ts'
import { toast } from './toast.svelte.js'
import { getLocalPlayableUrl } from '../local-music/storage.ts'
import { getWebDavPlayableUrl, subscribeWebDavDownloadProgress } from '../local-music/webdav.ts'
import type { SongId } from '../types/music.ts'
import type { PlayMode, QualityLevel, PlayerEngineState } from '../types/player.ts'
import type { AndroidPlaybackState } from '../player/android-state.ts'

/** App.svelte 注入的登录态提供者（解耦 player 对 auth store 的直接依赖） */
interface PlayerAuthProvider {
  isLoggedIn(): boolean
  getVipInfo(): unknown
  isVip(): boolean
  checkLoginStatus(): boolean | Promise<boolean>
}

/** 等价于 err?.message || fallback，但 catch 变量是 unknown，需要收窄 */
function errorMessage(err: unknown, fallback: string): string {
  if (err && typeof err === 'object' && 'message' in err) {
    const message = (err as { message: unknown }).message
    if (typeof message === 'string' && message) return message
  }
  return fallback
}

type TimerHandle = ReturnType<typeof setTimeout>
type ProgressFrame = number | TimerHandle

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

function usesWebLxSource(): boolean {
  return !!getWebLxConfig()?.selectedId
}

function isLxOrOriginalLevel(level: string): boolean {
  return level.startsWith('manual:') || level.startsWith('lx:') || level.startsWith('lx-original:') || level.startsWith('cross:') || level === 'bilibili'
}

async function getTrackPlayableUrls(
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

class PlayerState {
  private _stopListening: (() => void) | undefined
  // ===== 当前歌曲 =====
  id = $state<SongId>(0)
  title = $state('')
  artist = $state('')
  cover = $state('')
  duration = $state(0)
  currentTrack = $state<CompactTrack | null>(null)

  // ===== 播放状态 =====
  playing = $state(false)
  loading = $state(false)
  currentTime = $state(0)
  error = $state('')
  /** WebDAV 音频下载进度（用于底部播放条小提示）；percent 为 -1 表示总大小未知 */
  webdavDownloading = $state<{ name: string; percent: number } | null>(null)

  // ===== 设置 =====
  volume = $state(0.8)
  mode = $state<PlayMode>('list')
  preferredLevel = $state<QualityLevel>('standard')
  manualAudioSource = $state('auto')
  audioSourceNotice = $state('')
  /** Feedback belongs to explicit controls, never asynchronous native state hydration. */
  hudRequest = $state<{ kind: 'volume'; volume: number } | { kind: 'mode'; mode: PlayMode } | null>(null)

  // ===== 队列 =====
  queue = $state<CompactTrack[]>([])
  queueIndex = $state(-1)
  /** 用户队列修改的版本；原生状态回传不递增，推荐补歌据此识别普通点播。 */
  queueRevision = $state(0)

  // ===== 内部状态（非响应式） =====
  /** 恢复播放时是否需要 seek */
  _restoreSeeking = false
  /** 加载后是否自动播放 */
  _shouldAutoPlay = false
  /** 保存进度的定时器 */
  _saveTimer: TimerHandle | null = null
  /** 进度 UI 合帧更新 */
  _timeUpdateFrame: ProgressFrame | null = null
  _pendingCurrentTime = 0
  _lastCurrentTimeCommit = 0
  _lastTimedNativeSyncAt = 0
  _lastTimedWebSyncAt = 0
  _lastWebMediaPosition = 0
  /** loading 超时保护 */
  _loadingTimer: TimerHandle | null = null
  /** 播放请求 ID（用于竞态控制） */
  _playRequestId = 0
  private _diagnosticNativeTarget: { request: number; id: SongId; source: CompactTrack['source']; accepted: boolean } | null = null
  /** 首条 URL 的音质等级 */
  _firstUrlLevel = ''
  /** 自动切歌锁 */
  _advanceLock = false
  /** 自动切歌定时器引用 —— destroy 时清理 */
  _advanceTimer: TimerHandle | null = null
  /** 媒体会话是否已初始化 */
  _mediaSessionInited = false
  /** fallback URL 遍历控制器 */
  _fallback = createFallbackController([])
  /** 等待 fillFallback 完成 */
  _waitingForFill = false
  /** 预取管理器 */
  _prefetchManager = createPrefetchManager()
  /** 预取缓存 Map<id, url[]> */
  _prefetchCache: Map<SongId, string[]> = this._prefetchManager.cache
  /** auth 提供者（依赖注入，用于解耦） */
  _authProvider: PlayerAuthProvider = {
    isLoggedIn: () => false,
    getVipInfo: () => null,
    isVip: () => false,
    checkLoginStatus: () => Promise.resolve(true),
  }
  /** 当前播放请求的中止控制器 */
  _abortController = new AbortController()
  /** WebDAV 下载进度订阅的清理函数 */
  _unsubscribeWebDavProgress: (() => void) | null = null
  /** 洗牌状态：保存当前队列的 Fisher-Yates 顺序 */
  shuffleState = createShuffleState()

  constructor() {
    // 从 localStorage 恢复初始状态
    this._restoreInitialState()

    // 订阅 WebDAV 下载进度，供底部播放条显示小提示
    this._unsubscribeWebDavProgress = subscribeWebDavDownloadProgress((progress) => {
      if (!progress) {
        this.webdavDownloading = null
        return
      }
      const percent = progress.total > 0
        ? Math.min(100, Math.round((progress.downloaded / progress.total) * 100))
        : -1
      this.webdavDownloading = { name: progress.name, percent }
    })

    // 设置 engine 事件监听
    this._setupEngineListeners()

    // 初始化原生媒体会话
    initNativeMedia({
      getMetadata: () => ({
        title: this.title,
        artist: this.artist,
        cover: this.cover,
        duration: this.duration > 0 ? this.duration : 0,
      }),
      getPlaybackState: () => ({
        playing: this.playing,
        position: this.currentTime,
        duration: this.duration > 0 ? this.duration : 0,
      }),
      onMediaButton: (action: string) => this._handleMediaButton(action),
    })

    // 初始化媒体会话（桌面 Web Media Session API）
    this._initMediaSession()
  }

  /** 设置 auth 提供者（依赖注入）—— 在 App 初始化时调用一次 */
  setAuthProvider(provider: Partial<PlayerAuthProvider>) {
    this._authProvider = { ...this._authProvider, ...provider }
  }

  // ==========================================
  // 内部方法
  // ==========================================

  _restoreInitialState(): void {
    // Android 的权威队列来自 Media3，这里只读「上次播到哪」，不解析第二条大队列
    const saved = readPersistedSession({ includeQueue: !engine.native })
    this.id = saved?.trackId ?? 0
    this.title = saved?.title ?? ''
    this.artist = saved?.artist ?? ''
    this.cover = saved?.cover ?? ''
    this.duration = saved?.duration ?? 0
    this.currentTime = saved?.time ?? 0
    this.volume = parseFloat(getSetting(STORAGE_KEYS.VOLUME, '0.8'))
    this.mode = getSetting(STORAGE_KEYS.MODE, 'list') as PlayMode
    this.preferredLevel = getSetting(STORAGE_KEYS.PREFERRED_QUALITY, 'standard') as QualityLevel
    // Android receives its authoritative queue from Media3 after the local first frame.
    // Do not synchronously parse a second large WebView queue during module construction.
    this.queue = engine.native ? [] : saved?.queue ?? []
    this.queueIndex = engine.native ? -1 : saved?.queueIndex ?? -1
    this.shuffleState = engine.native ? restoreShuffleState(null, 0, -1) : saved?.shuffleState ?? restoreShuffleState(null, this.queue.length, this.queueIndex)

    if (!engine.native) {
      engine.setVolume(this.volume)
      void engine.setLoudnessEnabled?.(getBooleanSetting('loudness_normalization', 'false'))
    }
  }

  _setupEngineListeners(): void {
    engine.onNativeState?.((state: AndroidPlaybackState) => {
      const previousId = this.id
      this.queue = compactQueue(state.tracks)
      this.queueIndex = state.index
      const track = this.queue[state.index] || null
      this.currentTrack = track
      this.id = track?.id || 0
      this.manualAudioSource = state.audioSourceChoice ?? 'auto'; this.audioSourceNotice = state.audioSourceNotice ?? ''
      this.title = track?.name || ''
      this.artist = track?.ar.map(artist => artist.name).join(' / ') || ''
      this.cover = normalizeImageUrl(track?.picUrl || track?.al.picUrl || '')
      this.duration = state.duration / 1000
      this.playing = state.playing
      this.loading = state.loading
      this.volume = state.volume
      this.mode = state.mode
      this._shouldAutoPlay = state.playing
      this._restoreSeeking = false
      this._clearLoadingTimer()
      this._persistState()
      this._observeNativeDiagnostics()
      if (track && track.id !== previousId) void dbHistory.add(track)
    })
    this._stopListening = installListeningRecorder(message => toast.warning(message))
    engine.onListening((signal, state) => observeListening(signal, state, this.currentTrack))
    engine.onPlaying?.(state => {
      if (this._shouldAutoPlay && !state.paused && this._fallback.getUrls().includes(state.src)) {
        playbackDiagnostics.mark(this._playRequestId, 'playing')
      }
    })
    engine.onTimeUpdate((t) => {
      this._scheduleProgressUpdate(t)
    })

    engine.onEnded((state: PlayerEngineState) => {
      this.playing = false
      if (!engine.native) {
        if (this._fallback.getUrls().includes(state.src)) playbackDiagnostics.mark(this._playRequestId, 'ended')
        this._handleEnded(state)
      }
    })

    engine.onLoadStart((state) => {
      if (!engine.native && !this._fallback.getUrls().includes(state.src)) return
      if (!engine.native) playbackDiagnostics.mark(this._playRequestId, 'buffering')
      this.loading = true
      this._startLoadingTimeout()
    })

    engine.onCanPlay((state: PlayerEngineState) => {
      if (!engine.native && (state.readyState < 3 || !this._fallback.getUrls().includes(state.src))) return
      if (!engine.native) playbackDiagnostics.mark(this._playRequestId, 'ready')
      this.loading = false
      this._clearLoadingTimer()
      this.duration = engine.duration
      this.playing = this._shouldAutoPlay && !engine.paused
      // 暂停恢复也会准备成功；只有当前候选已可播放时，才能清除先前的错误。
      if (!engine.native || this._shouldAutoPlay) this._clearError()
      // 恢复播放时 seek
      if (this._restoreSeeking && this.currentTime > 0) {
        const restoreTime = this.currentTime
        engine.seek(restoreTime)
        this._commitProgress(restoreTime, { force: true })
        this._restoreSeeking = false
      } else {
        this._commitProgress(engine.currentTime, { force: true })
      }
      this._syncTimedMedia(this.currentTime, { force: true })
    })

    engine.onError((state) => {
      if (engine.native) this._setPlayerError('EngineError', state, ERROR_MESSAGES.PLAY_FAILED)
      else this._sourceFailed('EngineErrorNoFallback', state)
    })

    engine.onPlay(() => {
      this.playing = true
      this._setWebPlaybackState('playing')
      this._syncTimedMedia(engine.currentTime, { force: true })
    })

    engine.onPause(() => {
      if (!engine.native && !this._fallback.getUrls().includes(engine.src)) return
      this._commitProgress(engine.currentTime, { force: true })
      if (!this.loading || !this._shouldAutoPlay) this.playing = false
      this._setWebPlaybackState('paused')
      this._syncTimedMedia(this.currentTime, { force: true })
    })
  }

  private _observeNativeDiagnostics(): void {
    const target = this._diagnosticNativeTarget
    if (!target?.accepted || target.request !== this._playRequestId) return
    if (!playbackDiagnostics.isEnabled()) { this._diagnosticNativeTarget = null; return }
    const track = this.currentTrack
    if (!track || track.id !== target.id || track.source !== target.source) {
      this._diagnosticNativeTarget = null
      playbackDiagnostics.mark(target.request, 'superseded')
      return
    }
    if (this.loading) playbackDiagnostics.mark(target.request, 'native-buffering')
    else if (this.playing) {
      playbackDiagnostics.mark(target.request, 'native-ready')
      playbackDiagnostics.mark(target.request, 'native-playing')
      this._diagnosticNativeTarget = null
    }
  }

  _initMediaSession(): void {
    if (!shouldUseWebMediaSession()) return
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator)) return
    if (this._mediaSessionInited) return
    this._mediaSessionInited = true

    // playbackState 的同步在 _setupEngineListeners 的 onPlay/onPause 里，
    // 不能在这里再 engine.onPlay/onPause —— engine 的订阅是单槽的，会把那边整个覆盖掉。

    this._setMediaActionHandler('play', () => this.play())
    this._setMediaActionHandler('pause', () => { this.pause() })
    this._setMediaActionHandler('stop', () => { this.pause(); engine.seek(0) })
    this._setMediaActionHandler('nexttrack', () => this.next())
    this._setMediaActionHandler('previoustrack', () => this.prev())
    this._setMediaActionHandler('seekbackward', (details) => {
      const offset = details?.seekOffset || 10
      engine.seek(Math.max(0, this.currentTime - offset))
    })
    this._setMediaActionHandler('seekforward', (details) => {
      const offset = details?.seekOffset || 10
      const duration = this.duration > 0 ? this.duration : Number.POSITIVE_INFINITY
      engine.seek(Math.min(duration, this.currentTime + offset))
    })
    this._setMediaActionHandler('seekto', (details) => {
      if (details && typeof details.seekTime === 'number' && Number.isFinite(details.seekTime)) {
        engine.seek(details.seekTime)
      }
    })
  }

  _setMediaActionHandler(
    action: MediaSessionAction,
    handler: (details?: MediaSessionActionDetails) => void,
  ): void {
    try {
      navigator.mediaSession.setActionHandler(action, handler)
    } catch {
      // Some platforms do not support every media action.
    }
  }

  _setWebPlaybackState(state: MediaSessionPlaybackState): void {
    if (!shouldUseWebMediaSession()) return
    if (typeof navigator === 'undefined' || !('mediaSession' in navigator)) return
    try { navigator.mediaSession.playbackState = state } catch { /* ignore */ }
  }

  _syncWebMediaPosition(position: number = this.currentTime): void {
    if (!shouldUseWebMediaSession()) return
    if (typeof navigator === 'undefined' || !navigator.mediaSession?.setPositionState) return
    const duration = this.duration > 0 ? this.duration : 0
    if (!duration) return
    try {
      navigator.mediaSession.setPositionState({
        duration,
        playbackRate: 1,
        position: Math.min(Math.max(position || 0, 0), duration),
      })
    } catch {
      // Ignore invalid or unsupported position state.
    }
  }

  _scheduleProgressUpdate(time: number): void {
    this._pendingCurrentTime = Number.isFinite(time) ? time : 0
    if (this._timeUpdateFrame) return
    const tick = () => {
      this._timeUpdateFrame = null
      this._commitProgress(this._pendingCurrentTime)
      this._syncTimedMedia(this._pendingCurrentTime)
    }
    this._timeUpdateFrame = typeof requestAnimationFrame === 'function'
      ? requestAnimationFrame(tick)
      : setTimeout(tick, 16)
  }

  _commitProgress(time: number, { force = false }: { force?: boolean } = {}): void {
    const next = Number.isFinite(time) ? time : 0
    const nearEnd = this.duration > 0 && Math.abs(this.duration - next) < 0.35
    if (force || nearEnd || Math.abs(next - this._lastCurrentTimeCommit) >= 0.2) {
      this.currentTime = next
      this._lastCurrentTimeCommit = next
    }
    this._debouncedSaveTime(next)
  }

  _syncTimedMedia(position: number, { force = false }: { force?: boolean } = {}): void {
    const now = Date.now()
    const pos = Number.isFinite(position) ? position : 0

    if (force || now - this._lastTimedWebSyncAt >= 1000 || Math.abs(pos - this._lastWebMediaPosition) >= 1) {
      this._syncWebMediaPosition(pos)
      this._lastTimedWebSyncAt = now
      this._lastWebMediaPosition = pos
    }

    if (force || now - this._lastTimedNativeSyncAt >= 1000) {
      syncNativeMedia()
      this._lastTimedNativeSyncAt = now
    }
  }

  _debouncedSaveTime(t: number): void {
    if (this._saveTimer) return
    this._saveTimer = setTimeout(() => {
      writePersistedTime(t)
      this._saveTimer = null
    }, PLAYBACK.SAVE_INTERVAL)
  }

  /** loading 超时保护：15 秒后自动解除 loading */
  _startLoadingTimeout(): void {
    this._clearLoadingTimer()
    const requestId = this._playRequestId
    const timer = setTimeout(() => {
      if (this._loadingTimer !== timer || requestId !== this._playRequestId) return
      this._loadingTimer = null
      if (!this.loading) return
      const error = { kind: ERROR_KIND.TIMEOUT, message: '播放加载超时' }
      if (engine.native) {
        this.loading = false
        if (this._shouldAutoPlay) this._setPlayerError('LoadingTimeout', error, ERROR_MESSAGES.PLAY_FAILED)
      } else this._sourceFailed('LoadingTimeout', error)
    }, 15000)
    this._loadingTimer = timer
  }

  _clearLoadingTimer(): void {
    if (this._loadingTimer) {
      clearTimeout(this._loadingTimer)
      this._loadingTimer = null
    }
  }

  _clearError(): void {
    this.error = ''
  }

  _setPlayerError(
    context: string,
    err: unknown,
    userMessage?: string,
    extra: { silent?: boolean } & Record<string, unknown> = {},
  ): void {
    const fbState = this._fallback.getState()
    const snapshot = createErrorSnapshot(context, err, {
      trackId: this.id,
      title: this.title,
      queueIndex: this.queueIndex,
      playRequestId: this._playRequestId,
      currentUrlIndex: fbState.index,
      urlCount: fbState.total,
      ...extra,
    })
    debugLog('player', 'error', snapshot)
    // silent = 后台失败（补链等），歌还在正常放，只留日志不上屏。
    // 以前只挡 toast 却照样写 this.error，而 PlayerBar 把它当艺术家名渲染 → 整首歌挂着「播放失败」
    if (extra?.silent) return
    if (!engine.native || context === 'NativePlayback' || this._diagnosticNativeTarget?.accepted) playbackDiagnostics.mark(this._playRequestId, 'failed')
    this.error = userMessage || ERROR_MESSAGES.PLAY_FAILED
    toast.error(this.error)
  }

  _setNoUrlError(
    context: string = 'PlayerNoUrl',
    extra: { silent?: boolean } = {},
  ): void {
    this._setPlayerError(
      context,
      { kind: ERROR_KIND.NO_URL, message: ERROR_MESSAGES.NO_URL },
      ERROR_MESSAGES.NO_URL,
      extra,
    )
  }

  _persistState(): void {
    writePersistedNowPlaying({ id: this.id, title: this.title, artist: this.artist, cover: this.cover, duration: this.duration }, this.queueIndex)
  }

  _commitQueueState(state: QueueState, { clearStorage = false }: { clearStorage?: boolean } = {}): void {
    const queueRevision = ++this.queueRevision
    const requestId = this._playRequestId
    this.queue = state.queue
    this.queueIndex = state.queueIndex
    this.shuffleState = state.shuffleState || createShuffleState()
    engine.cancelPreload()
    if (engine.setQueue) void engine.setQueue(this.queue, this.queueIndex, false, { mode: this.mode, quality: this.preferredLevel }).catch(error => {
      if (queueRevision === this.queueRevision && requestId === this._playRequestId) this._setPlayerError('NativeQueue', error)
    })
    if (clearStorage) {
      writePersistedQueue(this.queue, this.queueIndex, this.shuffleState, { clearStorage: true })
      return
    }
    writePersistedQueue(this.queue, this.queueIndex, this.shuffleState)
  }

  _handleEnded(_state: PlayerEngineState): void {
    if (this._advanceLock || this.queue.length === 0) return
    this._advanceLock = true
    this._shouldAutoPlay = true
    this._advanceTimer = setTimeout(() => {
      if (!this._advanceLock) return
      this._advanceLock = false
      this._advanceTimer = null
      this.next()
    }, PLAYBACK.ADVANCE_DELAY)
  }

  _handleMediaButton(action: string): void {
    if (action === 'play') { this.play() }
    else if (action === 'pause') { this.pause() }
    else if (action === 'next') { this.next() }
    else if (action === 'prev') { this.prev() }
  }

  _sourceFailed(context: string, error: unknown): void {
    if (engine.native) { this._setPlayerError(context, error, ERROR_MESSAGES.PLAY_FAILED); return }
    const url = engine.src
    if (error && typeof error === 'object' && 'src' in error && typeof error.src === 'string' && error.src && error.src !== url) {
      try { if (new URL(error.src).href !== new URL(url).href) return } catch { return }
    }
    if (!url || !this._fallback.getUrls().includes(url)) return
    playbackDiagnostics.mark(this._playRequestId, 'source-failed')
    if (error && typeof error === 'object' && 'name' in error && error.name === 'NotAllowedError') {
      this._shouldAutoPlay = false
      this.playing = false
      this._setPlayerError(context, error, ERROR_MESSAGES.PLAY_FAILED)
      return
    }
    if (isLxOrOriginalLevel(this._firstUrlLevel)) {
      this._fallback.removeUrl(url)
      engine.pause()
      this._clearLoadingTimer()
      this.loading = false
      this.playing = false
      this._shouldAutoPlay = false
      this._setPlayerError(context, error, this._firstUrlLevel === 'bilibili' ? 'B 站音频无法播放，请重试' : this._firstUrlLevel.startsWith('lx-original:') ? '网易云返回的播放地址无法播放' : '音源返回的播放地址无法播放')
      return
    }
    debugLog('player', 'source-failed', { context, trackId: this.id, message: errorMessage(error, 'audio source failed') })
    this._fallback.removeUrl(url)
    engine.pause()
    void invalidatePlayableUrl(this.id, url).catch(err => swallowError('Player.invalidateUrl', err))
    this._fallbackNext(context)
  }

  /**
   * 尝试 fallback 链中的下一个 URL。
   * 由 engine.onError 和 engine.play().catch 调用。
   * @param exhaustedContext - URL 全部耗尽时的错误上下文
   */
  _fallbackNext(exhaustedContext: string = 'FallbackNoUrl'): void {
    const requestId = this._playRequestId
    const result = this._fallback.next()

    if (result.status === 'playing') {
      playbackDiagnostics.mark(requestId, 'fallback')
      this._waitingForFill = false
      this.loading = true
      this._clearError()
      this._startLoadingTimeout()
      // 切换 URL 前保留 currentTime：fallback 触发时多半播到中途，切完让 onCanPlay 里的 seek 恢复进度
      if (this.currentTime > 0) this._restoreSeeking = true
      engine.load(result.url)
      if (this._shouldAutoPlay) engine.play().catch((error) => {
        if (requestId !== this._playRequestId || engine.src !== result.url || !this._shouldAutoPlay) return
        this._sourceFailed(exhaustedContext, error)
      })
    } else if (result.status === 'waiting') {
      this._clearLoadingTimer()
      this.loading = true
      this.playing = false
      this._waitingForFill = true
    } else {
      // exhausted — 全部 URL 已尝试完毕
      this._waitingForFill = false
      this._clearLoadingTimer()
      this.loading = false
      this.playing = false
      const requestedPlayback = this._shouldAutoPlay
      this._shouldAutoPlay = false
      if (requestedPlayback) this._setNoUrlError(exhaustedContext)
      else this._clearError()
    }
  }

  // ==========================================
  // 播放控制
  // ==========================================

  /**
   * 播放指定曲目
   * @param track - 原始曲目数据（中立 Song / 本地曲目 / 历史记录均可）
   * @param index - 在队列中的索引
   */
  playTrack(track: CompactTrackInput | null | undefined, index: number): void {
    if (!track) return
    const playableTrack = compactTrack(track)
    if (!playableTrack) return

    // 直接从搜索、消息等入口播放的歌曲不一定属于现有队列。旧逻辑只改 queueIndex，
    // 会让“正在播放”与待播清单脱节；随机模式下也同时校准历史游标。
    const selection = resolveQueueSelection(this.queue, this.shuffleState, playableTrack, index, this.mode)
    if (selection.state) this._commitQueueState(selection.state)
    index = selection.index

    // 中止上次未完成的播放请求
    abortAllRequests()
    this._abortController.abort()
    this._abortController = new AbortController()
    const signal = this._abortController.signal

    this._advanceLock = false
    const prefetchedUrls = this._prefetchCache.get(playableTrack.id)
    if (!prefetchedUrls?.includes(engine.preloadedSrc)) engine.cancelPreload()

    const requestId = ++this._playRequestId
    playbackDiagnostics.begin(requestId, playableTrack.source, engine.native === true)
    this._diagnosticNativeTarget = null
    if (!engine.native) {
      observeListening('suspend', engine.getState(), this.currentTrack)
      beginListening(playableTrack)
    }
    this._fallback.updateUrls([])
    this._waitingForFill = false
    this._restoreSeeking = false
    this.currentTime = 0
    this.id = playableTrack.id
    this.title = playableTrack.name
    this.artist = playableTrack.ar.map(a => a.name).join(' / ')
    this.currentTrack = playableTrack
    this.manualAudioSource = 'auto'
    this.cover = normalizeImageUrl(playableTrack.picUrl || playableTrack.al.picUrl || '')
    // 网易云 dt 为毫秒,播放状态统一用秒(audio.duration 同单位)
    this.duration = (playableTrack.dt || 0) / 1000
    this.queueIndex = index >= 0 ? index : this.queueIndex
    this.loading = true
    this.playing = false
    this._shouldAutoPlay = true
    this._clearError()
    if (engine.native) this._startLoadingTimeout()
    else this._clearLoadingTimer()
    debugLog('player', 'play-track', { id: playableTrack.id, index, preferredLevel: this.preferredLevel })

    // 更新媒体会话元数据
    if (shouldUseWebMediaSession() && typeof navigator !== 'undefined' && 'mediaSession' in navigator) {
      const mediaMetadata: MediaMetadataInit = {
        title: this.title,
        artist: this.artist,
        album: playableTrack.al?.name || '',
      }
      if (this.cover) mediaMetadata.artwork = [{ src: coverUrl(this.cover, 512), sizes: '512x512', type: 'image/jpeg' }]
      navigator.mediaSession.metadata = new MediaMetadata(mediaMetadata)
    }

    this._persistState()
    void initializeListening().catch(() => {}).then(() => dbHistory.add(playableTrack))
    this._syncTimedMedia(this.currentTime, { force: true })

    if (engine.setQueue) {
      if (playbackDiagnostics.isEnabled()) this._diagnosticNativeTarget = { request: requestId, id: playableTrack.id, source: playableTrack.source, accepted: false }
      playbackDiagnostics.mark(requestId, 'native-dispatched')
      void engine.setQueue(this.queue, this.queueIndex, true, { mode: this.mode, quality: this.preferredLevel })
        .then(() => {
          if (requestId !== this._playRequestId || this._diagnosticNativeTarget?.request !== requestId) return
          this._diagnosticNativeTarget.accepted = true
          playbackDiagnostics.mark(requestId, 'native-ack')
          this._observeNativeDiagnostics()
        })
        .catch(error => {
          if (requestId !== this._playRequestId) return
          this.loading = false; this._clearLoadingTimer(); this._setPlayerError('NativePlayback', error)
        })
      return
    }

    if (playableTrack.source === 'local') {
      this._playLocalTrack(playableTrack, requestId)
      return
    }
    if (playableTrack.source === 'webdav') {
      this._playWebDavTrack(playableTrack, requestId)
      return
    }

    // 获取可播放 URL，传入 auth 状态供 url-resolver 使用（而非 url-resolver 直接 import auth）
    const authOpts = { isLoggedIn: this._authProvider.isLoggedIn(), checkLoginStatus: () => this._authProvider.checkLoginStatus() }
    getTrackPlayableUrls(playableTrack, playableTrack.id, this.preferredLevel, this._prefetchCache, requestId, authOpts, signal)
      .then(({ urls, firstUrlLevel, isTrial, loudnessAttenuationDb }) => {
        if (requestId !== this._playRequestId) return
        this._firstUrlLevel = firstUrlLevel
        if (firstUrlLevel.startsWith('cross:')) this.manualAudioSource = firstUrlLevel.slice(6)
        this._fallback.updateUrls(urls)

        if (urls.length > 0) {
          playbackDiagnostics.mark(requestId, 'resolved', firstUrlLevel)
          // 试听片段：只弹一次 toast（仍播放试听）。这是「一次性告知」，
          // 不该写进 player.error —— 那会顶掉 LCD 的歌手名并常驻整首歌
          if (isTrial && this._authProvider.isLoggedIn()) {
            const trialMessage = getTrialPlaybackMessage({ isLoggedIn: this._authProvider.isLoggedIn(), vipInfo: this._authProvider.getVipInfo(), isVip: this._authProvider.isVip() })
            debugLog('player', 'trial-url', { trackId: this.id, title: this.title, message: trialMessage })
            toast.warning(trialMessage)
          }
          if (firstUrlLevel.startsWith('lx-original:') && this._shouldAutoPlay && !(isTrial && this._authProvider.isLoggedIn())) {
            toast.info(isTrial ? '音源未能解析，正在使用网易云试听' : '音源未能解析，已切换至网易云')
          }
          if (!isLxOrOriginalLevel(firstUrlLevel)) this._fillFallbackInBackground(playableTrack.id, requestId, signal)

          const first = this._fallback.next()
          if (first.status === 'playing') {
            engine.load(first.url, loudnessAttenuationDb)
            if (this._shouldAutoPlay) engine.play()
              .then(() => {
                if (requestId === this._playRequestId && this._shouldAutoPlay) this.playing = !engine.paused
              })
              .catch((err) => {
                if (requestId !== this._playRequestId || engine.src !== first.url || !this._shouldAutoPlay) return
                this._sourceFailed('InitialPlayNoUrl', err)
              })
            this._prefetchNextTrack(requestId)
          }
        } else {
          this._clearLoadingTimer()
          this.loading = false
          this.playing = false
          this._shouldAutoPlay = false
          this._setNoUrlError('ResolveNoUrl')
        }
      })
      .catch((err) => {
        if (requestId !== this._playRequestId) return
        this.loading = false
        this.playing = false
        this._shouldAutoPlay = false
        this._setPlayerError('ResolvePlayableUrlsFailed', err, errorMessage(err, ERROR_MESSAGES.NO_URL))
      })
  }

  async _playLocalTrack(track: CompactTrack, requestId: number): Promise<void> {
    try {
      const url = await getLocalPlayableUrl(track.localId || track.id)
      if (requestId !== this._playRequestId) return
      this._firstUrlLevel = 'local'
      playbackDiagnostics.mark(requestId, 'resolved', 'local')
      this._fallback.updateUrls([url])
      const first = this._fallback.next()
      if (first.status !== 'playing') throw new Error('Local audio URL is unavailable')
      engine.load(first.url)
      this._prefetchNextTrack(requestId)
      if (this._shouldAutoPlay) await engine.play()
      if (requestId === this._playRequestId && this._shouldAutoPlay) this.playing = !engine.paused
    } catch (error) {
      if (requestId !== this._playRequestId || (!this._shouldAutoPlay && error instanceof DOMException && error.name === 'AbortError')) return
      this._clearLoadingTimer()
      this.loading = false
      this.playing = false
      this._shouldAutoPlay = false
      this._setPlayerError('LocalPlaybackFailed', error, errorMessage(error, '本地音频播放失败'))
    }
  }

  async _playWebDavTrack(track: CompactTrack, requestId: number): Promise<void> {
    try {
      const url = await getWebDavPlayableUrl(track)
      if (requestId !== this._playRequestId) return
      this._firstUrlLevel = 'webdav'
      playbackDiagnostics.mark(requestId, 'resolved', 'webdav')
      this._fallback.updateUrls([url])
      const first = this._fallback.next()
      if (first.status !== 'playing') throw new Error('WebDAV audio URL is unavailable')
      engine.load(first.url)
      this._prefetchNextTrack(requestId)
      if (this._shouldAutoPlay) await engine.play()
      if (requestId === this._playRequestId && this._shouldAutoPlay) this.playing = !engine.paused
    } catch (error) {
      if (requestId !== this._playRequestId || (!this._shouldAutoPlay && error instanceof DOMException && error.name === 'AbortError')) return
      this._clearLoadingTimer()
      this.loading = false
      this.playing = false
      this._shouldAutoPlay = false
      this._setPlayerError('WebDavPlaybackFailed', error, errorMessage(error, 'WebDAV 音频播放失败'))
    }
  }

  _prefetchNextTrack(reqId: number): void {
    if (isLxOrOriginalLevel(this._firstUrlLevel) || usesWebLxSource()) return
    if (this.queue.length < 2 || this.queueIndex < 0) return
    const queueRevision = this.queueRevision
    const preferredLevel = this.preferredLevel
    this._prefetchManager.prefetchNextTrackUrl({
      queue: this.queue,
      queueIndex: this.queueIndex,
      mode: this.mode,
      preferredLevel: this.preferredLevel,
      reqId,
      signal: this._abortController.signal,
      isStale: () => reqId !== this._playRequestId || queueRevision !== this.queueRevision || preferredLevel !== this.preferredLevel,
      preload: (url) => engine.preload(url),
      shuffleState: this.shuffleState,
    }).catch((err) => swallowError('Player.prefetchNextTrack', err))
  }

  async _fillFallbackInBackground(id: SongId, reqId: number, signal: AbortSignal): Promise<void> {
    this._fallback.setFillPending(true)
    const receiveUrls = (urls: string[]) => {
      if (reqId !== this._playRequestId) return
      this._fallback.mergeUrls(urls)
      if (this._waitingForFill) {
        this._waitingForFill = false
        this._fallbackNext()
      }
    }
    try {
      const result = await fillFallbackUrls(id, reqId, {
        currentUrls: this._fallback.getUrls(),
        firstUrlLevel: this._firstUrlLevel,
        preferredLevel: this.preferredLevel,
        isPlaying: this.playing,
        currentTime: this.currentTime,
        authOpts: { isLoggedIn: this._authProvider.isLoggedIn(), checkLoginStatus: () => this._authProvider.checkLoginStatus() },
        isUrlFailed: url => this._fallback.hasFailedUrl(url),
        onUrls: receiveUrls,
        onQualityUpgrade: ({ urls }) => receiveUrls(urls),
        isStale: () => reqId !== this._playRequestId,
        signal,
      })

      receiveUrls(result)
    } catch (err) {
      if (reqId === this._playRequestId) {
        this._setPlayerError('FillFallbackFailed', err, ERROR_MESSAGES.PLAY_FAILED, { silent: true })
      }
    } finally {
      // 只有当前这次填充能清自己的标记：切歌 / 切音质会立刻起新一次填充，
      // 旧的这次若晚一步收尾，会把新填充刚设上的 pending 抹掉，
      // 于是 _fallbackNext 走 exhausted 分支误报「暂无可用音源」
      if (reqId === this._playRequestId) {
        this._fallback.setFillPending(false)
        if (this._waitingForFill) {
          this._waitingForFill = false
          this._fallbackNext()
        }
      }
    }
  }

  /**
   * 播放队列
   * @param tracks - 曲目列表
   * @param startIndex - 开始播放的索引
   */
  playQueue(tracks: readonly CompactTrackInput[], startIndex = 0): void {
    this.replaceQueue(tracks, startIndex)
    const track = this.queue[this.queueIndex]
    if (track) {
      this.playTrack(track, this.queueIndex)
    }
  }

  playInQueue(track: CompactTrackInput | null | undefined): void {
    if (!track?.id) return
    const id = String(track.id)
    let index = this.queue.findIndex(item => String(item.id) === id)
    if (index < 0) {
      index = this.queue.length
      if (this.appendQueue([track]) === 0) {
        toast.warning('播放队列已满')
        return
      }
    }
    this.playTrack(this.queue[index], index)
  }

  get playbackRevision(): number { return this._playRequestId }

  appendQueue(tracks: readonly CompactTrackInput[]): number {
    const state = appendQueueState(this.queue, this.shuffleState, tracks, this.queueIndex)
    const appended = state.queue.length - this.queue.length
    if (appended <= 0) return 0
    this._commitQueueState(state)
    this._prefetchNextTrack(this._playRequestId)
    return appended
  }

  /** 替换队列但不自动播放。 */
  replaceQueue(tracks: readonly CompactTrackInput[], startIndex = 0): void {
    this._commitQueueState(replaceQueueState(tracks, startIndex))
  }

  /** 下一首 */
  next(): void {
    if (engine.next) { engine.next(); return }
    abortAllRequests()
    if (this.queue.length === 0) return

    if (this._advanceLock) {
      this._advanceLock = false
    }

    const idx = getNextIndex({
      currentIndex: this.queueIndex,
      queueLength: this.queue.length,
      mode: this.mode,
      shuffleState: this.shuffleState,
    })

    const track = this.queue[idx]
    if (!track) return
    // 确认切歌后才推进洗牌指针，避免预取的 peek 把这一首跳过
    commitNextIndex({ mode: this.mode, shuffleState: this.shuffleState })
    if (this.mode === 'shuffle') writePersistedShuffle(this.shuffleState)
    this.playTrack(track, idx)
  }

  /**
   * 插入到下一首播放（当前曲目之后）
   */
  playNext(track: CompactTrackInput | readonly CompactTrackInput[]): void {
    const tracks = Array.isArray(track) ? track : [track]
    if (tracks.length === 0) return
    const insertAt = this.queueIndex + 1
    const queue = compactQueue([
      ...this.queue.slice(0, insertAt),
      ...tracks,
      ...this.queue.slice(insertAt),
    ])
    this._commitQueueState({
      queue,
      queueIndex: this.queueIndex < 0 && queue.length > 0 ? 0 : this.queueIndex,
      shuffleState: createShuffleState(),
    })
  }

  /** 添加到队列末尾 */
  addToQueue(track: CompactTrackInput | readonly CompactTrackInput[]): void {
    const tracks = Array.isArray(track) ? track : [track]
    if (tracks.length === 0) return
    const queue = compactQueue([...this.queue, ...tracks])
    this._commitQueueState({
      queue,
      queueIndex: this.queueIndex < 0 && queue.length > 0 ? 0 : this.queueIndex,
      shuffleState: createShuffleState(),
    })
  }

  /** 上一首 */
  prev(): void {
    if (engine.previous) { engine.previous(); return }
    abortAllRequests()
    if (this.queue.length === 0) return

    if (this._advanceLock) {
      this._advanceLock = false
    }

    const idx = getPrevIndex({
      currentIndex: this.queueIndex,
      queueLength: this.queue.length,
      mode: this.mode,
      shuffleState: this.shuffleState,
    })

    const track = this.queue[idx]
    if (track) {
      commitPrevIndex({ mode: this.mode, shuffleState: this.shuffleState })
      if (this.mode === 'shuffle') writePersistedShuffle(this.shuffleState)
      this.playTrack(track, idx)
    }
  }

  play(): void {
    if (!this.id) return
    if (!engine.native && this.loading && !this._fallback.getUrls().includes(engine.src)) {
      this._shouldAutoPlay = true
      return
    }
    if (engine.paused) this.togglePlay()
    else this._shouldAutoPlay = true
  }

  /** 暂停 */
  pause(): void {
    playbackDiagnostics.mark(this._playRequestId, 'paused')
    this._shouldAutoPlay = false
    engine.pause()
    this.playing = false
  }

  /** 切换播放/暂停 */
  togglePlay(): void {
    if (!this.id) return
    if (!engine.native && !this._fallback.getUrls().includes(engine.src)) {
      if (this.loading) {
        if (this._shouldAutoPlay) this.pause()
        else this._shouldAutoPlay = true
      } else {
        this.save()
        this.restore(true)
        this._shouldAutoPlay = true
      }
      return
    }

    if (engine.paused) {
      const requestId = this._playRequestId
      const source = engine.src
      this._shouldAutoPlay = true
      engine.play()
        .then(() => {
          if (requestId !== this._playRequestId || engine.src !== source || !this._shouldAutoPlay) return
          this.playing = !engine.paused
          this._shouldAutoPlay = true
        })
        .catch((err) => {
          if (requestId !== this._playRequestId || engine.src !== source || !this._shouldAutoPlay) return
          this._sourceFailed('TogglePlayNoUrl', err)
        })
    } else {
      this.pause()
    }
  }

  /** 跳转到指定时间 */
  seek(time: number): void {
    engine.seek(time)
    this._commitProgress(time, { force: true })
    writePersistedTime(time)
    this._syncTimedMedia(time, { force: true })
  }

  /** 设置音量（input range 给的是字符串，parseFloat 兼容） */
  setVolume(v: number | string): void {
    const previous = this.volume
    this.volume = Number.parseFloat(setSetting(STORAGE_KEYS.VOLUME, v))
    engine.setVolume(this.volume)
    if (this.volume !== previous) this.hudRequest = { kind: 'volume', volume: this.volume }
  }

  /** 设置播放模式 */
  setMode(m: PlayMode): void {
    const previous = this.mode
    if (m === 'shuffle' && this.shuffleState.order.length > 0) {
      const position = this.shuffleState.position
      if (position < 0 || this.shuffleState.order[position] !== this.queueIndex) {
        this.shuffleState = createShuffleState()
        writePersistedShuffle(this.shuffleState)
      }
    }
    this.mode = setSetting(STORAGE_KEYS.MODE, m) as PlayMode
    engine.setMode?.(this.mode)
    if (this.mode !== previous) this.hudRequest = { kind: 'mode', mode: this.mode }
  }

  /** 音质偏好沿用当前手动音源；普通点播仍走自动解析。 */
  setPreferredLevel(level: string): void {
    if (!QUALITY_ORDER.includes(level)) return
    const changed = this.preferredLevel !== level
    this.preferredLevel = setSetting(STORAGE_KEYS.PREFERRED_QUALITY, level) as QualityLevel
    if (changed) { this._prefetchCache.clear(); engine.cancelPreload(); void this._reloadCurrentAtPreferredLevel() }
  }

  /** 只改变当前播放会话，不替换队列曲目身份。 */
  async selectAudioSource(choice: string, level: string, remember = false): Promise<boolean> {
    if (!QUALITY_ORDER.includes(level) || !this.id || this.loading) return false
    const id = this.id, index = this.queueIndex
    const ok = await this._reloadCurrentAtPreferredLevel(choice, level, remember)
    if (ok && this.id === id && this.queueIndex === index) {
      if (!engine.switchSource) this.manualAudioSource = choice
      this.preferredLevel = setSetting(STORAGE_KEYS.PREFERRED_QUALITY, level) as QualityLevel
      this._prefetchCache.clear(); engine.cancelPreload()
    }
    return ok && this.id === id && this.queueIndex === index
  }

  async _reloadCurrentAtPreferredLevel(choice = this.manualAudioSource ?? 'auto', level = this.preferredLevel as string, remember = false): Promise<boolean> {
    if (engine.setQueue && !engine.switchSource) {
      if (choice !== 'auto') return false
      try {
        await engine.setQueue(this.queue, this.queueIndex, this.playing, { mode: this.mode, quality: level as QualityLevel, position: this.currentTime })
        return true
      } catch { return false }
    }
    const track = this.currentTrack
    if (!this.id || !track || ['local', 'webdav'].includes(track.source ?? '') || (track.source === 'bilibili' && choice !== 'auto' && !isCrossSourceFor(track, choice)) || this.loading) return false
    const id = this.id, index = this.queueIndex
    playbackDiagnostics.finish()
    this._diagnosticNativeTarget = null
    const requestId = ++this._playRequestId
    this._abortController.abort(); this._fallback.cancelFill()
    this._abortController = new AbortController()
    const signal = this._abortController.signal
    const authOpts = { isLoggedIn: this._authProvider.isLoggedIn(), checkLoginStatus: () => this._authProvider.checkLoginStatus() }
    try {
      const nativeRequest = { id: String(id), index, choice, quality: level as QualityLevel, remember }
      if (engine.switchSource && (choice === 'auto' || isCrossSourceFor(track, choice))) { await engine.switchSource(nativeRequest); return !signal.aborted && requestId === this._playRequestId }
      if (engine.switchSource && choice === 'lx') return false
      let result: Awaited<ReturnType<typeof getPlayableUrls>> | null
      if (isCrossSourceFor(track, choice)) result = await resolveCrossSource(track, choice, level, authOpts, signal)
      else if (choice === 'netease') result = await getOriginalPlayableUrls(id, level, authOpts, signal)
      else if (choice.startsWith('plugin:')) {
        const pluginId = choice.slice(7)
        const candidates = await resolveWithSourcePlugins({ providerId: 'netease', sourceId: id, quality: level, title: track.name, artists: track.ar.map(a => a.name), album: track.al.name, durationMs: track.dt }, { signal, pluginId })
        result = candidates.length ? { urls: candidates.map(c => c.url), firstUrlLevel: candidates[0]?.level || level, isTrial: false } : null
      } else if (choice === 'auto' || choice === 'lx') {
        result = await getTrackPlayableUrls(track, id, level, this._prefetchCache, requestId, authOpts, signal, true, false)
        if (choice === 'lx' && !result.firstUrlLevel.startsWith('lx:')) return false
      } else return false
      if (!result || requestId !== this._playRequestId || signal.aborted || !result.urls.length || (choice !== 'auto' && result.isTrial)) return false
      const { urls, firstUrlLevel, isTrial, loudnessAttenuationDb } = result
      if (engine.switchSource) {
        if (this.id !== id || this.queueIndex !== index) return false
        const url = new URL(urls[0]!)
        if (url.protocol === 'http:' && choice === 'netease') url.protocol = 'https:'
        if (url.protocol !== 'https:' || url.username || url.password) return false
        url.hash = ''
        await engine.switchSource({ ...nativeRequest, url: url.href, attenuationDb: loudnessAttenuationDb })
        return !signal.aborted && requestId === this._playRequestId
      }
      const prepared = engine.prepareSource ? await engine.prepareSource(urls, signal) : urls[0]
      if (!prepared || signal.aborted || requestId !== this._playRequestId || this.id !== id || this.queueIndex !== index) return false
      this._firstUrlLevel = choice !== 'auto' ? 'manual:' + choice : isLxOrOriginalLevel(firstUrlLevel) ? firstUrlLevel : 'quality-switch'
      if (firstUrlLevel.startsWith('lx-original:')) {
        if (isTrial) toast.warning('音源未能解析，网易云仅提供试听')
        else toast.info('音源未能解析，已切换至网易云')
      }
      this._fallback.updateUrls([prepared, ...urls.filter(url => url !== prepared)])
      const first = this._fallback.next()
      if (first.status !== 'playing') return false
      if (first.url === engine.src) {
        engine.setSourceAttenuation?.(loudnessAttenuationDb ?? null)
      } else {
        const wasPlaying = this.playing
        const position = this.currentTime
        this.loading = true; this._clearError()
        if (position > 0) this._restoreSeeking = true
        engine.load(first.url, loudnessAttenuationDb)
        if (wasPlaying) engine.play().catch(err => {
          if (requestId !== this._playRequestId || engine.src !== first.url || !this._shouldAutoPlay) return
          this._sourceFailed('QualitySwitchNoUrl', err)
        })
      }
      this._prefetchNextTrack(requestId)
      if (choice === 'auto' && !isLxOrOriginalLevel(firstUrlLevel)) void this._fillFallbackInBackground(id, requestId, signal)
      return true
    } catch (error) {
      if (!signal.aborted && requestId === this._playRequestId && usesWebLxSource()) toast.warning(errorMessage(error, '音源切换失败'))
      return false
    }
  }

  // 队列控制

  /** 清空队列 */
  clearQueue(): void {
    abortAllRequests()
    this._commitQueueState(
      { queue: [], queueIndex: -1, shuffleState: createShuffleState() },
      { clearStorage: true },
    )
  }

  /** 从队列移除一组曲目 ID，供本地曲库删除文件时清理悬空引用。 */
  removeTracksById(ids?: Iterable<SongId> | Set<SongId> | null): void {
    const removedIds: Set<SongId> = ids instanceof Set ? ids : new Set(ids ?? [])
    if (removedIds.size === 0) return
    const currentRemoved = removedIds.has(this.id)
    const nextQueue = this.queue.filter((track) => !removedIds.has(track.id))

    if (currentRemoved) {
      engine.pause()
      const nextIndex = nextQueue.length > 0
        ? Math.min(Math.max(this.queueIndex, 0), nextQueue.length - 1)
        : -1
      this._commitQueueState({ queue: nextQueue, queueIndex: nextIndex, shuffleState: createShuffleState() })
      const nextTrack = nextQueue[nextIndex]
      if (nextTrack) {
        this.playTrack(nextTrack, nextIndex)
      } else {
        this._clearCurrentTrack()
      }
    } else {
      const removedBefore = this.queue.slice(0, Math.max(this.queueIndex, 0)).filter((track) => removedIds.has(track.id)).length
      this._commitQueueState({
        queue: nextQueue,
        queueIndex: Math.max(-1, this.queueIndex - removedBefore),
        shuffleState: createShuffleState(),
      })
    }
  }

  /** 移动队列项并保持当前歌曲指向不变。 */
  moveQueueItem(fromIndex: number, toIndex: number): boolean {
    const state = moveQueueItemState(this.queue, this.queueIndex, fromIndex, toIndex)
    if (!state) return false
    this._commitQueueState(state)
    return true
  }

  /** 从队列移除指定索引。 */
  removeQueueItem(index: number): boolean {
    const state = removeQueueItemState(this.queue, this.queueIndex, index)
    if (!state) return false
    this._commitQueueState(state)

    if (state.wasCurrent) {
      const current = this.queue[this.queueIndex]
      if (this.queue.length > 0 && this.queueIndex >= 0 && current) {
        this.playTrack(current, this.queueIndex)
      } else {
        this._clearCurrentTrack()
      }
    }
    return true
  }

  _clearCurrentTrack(): void {
    playbackDiagnostics.finish()
    this._diagnosticNativeTarget = null
    this.id = 0
    this.title = ''
    this.artist = ''
    this.cover = ''
    this.duration = 0
    this.currentTrack = null
    this.playing = false
    this.queueIndex = -1
    this._clearError()
    this._persistState()
  }

  // ==========================================
  // 状态持久化
  // ==========================================

  /** 恢复播放状态（页面加载时调用） */
  restore(forceRefresh = false): void {
    if (engine.connect) {
      void engine.connect().catch(error => this._setPlayerError('NativeConnect', error))
      return
    }
    if (!forceRefresh && !getBooleanSetting(STORAGE_KEYS.RESTORE_SESSION, 'true')) return

    const saved = readPersistedSession()
    if (!saved) return

    const { trackId: savedId, queue: savedQueue, queueIndex: idx, time: savedTime } = saved

    this.queue = savedQueue
    this.queueIndex = idx
    this.shuffleState = saved.shuffleState
    this.id = savedId
    this.title = saved.title
    this.artist = saved.artist
    this.cover = saved.cover
    this.duration = saved.duration
    this.currentTime = savedTime
    this.currentTrack = savedQueue.find(track => track?.id === savedId) || savedQueue[idx] || null

    if (savedQueue.length > 0) writePersistedQueue(savedQueue, idx, saved.shuffleState)

    playbackDiagnostics.finish()
    this._diagnosticNativeTarget = null
    const requestId = ++this._playRequestId
    this._restoreSeeking = savedTime > 0
    this._waitingForFill = false
    this._fallback.updateUrls([])
    this._shouldAutoPlay = false
    this.playing = false
    this.loading = true
    this._clearError()
    this._clearLoadingTimer()

    abortAllRequests()
    this._abortController.abort()
    this._abortController = new AbortController()
    const signal = this._abortController.signal

    const restoredTrack = this.currentTrack
    if (restoredTrack?.source === 'local' || restoredTrack?.source === 'webdav') {
      const resolver = restoredTrack.source === 'webdav'
        ? getWebDavPlayableUrl(restoredTrack)
        : getLocalPlayableUrl(restoredTrack.localId || savedId)
      resolver
        .then((url) => {
          if (requestId !== this._playRequestId) return
          this._fallback.updateUrls([url])
          const first = this._fallback.next()
          if (first.status === 'playing') {
            engine.load(first.url)
            if (this._shouldAutoPlay) {
              void engine.play().then(() => {
                if (requestId === this._playRequestId && this._shouldAutoPlay) this.playing = !engine.paused
              }).catch(error => {
                if (requestId === this._playRequestId && engine.src === first.url && this._shouldAutoPlay) this._sourceFailed('RestorePlayFailed', error)
              })
            }
          }
        })
        .catch((err) => {
          if (requestId !== this._playRequestId) return
          this._clearLoadingTimer()
          this.loading = false
          this._setPlayerError('RestoreLocalTrackFailed', err, errorMessage(err, '本地音频恢复失败'))
        })
      return
    }

    getTrackPlayableUrls(restoredTrack, savedId, this.preferredLevel, this._prefetchCache, requestId, {
      isLoggedIn: this._authProvider.isLoggedIn(),
      checkLoginStatus: () => this._authProvider.checkLoginStatus(),
    }, signal, forceRefresh)
      .then(({ urls, firstUrlLevel, loudnessAttenuationDb }) => {
        if (requestId !== this._playRequestId) return
        this._firstUrlLevel = firstUrlLevel
        if (firstUrlLevel.startsWith('cross:')) this.manualAudioSource = firstUrlLevel.slice(6)
        this._fallback.updateUrls(urls)
        if (urls.length > 0) {
          const first = this._fallback.next()
          if (first.status === 'playing') {
            engine.load(first.url, loudnessAttenuationDb)
            if (this._shouldAutoPlay) {
              void engine.play().then(() => {
                if (requestId === this._playRequestId && this._shouldAutoPlay) this.playing = !engine.paused
              }).catch(error => {
                if (requestId === this._playRequestId && engine.src === first.url && this._shouldAutoPlay) this._sourceFailed('RestorePlayFailed', error)
              })
            }
          }
          // 后台填充更多 URL，避免恢复时第一条 URL 过期导致无 fallback
          if (!isLxOrOriginalLevel(firstUrlLevel)) this._fillFallbackInBackground(savedId, requestId, signal)
        } else {
          this._clearLoadingTimer()
          this.loading = false
          if (this._shouldAutoPlay) this._setNoUrlError('RestoreNoUrl')
        }
      })
      .catch((err) => {
        if (requestId !== this._playRequestId) return
        this._clearLoadingTimer()
        this.loading = false
        if (this._shouldAutoPlay) this._setPlayerError('RestorePlayableUrlsFailed', err, ERROR_MESSAGES.NO_URL)
        else debugLog('player', 'restore-source-unavailable', { trackId: savedId, message: errorMessage(err, 'restore failed') })
      })
  }

  /** 保存当前状态到 localStorage */
  save(): void {
    this._persistState()
    writePersistedSession(this.queue, this.queueIndex, this.shuffleState, this.currentTime)
  }

  /** 销毁，释放资源 */
  destroy(): void {
    playbackDiagnostics.finish()
    this._diagnosticNativeTarget = null
    this._playRequestId++
    this._abortController.abort()
    this._unsubscribeWebDavProgress?.()
    this._clearLoadingTimer()
    if (this._advanceTimer) {
      clearTimeout(this._advanceTimer)
      this._advanceTimer = null
    }
    if (this._saveTimer) {
      clearTimeout(this._saveTimer)
      this._saveTimer = null
    }
    if (this._timeUpdateFrame) {
      if (typeof cancelAnimationFrame === 'function') cancelAnimationFrame(this._timeUpdateFrame as number)
      else clearTimeout(this._timeUpdateFrame)
      this._timeUpdateFrame = null
    }
    destroyNativeMedia()
    engine.destroy()
    this._stopListening?.()
  }
}

/** 全局单例 */
export const player = new PlayerState()

// ===== 历史记录 API 导出（保持向后兼容）=====
export { clearHistory } from '../player/history.ts'
