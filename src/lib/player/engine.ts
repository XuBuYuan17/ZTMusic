import type {
  EngineErrorListener,
  EngineStateListener,
  EngineTimeListener,
  PlayerEngine,
  PlayerEngineErrorState,
  PlayerEngineState,
  ListeningSignal,
} from '../types/player.ts'

import { AndroidEngine } from './android-engine.ts'
import { isAndroidRuntime } from '../utils/runtime.ts'
import { attenuationFactor } from './loudness.ts'

function createAudioElement(): HTMLAudioElement {
  const audio = new Audio()
  audio.preload = 'auto'
  return audio
}

function getCodecSupport(audio: HTMLAudioElement) {
  return {
    mp3: audio.canPlayType('audio/mpeg'),
    aac: audio.canPlayType('audio/aac'),
    mp4: audio.canPlayType('audio/mp4; codecs="mp4a.40.2"'),
    flac: audio.canPlayType('audio/flac'),
  }
}

export class AudioEngine implements PlayerEngine {
  audio: HTMLAudioElement
  currentUrl = ''
  // 隐藏预加载器：用于后台加载下一首歌的音频
  preloadAudio: HTMLAudioElement
  preloadedUrl = ''
  private _userVolume = 1
  private _loudnessEnabled = false
  private _attenuationDb: number | null = null
  private _onTimeUpdate: EngineTimeListener | null = null
  private _onEnded: EngineStateListener | null = null
  private _onLoadStart: EngineStateListener | null = null
  private _onCanPlay: EngineStateListener | null = null
  private _onError: EngineErrorListener | null = null
  private _onPlay: EngineStateListener | null = null
  private _onPlaying: EngineStateListener | null = null
  private _onPause: EngineStateListener | null = null
  private _onListening: ((signal: ListeningSignal, state: PlayerEngineState) => void) | null = null

  private _handlers: Record<string, EventListener>

  constructor() {
    this.audio = createAudioElement()
    this.preloadAudio = createAudioElement()
    this._handlers = {
      timeupdate: () => {
        this._onListening?.('sample', this.getState())
        if (this._onTimeUpdate) this._onTimeUpdate(this.audio.currentTime)
      },
      ended: () => {
        this._onListening?.('end', this.getState())
        if (this._onEnded) this._onEnded(this.getState())
      },
      loadstart: () => {
        this._onListening?.('reset', this.getState())
        if (this._onLoadStart) this._onLoadStart(this.getState())
      },
      canplay: () => {
        if (this._onCanPlay) this._onCanPlay(this.getState())
      },
      error: (event: Event) => {
        this._onListening?.('suspend', this.getState())
        if (this._onError) this._onError(this.getErrorState(event))
      },
      play: () => {
        if (this._onPlay) this._onPlay(this.getState())
      },
      pause: () => {
        this._onListening?.('suspend', this.getState())
        if (this._onPause) this._onPause(this.getState())
      },
      // `play` 只代表 paused=false，不代表音频真的开始出声。
      // `playing` 才是缓冲结束/恢复播放的可靠信号：在这里同步 ready，
      // 让 PlayerState 清掉 loading，避免“已经响了但 UI 还在载入”。
      playing: () => {
        this._onPlaying?.(this.getState())
        this._onListening?.('resume', this.getState())
        if (this.audio.readyState >= 3) this._onCanPlay?.(this.getState())
      },
      // waiting 是播放中的再缓冲，不会重新触发 loadstart；显式转成 loading，
      // 下一次 playing/canplay 会把状态收回来。
      waiting: () => {
        this._onListening?.('suspend', this.getState())
        if (!this.audio.paused) this._onLoadStart?.(this.getState())
      },
      seeking: () => this._onListening?.('reset', this.getState()),
      seeked: () => {
        if (!this.audio.paused && this.audio.readyState >= 3) this._onListening?.('resume', this.getState())
      },
    }

    this._bindActiveAudio(this.audio)
  }

  private _bindActiveAudio(audio: HTMLAudioElement): void {
    Object.entries(this._handlers).forEach(([event, handler]) => {
      audio.addEventListener(event, handler)
    })
  }

  private _unbindActiveAudio(audio: HTMLAudioElement): void {
    Object.entries(this._handlers).forEach(([event, handler]) => {
      audio.removeEventListener(event, handler)
    })
  }

  private _resetAudio(audio: HTMLAudioElement): void {
    audio.pause()
    audio.removeAttribute('src')
    audio.load()
  }

