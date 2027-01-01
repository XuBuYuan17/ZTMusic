<script lang="ts">
  import { onDestroy, tick, untrack } from 'svelte'
  import { fly } from 'svelte/transition'
  import type { Snippet } from 'svelte'
  import type { DisplayLyricLine } from '../services/lyrics-loader.ts'
  import { playerSurfaceGesture, type PlayerGestureController } from '../player-motion/gesture.ts'
  import { player } from '../stores/player.svelte.ts'
  import { getStartupTrack } from '../app/startup-track.ts'
  import { coverUrl, preloadCover, progressiveCover } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'
  import LoadingIndicator from './LoadingIndicator.svelte'
  import { engine } from '../player/engine.ts'
  import { miniTrackPreview } from '../player/mini-track-preview.ts'
  import { interpolatePlaybackTime, progressPercent } from '../player/progress-motion.ts'
  import { isHibernated, onHibernationChange } from '../app/idle-hibernation.ts'
  import { PLAYBACK } from '../utils/constants.ts'

  let { controller, onOpenSheet, onToggleQueue, showQueuePanel = false, desktop = false, morphHidden = false, lyric, showLyricTranslation = false, beforePlay, afterPlay }: {
    controller: PlayerGestureController
    onOpenSheet: (origin: Element) => void
    onToggleQueue: () => void
    showQueuePanel?: boolean
    desktop?: boolean
    morphHidden?: boolean
    lyric?: DisplayLyricLine
    showLyricTranslation?: boolean
    beforePlay?: Snippet
    afterPlay?: Snippet
  } = $props()
  let artwork = $state<HTMLElement>()
  let coverFailed = $state(false)
  let swipeX = $state(0)
  let draggingTrack = $state(false)
  let switchingTrack = $state(false)
  let trackDirection = $state(1)
  let switchTimer: ReturnType<typeof setTimeout> | null = null
  let disposed = false
  let previewDirection = $derived<1 | -1>(swipeX < 0 ? 1 : -1)
  let previewProgress = $derived(Math.min(1, Math.abs(swipeX) / 56))
  let previewTrack = $derived(miniTrackPreview(player.queue, player.queueIndex, player.id, player.mode, player.shuffleState, engine.native === true, previewDirection))
  let previewArtist = $derived(previewTrack?.ar.map(artist => artist.name).filter(Boolean).join(' / ') || '')
  let initialTrack = $derived(getStartupTrack(player))
  let coverSource = $derived(player.cover || initialTrack?.picUrl || '')
  let title = $derived(player.title || initialTrack?.name || '未在播放')
  let cover = $derived(coverUrl(coverSource, 88))
  // Android native state can briefly report loading=true after playback is already active.
  // Once playing=true, playback is the stronger UI truth and the mini player must not
  // remain stuck on “正在载入…”.
  let playbackLoading = $derived(player.loading && !player.playing)
  let status = $derived(player.error || (player.webdavDownloading
    ? `正在下载 ${player.webdavDownloading.name}${player.webdavDownloading.percent >= 0 ? ` ${player.webdavDownloading.percent}%` : ''}`
    : playbackLoading ? '正在载入…' : ''))
  $effect(() => { cover; coverFailed = false })
  $effect(() => {
    const source = coverSource
    if (!source || typeof document === 'undefined' || !document.documentElement.classList.contains('mobile-runtime')) return
    void preloadCover(source, 400)
  })
  $effect(() => {
    const root = document.documentElement
    root.classList.add('has-player-bar')
    return () => root.classList.remove('has-player-bar')
  })
  let artist = $derived(player.artist || (player.currentTrack ?? initialTrack)?.ar.map(item => item.name).filter(Boolean).join(' / ') || '')
  let duration = $derived(player.duration || (initialTrack?.dt || 0) / 1000)
  let seekEl = $state<HTMLDivElement | null>(null)
  let fillEl = $state<HTMLElement | null>(null)
  let thumbTrackEl = $state<HTMLElement | null>(null)
  let seekPointer = $state<number | null>(null)
  let seekRect: { left: number; width: number } | null = null
  let clockTime = $state(untrack(() => Math.max(0, Number.isFinite(player.currentTime) ? Math.floor(player.currentTime) : 0)))
  let reduced = $state(typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia('(prefers-reduced-motion: reduce)').matches)
  let baseTime = 0
  let baseAt = 0
  let latestTime = 0

  function applySeek(percent: number): void {
    const ratio = Math.max(0, Math.min(1, percent / 100))
    if (fillEl) fillEl.style.transform = `scaleX(${ratio})`
    if (thumbTrackEl) thumbTrackEl.style.transform = `translate3d(${ratio * 100}%, 0, 0)`
  }
  function currentSeekTime(): number {
    return Number.isFinite(player.currentTime) ? Math.max(0, Math.min(duration || 0, player.currentTime)) : 0
  }
  $effect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return
    const media = window.matchMedia('(prefers-reduced-motion: reduce)')
    const update = () => { reduced = media.matches }
    update()
    media.addEventListener('change', update)
    return () => media.removeEventListener('change', update)
  })
  $effect(() => {
    const next = currentSeekTime()
    latestTime = next
    if (seekPointer !== null) return
    baseTime = next
    baseAt = performance.now()
    if (!player.playing || reduced) {
      clockTime = Math.floor(next)
      applySeek(progressPercent(next, duration))
    }
  })
  $effect(() => {
    if (morphHidden) return
    if (typeof window === 'undefined' || reduced || !player.playing || !Number.isFinite(duration) || duration <= 0 || seekPointer !== null) return
    let frame = 0
    let lastSecond = -1
    let lastPaint = 0
    const render = (now: number) => {
      const next = interpolatePlaybackTime(baseTime, now - baseAt, true, duration)
      applySeek(progressPercent(next, duration))
      const second = Math.floor(next)
      if (second !== lastSecond) { lastSecond = second; clockTime = second }
    }
    const loop = () => {
      frame = 0
      if (isHibernated()) return
      const now = performance.now()
      // 迷你条整轨每秒只推进几个像素，逐帧写 transform 会连带整屏 backdrop 每帧重光栅
      if (now - lastPaint >= PLAYBACK.PROGRESS_PAINT_INTERVAL) { lastPaint = now; render(now) }
      frame = requestAnimationFrame(loop)
    }
    if (desktop && !isHibernated()) {
      const resumed = untrack(() => currentSeekTime())
      baseTime = resumed
      baseAt = performance.now()
      latestTime = resumed
      clockTime = Math.floor(resumed)
      applySeek(progressPercent(resumed, duration))
    }
    const gate = () => {
      if (frame && isHibernated()) { cancelAnimationFrame(frame); frame = 0; return }
      if (frame || isHibernated()) return
      // 停机期间 rAF 冻结，baseAt 已过期，重启前必须按挂钟补算一次进度
      const resumed = interpolatePlaybackTime(baseTime, performance.now() - baseAt, true, duration)
      baseTime = resumed
      baseAt = performance.now()
      latestTime = resumed
      clockTime = Math.floor(resumed)
      applySeek(progressPercent(resumed, duration))
      lastPaint = 0
      frame = requestAnimationFrame(loop)
    }
    const wake = onHibernationChange(gate)
    gate()
    return () => {
      if (frame) cancelAnimationFrame(frame)
      wake()
    }
  })

  function seekTimeAt(clientX: number): number | null {
    if (!Number.isFinite(duration) || duration <= 0 || !seekRect || seekRect.width <= 0) return null
    return Math.max(0, Math.min(1, (clientX - seekRect.left) / seekRect.width)) * duration
  }
  function previewSeek(clientX: number): void {
    const next = seekTimeAt(clientX)
    if (next === null) return
    latestTime = next
    applySeek(progressPercent(next, duration))
    clockTime = Math.floor(next)
  }
  function seekDown(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    if (!Number.isFinite(duration) || duration <= 0 || event.button !== 0 || !event.isPrimary) return
    event.preventDefault()
    event.stopPropagation()
    event.currentTarget.focus({ preventScroll: true })
    seekRect = seekEl?.getBoundingClientRect() ?? null
    seekPointer = event.pointerId
    try { event.currentTarget.setPointerCapture(event.pointerId) } catch {}
    previewSeek(event.clientX)
  }
  function seekMove(event: PointerEvent): void {
    if (seekPointer !== event.pointerId) return
    event.preventDefault()
    event.stopPropagation()
    previewSeek(event.clientX)
  }
  function seekUp(event: PointerEvent, commit: boolean): void {
    if (seekPointer !== event.pointerId) return
    event.stopPropagation()
    const next = commit ? seekTimeAt(event.clientX) : null
    seekPointer = null
    seekRect = null
    if (next === null) return
    player.seek(next)
    applySeek(progressPercent(next, duration))
    clockTime = Math.floor(next)
  }
  function seekKey(event: KeyboardEvent): void {
    if (!Number.isFinite(duration) || duration <= 0) return
    const seekTime = currentSeekTime()
    let next: number
    if (event.key === 'ArrowLeft' || event.key === 'ArrowDown') next = seekTime - 5
    else if (event.key === 'ArrowRight' || event.key === 'ArrowUp') next = seekTime + 5
    else if (event.key === 'Home') next = 0
    else if (event.key === 'End') next = duration
    else return
    event.preventDefault()
    event.stopPropagation()
    player.seek(Math.max(0, Math.min(duration, next)))
  }
  $effect(() => { player.id; seekPointer = null; seekRect = null })

  function switchTrack(direction: 1 | -1) {
    if (switchingTrack || !player.id) return
    switchingTrack = true
    trackDirection = direction
    swipeX = direction > 0 ? -72 : 72
    const currentId = player.id
    const queueRevision = player.queueRevision
    const currentIndex = player.queueIndex
    const currentMode = player.mode
    const commit = async () => {
      switchTimer = null
      if (disposed) return
      if (player.id !== currentId || player.queueRevision !== queueRevision || player.queueIndex !== currentIndex || player.mode !== currentMode) { switchingTrack = false; swipeX = 0; return }
      if (direction > 0) player.next()
      else player.prev(false)
      await tick()
      if (disposed) return
      swipeX = direction > 0 ? 24 : -24
      switchingTrack = false
      requestAnimationFrame(() => { if (!disposed) swipeX = 0 })
    }
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) void commit()
    else switchTimer = setTimeout(() => void commit(), 120)
  }
  onDestroy(() => { disposed = true; if (switchTimer) clearTimeout(switchTimer) })
  function open() {
    if (player.id || initialTrack) onOpenSheet(artwork!)
  }
  function play(): void {
    if (player.id && player.error) player.retryPlayback()
    else if (player.id) player.togglePlay()
    else if (initialTrack) player.playTrack(initialTrack, 0)
  }
