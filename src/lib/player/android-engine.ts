import { invoke, addPluginListener } from '@tauri-apps/api/core'
import type { AudioSourceSwitch, PlayerEngine, PlayerEngineState, EngineTimeListener, EngineStateListener, EngineErrorListener, ListeningSignal, PlayMode, QualityLevel } from '../types/player.ts'
import type { CompactTrack } from './queue.ts'
import { androidPosition, androidStateReconcileInterval, parseAndroidState, type AndroidPlaybackState } from './android-state.ts'
import { apiSession } from '../api/session.ts'
import { getStorage, setStorage } from '../utils/storage.ts'
import { nativeLyricKey, nativeLyricPayload } from './native-lyrics.ts'
import { createNativeQueueGate } from './native-queue-gate.ts'

export const androidCommand = <T = unknown>(action: string, data: unknown = {}): Promise<T> => invoke<T>('plugin:zt-player|execute', { payload: { action, data } })

export class AndroidEngine implements PlayerEngine {
  readonly native = true
  private snapshot: AndroidPlaybackState = { anchorPosition: 0, anchorTimestamp: Date.now(), playbackSpeed: 1, duration: 0, playing: false, loading: false, ended: false, index: -1, volume: .8, mode: 'list', error: '', tracks: [] }
  private connecting: Promise<void> | undefined
  private listener: { unregister: () => Promise<void> } | undefined
  private destroyed = false
  private pending: Promise<unknown> = Promise.resolve()
  private progressTimer: ReturnType<typeof setInterval> | undefined
  private journalTimer: ReturnType<typeof setInterval> | undefined
  private syncingJournal = false
  private sources = new Map<string, string>()
  private lyricGeneration = 0
  private lyricKey = ''
  private lyricPending = false
  private lyricRetryAt = 0
  private queueGate = createNativeQueueGate()
  private sourceSequence = 0
  private lastStateReconcileAt = 0
  private stateReconcilePending = false
  private reconcileUntil = 0
  private handlers: {
    time?: EngineTimeListener; ended?: EngineStateListener; load?: EngineStateListener; ready?: EngineStateListener
    error?: EngineErrorListener; play?: EngineStateListener; pause?: EngineStateListener
    state?: (state: AndroidPlaybackState) => void
  } = {}

  connect(): Promise<void> {
    return this.connecting ??= (async () => {
      await androidCommand('startupTrace')
      this.listener = await addPluginListener<unknown>('zt-player', 'state', value => { if (!this.destroyed) this.accept(value) })
      if (this.destroyed) { await this.listener.unregister(); return }
      const state = await androidCommand('state')
      if (this.destroyed) { await this.listener?.unregister(); return }
      this.accept(state)
      performance.mark('ztmusic:android-state-restored')
      this.lastStateReconcileAt = Date.now()
      this.progressTimer = setInterval(() => {
        if (document.hidden) return
        if (this.snapshot.playing) this.handlers.time?.(this.currentTime)
        const now = Date.now()
        const interval = androidStateReconcileInterval(this.snapshot, now, this.reconcileUntil)
        if (now - this.lastStateReconcileAt >= interval) void this.reconcileNativeState(now)
      }, 250)
      this.journalTimer = setInterval(() => { if (!document.hidden) void this.syncJournal() }, 10000)
      document.addEventListener('visibilitychange', this.visibility)
      window.addEventListener('ztmusic:lyrics-changed', this.lyricsChanged)
      void this.syncJournal()
    })().catch(async error => {
      await this.listener?.unregister().catch(() => {})
      this.listener = undefined
      this.connecting = undefined
      throw error
    })
  }

  private visibility = () => {
    if (!document.hidden) {
      this.lastStateReconcileAt = 0
      void this.reconcileNativeState()
      void this.syncJournal()
    }
  }

  private markStateUnsettled(duration = 5000): void {
    this.reconcileUntil = Math.max(this.reconcileUntil, Date.now() + duration)
    this.lastStateReconcileAt = 0
  }

