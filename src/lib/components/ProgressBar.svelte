<script lang="ts">
  import { getBooleanSetting, setBooleanSetting } from '../utils/settings.ts'
  import { untrack } from 'svelte'
  let { currentTime = 0, duration = 0, disabled = false, remaining = true, variant = 'desktop', trackKey = '', onseek }: {
    currentTime?: number
    duration?: number
    disabled?: boolean
    remaining?: boolean
    variant?: 'desktop' | 'mobile'
    trackKey?: string
    onseek?: (time: number) => void
  } = $props()

  let showRemaining = $state(untrack(() => getBooleanSetting('player_show_remaining', String(remaining))))
  function toggleTime() {
    showRemaining = !showRemaining
    setBooleanSetting('player_show_remaining', showRemaining)
  }
  let mobile = $derived(variant === 'mobile')
  let trackEl = $state<HTMLDivElement | null>(null)
  let pointer = $state<number | null>(null)
  let dragPct = $state(0)
  let dragging = $derived(pointer !== null)
  let available = $derived(!disabled && Number.isFinite(duration) && duration > 0)
  let time = $derived(Number.isFinite(currentTime) ? Math.max(0, currentTime) : 0)
  let progressPct = $derived(available ? Math.max(0, Math.min(100, time / duration * 100)) : 0)
  let displayPct = $derived(dragging ? dragPct : progressPct)
  let displayTime = $derived(dragging ? dragPct / 100 * duration : time)
  let pendingSeek: number | null = null

  function cancelPending(): void {
    pendingSeek = null
  }
  $effect(() => () => cancelPending())
  $effect(() => { trackKey; pointer = null; cancelPending() })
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
    const rect = trackEl.getBoundingClientRect()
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
      <div class:pb-fill={!mobile} class:am-progress-fill={mobile} style="width:{displayPct}%"></div>
    </div>
    <div class:pb-thumb={!mobile} class:am-progress-thumb={mobile} hidden={!mobile && displayPct <= 0} style="left:{displayPct}%"></div>
  </div>
  <div class:pb-times={!mobile} class:am-progress-time={mobile}>
    <span class:pb-time={!mobile} class:am-time-current={mobile}>{formatTime(displayTime)}</span>
    <button type="button" class="time-toggle" class:pb-time={!mobile} class:am-time-duration={mobile} aria-label={showRemaining ? '显示歌曲总时长' : '显示剩余时间'} onclick={toggleTime}>{showRemaining ? '-' + formatTime(Math.max(0, duration - displayTime)) : formatTime(duration)}</button>
  </div>
</div>

<style>
  .time-toggle { border: 0; padding: 0; background: transparent; color: inherit; font: inherit; cursor: pointer; font-variant-numeric: tabular-nums; }
  .time-toggle:focus-visible { outline: 2px solid currentColor; outline-offset: 3px; }


  .pb {
    display: flex;
    flex-direction: column;
    gap: 0.45rem;
  }
  .pb-track {
    position: relative;
    height: 8px;
    background: var(--color-progress-bg, rgba(255,255,255,0.2));
    border-radius: 3px;
    cursor: pointer;
    touch-action: none;
    outline: none;
  }
  .pb-track:focus-visible {
    box-shadow: 0 0 0 2px var(--accent);
  }
  .pb-track:hover .pb-thumb,
  .pb-track:focus-visible .pb-thumb,
  .pb-track.dragging .pb-thumb {
    opacity: 1;
  }
  .pb-fill {
    height: 100%;
    background: var(--accent);
    border-radius: 3px;
    transition: width 0.1s linear;
  }
  .pb-track.dragging .pb-fill {
    transition: none;
  }
  .pb-thumb {
    position: absolute;
    top: 50%;
    width: 8px;
    height: 8px;
    background: var(--accent);
    border-radius: 50%;
    transform: translate(-50%, -50%);
    opacity: 0;
    transition: opacity var(--dur-fast);
    pointer-events: none;
    box-shadow: 0 0 4px rgba(0,0,0,0.3);
  }
  .pb-times {
    display: flex;
    justify-content: space-between;
    font-size: 0.75rem;
    opacity: 0.6;
  }
  .pb-time {
    font-variant-numeric: tabular-nums;
  }
  .pb-rail { height: 100%; }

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
    height: 100%;
    background: #fff;
    border-radius: inherit;
    transition: width 0.1s linear;
  }

  .am-progress-thumb {
    position: absolute;
    top: 50%;
    width: 18px;
    height: 18px;
    background: white;
    border-radius: 50%;
    transform: translate(-50%, -50%) scale(0.62);
    opacity: 0;
    transition: all var(--dur-base) var(--ease-spring);
    box-shadow: 0 2px 8px rgba(0, 0, 0, 0.3);
  }

  .am-progress-bar:hover .am-progress-thumb,
  .am-progress-bar:active .am-progress-thumb,
  .am-progress-bar:focus-visible .am-progress-thumb {
    opacity: 1;
    transform: translate(-50%, -50%) scale(1);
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
</style>