</script>

<div class="player-bar mini-player-surface" class:mobile-mini-player={!desktop} class:desktop-mini-player={desktop} role="group" aria-label="迷你播放器" aria-busy={playbackLoading} in:fly={{ y: 14, opacity: 0, duration: reduced ? 0 : 280 }} out:fly={{ y: 10, opacity: 0, duration: reduced ? 0 : 180 }}>
  <div class="mini-player-seek" class:dragging={seekPointer !== null}
    role="slider" aria-label="播放进度" aria-valuemin="0" aria-valuemax={Math.floor(Math.max(0, duration))}
    aria-valuenow={Math.floor(clockTime)} aria-disabled={duration <= 0} tabindex={duration > 0 ? 0 : -1}
    bind:this={seekEl} onpointerdown={seekDown} onpointermove={seekMove}
    onpointerup={(event) => seekUp(event, true)} onpointercancel={(event) => seekUp(event, false)}
    onlostpointercapture={(event) => seekUp(event, false)} onkeydown={seekKey}>
    <span class="mini-player-seek__fill" bind:this={fillEl}></span>
    {#if duration > 0}<span class="mini-player-seek__thumb-track" bind:this={thumbTrackEl}><span class="mini-player-seek__thumb"></span></span>{/if}
  </div>
  <button class="mini-player-open" class:dragging={draggingTrack} class:switching={switchingTrack} style={`--mini-track-x:${swipeX}px; --mini-preview-opacity:${previewProgress}; --mini-preview-x:${(previewDirection === 1 ? 1 : -1) * (1 - previewProgress) * 28}px; --mini-current-opacity:${Math.max(0, 1 - previewProgress * 2)}`} type="button" aria-label={`打开播放器：${title}`} disabled={!player.id && !initialTrack}
    onclick={open} use:playerSurfaceGesture={{ controller, opening: true, blocked: () => switchingTrack || (!player.id && !initialTrack),
      horizontal: (x) => { draggingTrack = x !== 0; swipeX = Math.max(-72, Math.min(72, x * .8)) },
      changeTrack: (direction) => { draggingTrack = false; void switchTrack(direction) } }}>
    <span class="mini-player-viewport">
      <span class="mini-player-current">
        {#key player.id}
          <span class="mini-player-track" in:fly={{ x: trackDirection * 22, opacity: 0, duration: reduced ? 0 : 190 }} out:fly={{ x: -trackDirection * 22, opacity: 0, duration: reduced ? 0 : 160 }}>
            <span class="mini-player-artwork lcd-artwork" class:lcd-artwork--empty={!cover || coverFailed} bind:this={artwork}>
              {#if cover && !coverFailed}<img class="lcd-artwork__img" use:progressiveCover={{ source: coverSource, size: 88 }} alt="" referrerpolicy="no-referrer" onerror={() => coverFailed = true} decoding="async" />
              {:else}<Icon name="music" size={22} />{/if}
            </span>
            <span class="mini-player-info">
              {#if lyric?.text && !status}
                {#key `${lyric.time}-${lyric.text}`}
                  <span class="lcd-meta__lyric-group">
                    <span class="lcd-meta__lyric">{lyric.text}</span>
                    {#if showLyricTranslation && lyric.translation && lyric.translation !== lyric.text}
                      <span class="lcd-meta__translation">{lyric.translation}</span>
                    {/if}
                  </span>
                {/key}
              {:else}
                <strong class="mini-player-title" class:error={!!player.error} aria-live={player.error || playbackLoading ? 'polite' : 'off'}>{status || title}</strong>
                {#if !status && artist}<small class="mini-player-artist">{artist}</small>{/if}
              {/if}
            </span>
          </span>
        {/key}
      </span>
      {#if (draggingTrack || switchingTrack) && swipeX !== 0}
        <span class="mini-player-preview" aria-hidden="true">
          <span class="mini-player-preview__art">{#if previewTrack?.picUrl}<img src={coverUrl(previewTrack.picUrl, 88)} alt="" referrerpolicy="no-referrer" decoding="async" />{:else}<Icon name="music" size={20} />{/if}</span>
          <span class="mini-player-preview__copy"><small>{previewDirection === 1 ? '下一首' : '上一首'}</small><strong>{previewTrack?.name || '松开切换'}</strong>{#if previewArtist}<span>{previewArtist}</span>{/if}</span>
        </span>
      {/if}
    </span>
  </button>
  {@render beforePlay?.()}
  <button class="mini-player-play" class:playing={player.playing} type="button" disabled={!player.id && !initialTrack} aria-label={player.error ? '重试播放' : playbackLoading ? '等待播放' : player.playing ? '暂停' : '播放'} aria-busy={playbackLoading} onclick={play}>
    {#if player.error}<Icon name="refresh" size={26} />
    {:else if playbackLoading}<LoadingIndicator size={22} />
    {:else}<span class="mini-player-play-icon" aria-hidden="true"><Icon name="play" size={28} fill="currentColor" /></span>
    <span class="mini-player-pause-icon" aria-hidden="true"><Icon name="pause" size={28} fill="currentColor" /></span>{/if}
  </button>
  {@render afterPlay?.()}
  <button class="mini-player-queue" class:active={showQueuePanel} type="button" disabled={!player.id} aria-label="播放列表" aria-expanded={showQueuePanel} onclick={onToggleQueue}><Icon name="queue" size={30} aria-hidden="true" /></button>
</div>

<style>
  .mini-player-seek {
    position: absolute;
    inset: 0 0 auto 0;
    z-index: 3;
    height: 2.5px;
    background: rgba(128, 128, 128, .18);
    cursor: pointer;
    touch-action: none;
    transition: height 160ms var(--ease-out);
  }
  :global(html.mobile-runtime) .mini-player-seek { transition: none; }
  .mini-player-seek:hover, .mini-player-seek:focus-visible, .mini-player-seek.dragging { height: 6px; }
  .mini-player-seek:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .mini-player-seek__fill { display: block; width: 100%; height: 100%; border-radius: 0 999px 999px 0; background: var(--accent); transform: scaleX(0); transform-origin: left center; will-change: transform; }
  .mini-player-seek__thumb-track { position: absolute; inset: 0; pointer-events: none; will-change: transform; }
  /* 同 ProgressBar：10Hz 写入 + 合成器插值，拖拽时关掉以保持跟手 */
  .mini-player-seek:not(.dragging) :is(.mini-player-seek__fill, .mini-player-seek__thumb-track) { transition: transform 100ms linear; }
  .mini-player-seek__thumb {
    position: absolute; left: 0; top: 50%; width: 8px; height: 8px; border-radius: 50%; background: var(--accent);
    transform: translate3d(-50%, -50%, 0); opacity: 0; pointer-events: none; transition: opacity 140ms ease;
  }
  .mini-player-seek:hover .mini-player-seek__thumb, .mini-player-seek:focus-visible .mini-player-seek__thumb, .mini-player-seek.dragging .mini-player-seek__thumb { opacity: 1; }
  .mini-player-open { position: relative; overflow: hidden; }
  .mini-player-viewport { position: relative; display: block; width: 100%; min-width: 0; height: 100%; overflow: hidden; }
  .mini-player-current, .mini-player-preview { position: absolute; inset: 0; display: flex; align-items: center; width: 100%; min-width: 0; }
  .mini-player-current { transform: translateX(var(--mini-track-x)); opacity: var(--mini-current-opacity); transition: transform 220ms cubic-bezier(.2,.7,.2,1), opacity 160ms ease; }
  .dragging .mini-player-current { transition: none; }
  .mini-player-preview { gap: 10px; opacity: var(--mini-preview-opacity); transform: translateX(var(--mini-preview-x)); pointer-events: none; }
  .mini-player-preview__art { flex: none; width: 44px; height: 44px; display: grid; place-items: center; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-elevated); color: var(--text-secondary); }
  .mini-player-preview__art img { width: 100%; height: 100%; object-fit: cover; }
  .mini-player-preview__copy { min-width: 0; display: grid; gap: 1px; }
  .mini-player-preview__copy :is(small, strong, span) { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .mini-player-preview__copy small { color: var(--accent); font-size: 10px; }
  .mini-player-preview__copy strong { font-size: 13px; line-height: 1.2; }
  .mini-player-preview__copy span { color: var(--text-secondary); font-size: 11px; }
  .mini-player-surface .mini-player-info .mini-player-artist { font-size: 12px; line-height: 16px; color: var(--text-secondary); }
  :global(html.mobile-runtime) :is(.mini-player-play, .mini-player-queue) { border-radius: 50%; transition: transform 180ms ease-out, background-color 180ms ease-out; }
  :global(html.mobile-runtime) :is(.mini-player-play, .mini-player-queue):global([data-mobile-pressed="control"]) { transform: scale(.92); background: rgba(128, 128, 128, .16); transition-duration: 80ms; }
  @media (prefers-reduced-motion: reduce) { :global(html.mobile-runtime) :is(.mini-player-play, .mini-player-queue):global([data-mobile-pressed="control"]) { transform: none; } }
  @media (prefers-reduced-motion: reduce) { .mini-player-current { transition: none; } }
</style>