  private async reconcileNativeState(now = Date.now()): Promise<void> {
    if (this.destroyed || document.hidden || this.stateReconcilePending) return
    this.stateReconcilePending = true
    this.lastStateReconcileAt = now
    try {
      await this.command('state', {}, false).catch(() => {})
    } finally {
      this.stateReconcilePending = false
    }
  }

  private accept(value: unknown): void {
    const previous = this.snapshot
    const state = parseAndroidState(value)
    if (state.revision != null && previous.revision != null && state.revision < previous.revision) return
    this.snapshot = state
    this.syncLyrics()
    if (state.playing && !state.loading) this.reconcileUntil = 0
    if (state.queueRevision === undefined || state.queueRevision !== previous.queueRevision) {
      for (const track of state.tracks) if (track.nativeUri) this.sources.set(`${String(track.source)}:${String(track.id)}`, track.nativeUri)
    }
    this.handlers.state?.(state)
    const engineState = this.getState()
    this.handlers.time?.(this.currentTime)
    if (state.loading && !previous.loading) this.handlers.load?.(engineState)
    if (!state.loading && (previous.loading || state.duration !== previous.duration)) this.handlers.ready?.(engineState)
    if (state.playing !== previous.playing) (state.playing ? this.handlers.play : this.handlers.pause)?.(engineState)
    if (state.ended && !previous.ended) this.handlers.ended?.(engineState)
    if (state.error && state.error !== previous.error) this.reportError(new Error(state.error))
  }

  private lyricsChanged = (event: Event): void => {
    const key = (event as CustomEvent<string>).detail
    const track = this.snapshot.tracks[this.snapshot.index]
    if (!track) return
    if (key !== nativeLyricKey(track.source, track.id)) return
    const version = ++this.lyricGeneration
    this.lyricPending = true
    void androidCommand('lyricsInvalidate', { key }).catch(() => {}).finally(() => {
      if (this.destroyed || version !== this.lyricGeneration) return
      this.lyricPending = false
      this.lyricRetryAt = 0
      this.syncLyrics()
    })
  }

  private syncLyrics(): void {
    const state = this.snapshot
    const track = state.tracks[state.index]
    const source = String(track?.source ?? 'online')
    const key = track && (state.bluetoothLyricsEnabled || state.overlayEnabled) ? nativeLyricKey(source, track.id) : ''
    if (key !== this.lyricKey) {
      this.lyricKey = key
      this.lyricGeneration++
      this.lyricPending = false
      this.lyricRetryAt = 0
    }
    if (!track || !key || this.lyricPending || Date.now() < this.lyricRetryAt || this.destroyed) return
    if (!state.playing && !state.loading && document.hidden) return
    const version = this.lyricGeneration
    this.lyricPending = true
    void (async () => {
      const { resolveLyrics, getLyricOffset } = await import('../services/lyrics/resolver.ts')
      const target = { source, id: track.id, title: track.name, artist: track.ar.map(a => a.name).join(' / '), durationMs: track.dt }
      const result = await resolveLyrics(target)
      const offset = await getLyricOffset(target)
      if (this.destroyed || version !== this.lyricGeneration) return
      const data = nativeLyricPayload(key, result.lines, offset, result.instrumental)
      const response = await androidCommand<{ accepted: boolean }>('lyricsSync', data)
      if (version === this.lyricGeneration) this.lyricRetryAt = response.accepted
        ? (data.lines.length || result.instrumental ? Number.POSITIVE_INFINITY : Date.now() + 60000)
        : Date.now() + 5000
    })().catch(() => {
      if (version === this.lyricGeneration) this.lyricRetryAt = Date.now() + 5000
    }).finally(() => {
      if (version === this.lyricGeneration) this.lyricPending = false
    })
  }

  private reportError(error: unknown): void {
    this.handlers.error?.({ ...this.getState(), event: new Event('error'), code: 4, message: error instanceof Error ? error.message : 'Native playback failed', codecSupport: { mp3: 'native', aac: 'native', mp4: 'native', flac: 'native' } })
  }