  /** 后台预加载一首歌的音频到隐藏元素（不播放） */
  preload(url: string): void {
    if (!url) return
    const u = String(url).trim()
    if (!u || u === this.preloadedUrl || u === this.currentUrl) return
    this.cancelPreload()
    this.preloadedUrl = u
    this.preloadAudio.src = u
    this.preloadAudio.load()
  }

  /** Prepare a candidate off the active audio element. Failed/cancelled probes never stop playback. */
  async prepareSource(urls: readonly string[], signal: AbortSignal): Promise<string | null> {
    for (const url of urls) {
      if (signal.aborted) return null
      if (url === this.currentUrl && !this.audio.error && this.audio.readyState >= 3) return url
      this.preload(url)
      const candidate = this.preloadAudio
      const ready = await new Promise<boolean>(resolve => {
        let settled = false
        const finish = (ok: boolean) => {
          if (settled) return
          settled = true
          clearTimeout(timer)
          candidate.removeEventListener('canplay', onReady)
          candidate.removeEventListener('error', onError)
          signal.removeEventListener('abort', onError)
          resolve(ok && !signal.aborted && candidate === this.preloadAudio && this.preloadedUrl === url)
        }
        const onReady = () => finish(candidate.readyState >= 3 && !candidate.error)
        const onError = () => finish(false)
        const timer = setTimeout(onError, 12000)
        candidate.addEventListener('canplay', onReady)
        candidate.addEventListener('error', onError)
        signal.addEventListener('abort', onError, { once: true })
        if (signal.aborted || candidate.error) onError()
        else if (candidate.readyState >= 3) onReady()
      })
      if (ready) return url
      if (candidate === this.preloadAudio && this.preloadedUrl === url) this.cancelPreload()
    }
    return null
  }

  /** 取消预加载并释放资源 */
  cancelPreload(): void {
    this.preloadedUrl = ''
    this._resetAudio(this.preloadAudio)
  }

  /** 交换主播放器与预加载器：预加载的音频变为当前播放 */
  swapToPreloaded(): boolean {
    if (!this.preloadedUrl) return false
    this._onListening?.('reset', this.getState())
    const oldAudio = this.audio

    this._unbindActiveAudio(oldAudio)
    this.audio = this.preloadAudio
    this.currentUrl = this.preloadedUrl
    this.preloadAudio = oldAudio
    this.preloadedUrl = ''
    this._bindActiveAudio(this.audio)
    this._applyVolume()

    // 清理旧主播放器，让它成为新的隐藏预加载器
    this._resetAudio(this.preloadAudio)
    this._onListening?.('source', this.getState())
    return true
  }

  /** 预加载的 URL（用于 playTrack 判断命中） */
  get preloadedSrc(): string { return this.preloadedUrl }

  getState(): PlayerEngineState {
    return {
      src: this.audio.currentSrc || this.audio.src || this.currentUrl,
      currentTime: this.audio.currentTime,
      duration: this.audio.duration || 0,
      ended: this.audio.ended,
      networkState: this.audio.networkState,
      readyState: this.audio.readyState,
      paused: this.audio.paused,
    }
  }

  getErrorState(event: Event): PlayerEngineErrorState {
    const error = this.audio.error
    return {
      ...this.getState(),
      event,
      code: error?.code || 0,
      message: error?.message || '',
      codecSupport: getCodecSupport(this.audio),
    }
  }

  load(url: string, attenuationDb: number | null = null): void {
    if (!url) return
    const nextUrl = String(url).trim()
    if (!nextUrl) return
    this._attenuationDb = typeof attenuationDb === 'number' && Number.isFinite(attenuationDb) && attenuationDb >= -24 && attenuationDb <= 0 ? attenuationDb : null
    // 重复下发同一 URL：直接返回，避免打断当前播放
    if (nextUrl === this.currentUrl && !this.audio.error) { this._applyVolume(); this._onListening?.('source', this.getState()); return }
    this._onListening?.('reset', this.getState())
    // 如果是预加载命中，直接 swap（swap 前会检查健康状态）
    if (this.preloadedUrl && this.preloadedUrl === nextUrl) {
      if (this._isPreloadHealthy()) {
        this.swapToPreloaded()
        if (this.audio.readyState >= 3) this._onCanPlay?.(this.getState())
        return
      }
      // 预加载损坏：丢弃预加载，走普通 load
      this.cancelPreload()
    }
    if (this.currentUrl && (this.currentUrl !== nextUrl || this.audio.error)) {
      this._resetAudio(this.audio)
    }
    // 加载新 URL 时清理过期的预加载，避免后续 load 命中失效的 preloadedUrl
    if (this.preloadedUrl && this.preloadedUrl !== nextUrl) {
      this.cancelPreload()
    }
    this.currentUrl = nextUrl
    this._applyVolume()
    this.audio.src = nextUrl
    this.audio.load()
    this._onListening?.('source', this.getState())
  }

