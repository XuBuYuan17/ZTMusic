<script lang="ts">
  import { getBooleanSetting, setBooleanSetting } from '../utils/settings.ts'
  import { untrack } from 'svelte'
  import { interpolatePlaybackTime, progressPercent } from '../player/progress-motion.ts'
  import { isHibernated, onHibernationChange } from '../app/idle-hibernation.ts'
  import { PLAYBACK } from '../utils/constants.ts'
  let { currentTime = 0, duration = 0, disabled = false, remaining = true, variant = 'desktop', trackKey = '', qualityLabel = '', playing = false, onseek }: {
    currentTime?: number
    duration?: number
    disabled?: boolean
    remaining?: boolean
    variant?: 'desktop' | 'mobile'
    trackKey?: string
    qualityLabel?: string
    playing?: boolean
    onseek?: (time: number) => void
  } = $props()

  let showRemaining = $state(untrack(() => getBooleanSetting('player_show_remaining', String(remaining))))
  function toggleTime() {
    showRemaining = !showRemaining
    setBooleanSetting('player_show_remaining', showRemaining)
  }
  let mobile = $derived(variant === 'mobile')
  let trackEl = $state<HTMLDivElement | null>(null)
  let fillEl = $state<HTMLElement | null>(null)
  let thumbTrackEl = $state<HTMLElement | null>(null)
  let pointer = $state<number | null>(null)
  let trackRect: { left: number; width: number } | null = null
  let dragPct = $state(0)
  let dragging = $derived(pointer !== null)
  let available = $derived(!disabled && Number.isFinite(duration) && duration > 0)
  let time = $derived(Number.isFinite(currentTime) ? Math.max(0, currentTime) : 0)
  let clockTime = $state(untrack(() => Math.max(0, Number.isFinite(currentTime) ? Math.floor(currentTime) : 0)))
  let displayTime = $derived(dragging ? dragPct / 100 * duration : clockTime)
  let reduced = $state(false)
  let baseTime = 0
  let baseAt = 0
  let latestTime = 0
  let pendingSeek: number | null = null

  function applyProgress(percent: number): void {
    const ratio = Math.max(0, Math.min(1, percent / 100))
    if (fillEl) fillEl.style.transform = `scaleX(${ratio})`
    if (thumbTrackEl) thumbTrackEl.style.transform = `translate3d(${ratio * 100}%, 0, 0)`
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
    const next = time
    latestTime = next
    if (dragging) { applyProgress(dragPct); return }
    baseTime = next
    baseAt = performance.now()
    if (!playing || reduced) {
      clockTime = next
      applyProgress(available ? progressPercent(next, duration) : 0)
    }
  })
  $effect(() => {
    if (typeof window === 'undefined' || reduced || !available || !playing || dragging) return
    let frame = 0
    let lastSecond = -1
    let lastPaint = 0
    const render = (now: number) => {
      const next = interpolatePlaybackTime(baseTime, now - baseAt, true, duration)
      applyProgress(progressPercent(next, duration))
      const second = Math.floor(next)
      if (second !== lastSecond) { lastSecond = second; clockTime = second }
    }
    const loop = () => {
      frame = 0
      if (isHibernated()) return
      const now = performance.now()
      // 整条进度在 760px 上每秒只走几像素，逐帧写 transform 会连带整屏 backdrop 每帧重光栅
      if (now - lastPaint >= PLAYBACK.PROGRESS_PAINT_INTERVAL) { lastPaint = now; render(now) }
      frame = requestAnimationFrame(loop)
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
      applyProgress(progressPercent(resumed, duration))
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

  function cancelPending(): void {
    pendingSeek = null
  }
  $effect(() => () => cancelPending())
  $effect(() => { trackKey; pointer = null; trackRect = null; cancelPending() })
  $effect(() => {
    if (!available) { pointer = null; cancelPending() }
  })

  function formatTime(seconds: number): string {
    const sec = Math.max(0, Math.floor(Number.isFinite(seconds) ? seconds : 0))
    return Math.floor(sec / 60) + ':' + String(sec % 60).padStart(2, '0')
  }
  function commitSeek(): void {
    if (pendingSeek === null) return
    const next = pendingSeek
    pendingSeek = null
    if (available) onseek?.(next)
  }
  function scheduleSeek(clientX: number): void {
    if (!trackEl || !available) return
    trackRect ??= trackEl.getBoundingClientRect()
    const rect = trackRect
    if (rect.width <= 0) return
    dragPct = Math.max(0, Math.min(100, (clientX - rect.left) / rect.width * 100))
    pendingSeek = dragPct / 100 * duration
    // Preview locally; only pointer release commits to the playback engine.
  }
  function onPointerDown(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    if (!available || pointer !== null || event.button !== 0 || !event.isPrimary) return
    event.preventDefault()
    event.stopPropagation()
    event.currentTarget.focus({ preventScroll: true })
    pointer = event.pointerId
    trackRect = null
    try { event.currentTarget.setPointerCapture(event.pointerId) } catch {}
    scheduleSeek(event.clientX)
  }
  function onPointerMove(event: PointerEvent): void {
    if (pointer !== event.pointerId) return
    event.preventDefault()
    event.stopPropagation()
    scheduleSeek(event.clientX)
  }
  function finish(event: PointerEvent, commit: boolean): void {
    if (pointer !== event.pointerId) return
    event.stopPropagation()
    if (commit) scheduleSeek(event.clientX)
    if (commit) commitSeek()
    else pendingSeek = null
    pointer = null
    trackRect = null
  }
  function onKeydown(event: KeyboardEvent): void {
    if (!available) return
    let next: number
    if (event.key === 'ArrowLeft' || event.key === 'ArrowDown') next = time - 5
    else if (event.key === 'ArrowRight' || event.key === 'ArrowUp') next = time + 5
    else if (event.key === 'Home') next = 0
    else if (event.key === 'End') next = duration
    else return
    event.preventDefault()
    event.stopPropagation()
    onseek?.(Math.max(0, Math.min(duration, next)))
  }
</script>

<div class:pb={!mobile} class:am-progress-container={mobile}>
  <div class:pb-track={!mobile} class:am-progress-bar={mobile} class:dragging
    role="slider" tabindex={available ? 0 : -1} aria-label="播放进度"
    aria-valuemin="0" aria-valuemax={Math.floor(Math.max(0, duration || 0))}
    aria-valuenow={Math.floor(Math.max(0, Math.min(duration || 0, displayTime)))}
    aria-disabled={!available} bind:this={trackEl}
    onpointerdown={onPointerDown} onpointermove={onPointerMove}
    onpointerup={(event) => finish(event, true)} onpointercancel={(event) => finish(event, false)}
    onlostpointercapture={(event) => finish(event, false)} onkeydown={onKeydown}>
    <div class:pb-rail={!mobile} class:am-progress-track={mobile}>
      <div class:pb-fill={!mobile} class:am-progress-fill={mobile} bind:this={fillEl}></div>
    </div>
    <span class="pb-thumb-track" bind:this={thumbTrackEl} aria-hidden="true">
      <span class:pb-thumb={!mobile} class:am-progress-thumb={mobile} hidden={!mobile && !dragging && !(time > 0)}></span>
    </span>
  </div>
  {#if mobile}
    <div class="am-progress-time">
      <span class="am-time-current">{formatTime(displayTime)}</span>
      <button type="button" class="time-toggle am-time-duration" aria-label={showRemaining ? '显示歌曲总时长' : '显示剩余时间'} onclick={toggleTime}>{showRemaining ? '-' + formatTime(Math.max(0, duration - displayTime)) : formatTime(duration)}</button>
    </div>
  {:else}
    <div class="pb-times">
      <span class="pb-time">{formatTime(displayTime)}</span>
      <span class="pb-quality" class:empty={!qualityLabel}>
        {#if qualityLabel}
          <svg viewBox="0 0 24 24" width="12" height="12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M3 12h2m3-4v8m4-11v14m4-11v8m3-4h2"/></svg>
          <span>{qualityLabel}</span>
        {/if}
      </span>
      <button type="button" class="time-toggle pb-time" aria-label={showRemaining ? '显示歌曲总时长' : '显示剩余时间'} onclick={toggleTime}>{showRemaining ? '-' + formatTime(Math.max(0, duration - displayTime)) : formatTime(duration)}</button>
    </div>
  {/if}
</div>

<style>
  .time-toggle { border: 0; padding: 0; background: transparent; color: inherit; font: inherit; cursor: pointer; font-variant-numeric: tabular-nums; }
  .time-toggle:focus-visible { outline: 2px solid currentColor; outline-offset: 3px; }


  .pb {
    display: flex;
    flex-direction: column;
    gap: 0.4rem;
  }
  .pb-track {
    position: relative;
    display: flex;
    align-items: center;
    height: 18px;
    background: transparent;
    cursor: pointer;
    touch-action: none;
    outline: none;
  }
  .pb-track:focus-visible {
    outline: 2px solid rgba(255, 255, 255, .34);
    outline-offset: 4px;
    border-radius: 999px;
  }
  .pb-track[aria-disabled="true"] { cursor: default; }
  .pb-rail {
    width: 100%;
    height: 6px;
    border-radius: 999px;
    background: rgba(255, 255, 255, .22);
    overflow: hidden;
    transition: height .24s cubic-bezier(.2, 0, 0, 1), background-color .2s ease;
  }
  .pb-track:hover .pb-rail,
  .pb-track:focus-visible .pb-rail,
  .pb-track.dragging .pb-rail {
    height: 8px;
    background: rgba(255, 255, 255, .30);
  }
  .pb-fill {
    width: 100%;
    height: 100%;
    background: rgba(255, 255, 255, .94);
    border-radius: inherit;
    transform: scaleX(0);
    transform-origin: left center;
    will-change: transform;
  }
  .pb-thumb-track {
    position: absolute;
    inset: 0;
    pointer-events: none;
    will-change: transform;
  }
  /* 进度写入降到 10Hz 后交给合成器插值补回连续感（时长与写入间隔一致）。
     拖拽时必须关掉，否则指针跟手会慢 100ms。 */
  .pb-track:not(.dragging) :is(.pb-fill, .pb-thumb-track) { transition: transform 100ms linear; }
  .pb-thumb {
    display: block;
    position: absolute;
    top: 50%;
    left: 0;
    width: 14px;
    height: 14px;
    border-radius: 50%;
    background: #fff;
    transform: translate(-50%, -50%) scale(.7);
    opacity: 0;
    pointer-events: none;
    box-shadow: 0 2px 8px rgba(0, 0, 0, .3);
    transition: opacity .18s ease, transform .26s cubic-bezier(.22, .82, .28, 1.04);
  }
  .pb-thumb[hidden] { display: none; }
  .pb-track:hover .pb-thumb,
  .pb-track:focus-visible .pb-thumb,
  .pb-track.dragging .pb-thumb {
    opacity: 1;
    transform: translate(-50%, -50%) scale(1);
  }
  .pb-times {
    display: grid;
    grid-template-columns: 1fr auto 1fr;
    align-items: center;
    color: rgba(255, 255, 255, .55);
    font-size: clamp(10px, calc(12px * var(--pc-scale, 1)), 13px);
    line-height: 1.1;
    font-variant-numeric: tabular-nums;
  }
  .pb-time {
    font-variant-numeric: tabular-nums;
  }
  .pb-times .time-toggle { justify-self: end; }
  .pb-times .time-toggle:hover { color: rgba(255, 255, 255, .85); }
  .pb-quality {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    color: rgba(255, 255, 255, .42);
    font-size: clamp(9px, calc(11px * var(--pc-scale, 1)), 12px);
    font-weight: 500;
    letter-spacing: 0;
    white-space: nowrap;
  }
  .pb-quality.empty { visibility: hidden; }

  .am-progress-container {
    width: min(100%, 300px);
    margin: 0 auto;
    padding: 4px 0;
  }

  .am-progress-bar {
    position: relative;
    height: 18px;
    cursor: pointer;
    touch-action: none;
    padding: 6px 0;
    outline: none;
  }

  .am-progress-bar:focus-visible {
    border-radius: 999px;
    box-shadow: 0 0 0 2px rgba(255, 255, 255, 0.35);
  }

  .am-progress-track {
    position: absolute;
    top: 50%;
    left: 0;
    right: 0;
    height: 8px;
    background: rgba(255, 255, 255, 0.24);
    border-radius: 999px;
    transform: translateY(-50%);
    overflow: hidden;
  }

  .am-progress-fill {
    width: 100%;
    height: 100%;
    background: #fff;
    border-radius: inherit;
    transform: scaleX(0);
    transform-origin: left center;
    will-change: transform;
  }

  .am-progress-thumb {
    position: absolute;
    top: 50%;
    left: 0;
    width: 18px;
    height: 18px;
    background: white;
    border-radius: 50%;
    transform: translate3d(-50%, -50%, 0) scale(0.62);
    opacity: 0;
    transition: opacity .18s ease, transform .26s var(--ease-spring);
    box-shadow: 0 2px 8px rgba(0, 0, 0, 0.3);
  }

  .am-progress-bar:hover .am-progress-thumb,
  .am-progress-bar:active .am-progress-thumb,
  .am-progress-bar:focus-visible .am-progress-thumb {
    opacity: 1;
    transform: translate3d(-50%, -50%, 0) scale(1);
  }

  .am-progress-bar:active .am-progress-fill {
    background: #fff;
  }

  .am-progress-time {
    display: flex;
    justify-content: space-between;
    margin-top: 6px;
    font-size: 13px;
    font-weight: 500;
    line-height: 1;
    color: rgba(255, 255, 255, 0.72);
  }
  .am-progress-bar.dragging .am-progress-fill { transition: none; }
  @media (prefers-reduced-motion: reduce) { .am-progress-thumb { transition: none; } }
</style>