  command(action: string, data: unknown = {}, reportFailure = true, guard?: { current: () => boolean; prepare: () => void }): Promise<void> {
    if (action === 'switchSource' || action === 'start' || action === 'play' || action === 'next' || action === 'previous' || action === 'seek') {
      this.markStateUnsettled()
    }
    const current = () => !this.destroyed && (!guard || guard.current())
    const result = this.pending.then(async () => {
      if (!current()) return
      await this.connect()
      if (!current()) return
      guard?.prepare()
      const response = await androidCommand(action, data)
      if (!this.destroyed) this.accept(response)
    })
    this.pending = result.catch(error => { if (reportFailure && current()) this.reportError(error) })
    return result
  }

  async setQueue(tracks: readonly CompactTrack[], index: number, play: boolean, options: { mode: PlayMode; quality: QualityLevel; position?: number }): Promise<void> {
    const version = this.queueGate.begin(play)
    const current = () => !this.destroyed && this.queueGate.isCurrent(version)
    try {
      const nativeTracks = tracks.map(track => ({ ...track, nativeUri: track.source === 'local' || track.source === 'webdav' ? '' : track.source === 'bilibili' ? `ztmusic://bili/${track.id}` : `ztmusic://song/${track.id}` }))
      for (const track of nativeTracks) {
        if (track.nativeUri) continue
        const sourceKey = `${String(track.source)}:${String(track.id)}`
        // 缓存键包含 source，避免不同来源的同一数值 ID 共用 native-audio 文件。
        const key = [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(sourceKey)))].map(byte => byte.toString(16).padStart(2, '0')).join('')
        if (!current()) return
        track.nativeUri = `ztmusic://local/${key}`
        if (!this.sources.has(sourceKey)) {
          const status = await androidCommand<{ exists: boolean }>('cacheStatus', { key })
          if (!current()) return
          if (!status.exists) {
            const url = track.source === 'webdav'
              ? await (await import('../local-music/webdav.ts')).getWebDavPlayableUrl(track)
              : await (await import('../local-music/storage.ts')).getLocalPlayableUrl(track.localId || track.id)
            if (!current()) return
            const blob = await (await fetch(url)).blob()
            if (!current()) return
            for (let offset = 0; offset < blob.size; offset += 1024 * 1024) {
              if (!current()) return
              const bytes = new Uint8Array(await blob.slice(offset, offset + 1024 * 1024).arrayBuffer())
              if (!current()) return
              const chunks: string[] = []
              for (let start = 0; start < bytes.length; start += 8192) chunks.push(String.fromCharCode(...bytes.subarray(start, start + 8192)))
              await androidCommand('cacheChunk', { key, offset, bytes: btoa(chunks.join('')), last: offset + bytes.length >= blob.size })
            }
          }
          if (!current()) return
          this.sources.set(sourceKey, track.nativeUri)
        }
      }
      if (!current()) return
      const data = { tracks: nativeTracks, index: Math.max(0, index), base: apiSession.getBase(), cookie: apiSession.getCookie(), quality: options.quality, mode: options.mode, position: (options.position ?? 0) * 1000, playWhenReady: play }
      await this.command(play ? 'start' : 'queue', data, true, { current, prepare: () => { if (play) data.playWhenReady = this.queueGate.dispatch(version) ?? false } })
    } catch (error) { if (current()) throw error }
    finally { this.queueGate.finish(version) }
  }

  async switchSource(request: AudioSourceSwitch): Promise<void> {
    const token = Date.now().toString(36) + '-' + (++this.sourceSequence).toString(36) + '-' + Math.random().toString(36).slice(2)
    await this.command('switchSource', { ...request, token }, false)
    const deadline = Date.now() + 22000
    while (!this.destroyed && Date.now() < deadline) {
      const state = this.snapshot
      if (state.index !== request.index || String(state.tracks[state.index]?.id) !== request.id) throw new Error('曲目已切换')
      if (state.sourceSwitchToken === token) {
        if (state.sourceSwitchStatus === 'success') return
        if (state.sourceSwitchStatus === 'failed' || state.sourceSwitchStatus === 'cancelled') throw new Error(state.audioSourceNotice || '音源切换失败')
      } else if (state.sourceSwitchToken) throw new Error('音源切换已被替代')
      await new Promise<void>(resolve => setTimeout(resolve, 400))
      await this.command('state', {}, false)
    }
    throw new Error('音源切换未得到确认')
  }

  onNativeState(listener: (state: AndroidPlaybackState) => void): void { this.handlers.state = listener }

  private async syncJournal(): Promise<void> {
    if (this.syncingJournal || this.destroyed) return
    this.syncingJournal = true
    try {
      const { importNativeListening, reportNativeScrobble } = await import('../services/listening-recorder.ts')
      let cursor = Number(getStorage('native_listening_cursor', '0')) || 0
      while (!this.destroyed) {
        const result = await androidCommand<{ cursor: number; rows: unknown[]; cloudSyncFailed?: boolean }>('journal', { cursor })
        if (!Number.isFinite(result.cursor) || result.cursor < cursor || !Array.isArray(result.rows)) throw new Error('Invalid native listening journal')
        await importNativeListening(result.rows)
        reportNativeScrobble(result.cloudSyncFailed === true)
        setStorage('native_listening_cursor', result.cursor)
        if (result.rows.length < 500 || result.cursor === cursor) break
        cursor = result.cursor
      }
    } catch (error) { console.warn('[Media3] listening journal sync failed', error instanceof Error ? error.message : 'unknown') }
    finally { this.syncingJournal = false }
  }

  getState(): PlayerEngineState { return { src: this.src, currentTime: this.currentTime, duration: this.duration, ended: this.snapshot.ended, networkState: this.snapshot.loading ? 2 : 1, readyState: this.snapshot.loading ? 2 : 4, paused: this.paused } }
  get currentTime(): number { return androidPosition(this.snapshot) }
  get duration(): number { return this.snapshot.duration / 1000 }
  get paused(): boolean { return !this.snapshot.playing }
  get src(): string { return this.snapshot.tracks[this.snapshot.index]?.nativeUri || '' }
  get preloadedSrc(): string { return '' }
  load(): void { throw new Error('Native sources must be loaded through the service queue') }
  play(): Promise<void> { return this.queueGate.setIntent(true) ? Promise.resolve() : this.command('play') }
  pause(): void { this.queueGate.setIntent(false); void this.command('pause').catch(() => {}) }
  toggle(): Promise<void> {
    if (!(this.snapshot.playWhenReady ?? this.snapshot.playing)) return this.play()
    this.pause(); return Promise.resolve()
  }
  seek(position: number): void { if (Number.isFinite(position)) void this.command('seek', { position: Math.max(0, position) * 1000 }).catch(() => {}) }
  setVolume(volume: number): void { if (Number.isFinite(volume)) void this.command('volume', { volume }).catch(() => {}) }
  setLoudnessEnabled(enabled: boolean): Promise<void> { return this.command('loudness', { enabled }) }
  setMode(mode: PlayMode): void { void this.command('mode', { mode }).catch(() => {}) }
  next(): void { void this.command('next').catch(() => {}) }
  previous(): void { void this.command('previous').catch(() => {}) }
  preload(): void {}
  cancelPreload(): void {}
  swapToPreloaded(): boolean { return false }
  onTimeUpdate(listener: EngineTimeListener): void { this.handlers.time = listener }
  onEnded(listener: EngineStateListener): void { this.handlers.ended = listener }
  onLoadStart(listener: EngineStateListener): void { this.handlers.load = listener }
  onCanPlay(listener: EngineStateListener): void { this.handlers.ready = listener }
  onError(listener: EngineErrorListener): void { this.handlers.error = listener }
  onPlay(listener: EngineStateListener): void { this.handlers.play = listener }
  onPause(listener: EngineStateListener): void { this.handlers.pause = listener }
  onListening(_listener: (signal: ListeningSignal, state: PlayerEngineState) => void): void {}

  destroy(): void {
    this.destroyed = true; this.queueGate.invalidate(); this.lyricGeneration++
    window.removeEventListener('ztmusic:lyrics-changed', this.lyricsChanged)
    clearInterval(this.progressTimer); clearInterval(this.journalTimer)
    document.removeEventListener('visibilitychange', this.visibility)
    void this.listener?.unregister()
    this.handlers = {}
  }
}