  /** 判断预加载元素是否可用于 swap（无 error、metadata 已加载） */
  private _isPreloadHealthy(): boolean {
    // HAVE_METADATA=1；error 非空表示加载已失败
    return !this.preloadAudio.error && this.preloadAudio.readyState >= 1
  }

  play(): Promise<void> {
    return this.audio.play()
  }

  pause(): void {
    this.audio.pause()
  }

  toggle(): Promise<void> | void {
    if (this.audio.paused) return this.play()
    this.pause()
  }

  seek(time: number): void {
    if (!Number.isFinite(time)) return
    this._onListening?.('reset', this.getState())
    this.audio.currentTime = Math.max(0, time)
  }

  setVolume(v: number): void {
    if (!Number.isFinite(v)) return
    this._userVolume = Math.max(0, Math.min(1, v))
    this._applyVolume()
  }

  setLoudnessAdjustment(enabled: boolean, attenuationDb: number | null): void {
    this._loudnessEnabled = enabled
    this._attenuationDb = typeof attenuationDb === 'number' && Number.isFinite(attenuationDb) && attenuationDb >= -24 && attenuationDb <= 0 ? attenuationDb : null
    this._applyVolume()
  }

  setLoudnessEnabled(enabled: boolean): void {
    this._loudnessEnabled = enabled
    this._applyVolume()
  }

  setSourceAttenuation(attenuationDb: number | null): void {
    this._attenuationDb = typeof attenuationDb === 'number' && Number.isFinite(attenuationDb) && attenuationDb >= -24 && attenuationDb <= 0 ? attenuationDb : null
    this._applyVolume()
  }

  private _applyVolume(): void {
    this.audio.volume = this._userVolume * (this._loudnessEnabled && this._attenuationDb !== null ? attenuationFactor(this._attenuationDb) : 1)
  }

  get volume(): number { return this._userVolume }
  get currentTime(): number { return this.audio.currentTime }
  get duration(): number { return this.audio.duration || 0 }
  get paused(): boolean { return this.audio.paused }
  get src(): string { return this.audio.src }

  // ponytail: 每个事件只有一个回调槽 —— 重复调用 onX 会静默覆盖前一个。
  // 目前唯一的消费者是 PlayerState，够用。如果将来有第二个模块要监听
  // engine 事件，改成数组订阅 + _emit()，别在两处各调一次 onX。
  // ponytail: 每个事件只有一个回调槽，重复调用 onXxx 会静默覆盖前一个。
  // 已知上限：只允许单一消费者（目前是 PlayerState）。若将来有第二个模块要监听
  // 播放事件，必须先把这些槽改成订阅者数组 + _emit，否则又会出现覆盖 bug。
  onTimeUpdate(fn: EngineTimeListener): void { this._onTimeUpdate = fn }
  onEnded(fn: EngineStateListener): void { this._onEnded = fn }
  onLoadStart(fn: EngineStateListener): void { this._onLoadStart = fn }
  onCanPlay(fn: EngineStateListener): void { this._onCanPlay = fn }
  onError(fn: EngineErrorListener): void { this._onError = fn }
  onPlay(fn: EngineStateListener): void { this._onPlay = fn }
  onPlaying(fn: EngineStateListener): void { this._onPlaying = fn }
  onPause(fn: EngineStateListener): void { this._onPause = fn }
  onListening(fn: (signal: ListeningSignal, state: PlayerEngineState) => void): void { this._onListening = fn }

  destroy(): void {
    this.pause()
    this.cancelPreload()
    this._unbindActiveAudio(this.audio)
    this._resetAudio(this.audio)
    this.currentUrl = ''
    this._onTimeUpdate = null
    this._onEnded = null
    this._onLoadStart = null
    this._onCanPlay = null
    this._onError = null
    this._onPlay = null
    this._onPlaying = null
    this._onPause = null
    this._onListening = null
  }
}

export const engine: PlayerEngine = isAndroidRuntime() ? new AndroidEngine() : new AudioEngine()
