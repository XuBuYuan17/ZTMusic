<script lang="ts">
  import { onMount } from 'svelte'
  import { cubicInOut } from 'svelte/easing'
  import LaunchMark from './launch/LaunchMark.svelte'
  import LaunchBrand from './launch/LaunchBrand.svelte'
  import LaunchParticles from './launch/LaunchParticles.svelte'
  import { playLaunchChime } from './launch/launch-audio.ts'
  import {
    LAUNCH_OUTRO_MS,
    LAUNCH_QUICK_MS,
    LAUNCH_STAGES,
    LAUNCH_TOTAL_MS,
    hasPlayedLaunch,
    markLaunchPlayed,
    type LaunchStage,
  } from './launch/launch-timeline.ts'

  let { onComplete, sound = false }: { onComplete: () => void; sound?: boolean } = $props()

  const motion = typeof window !== 'undefined' && typeof window.matchMedia === 'function'
    ? window.matchMedia('(prefers-reduced-motion: reduce)')
    : null

  let stage = $state<LaunchStage>(1)
  let burst = $state(0)
  let quick = $state(false)
  let finished = false

  function finish(): void {
    if (finished) return
    finished = true
    onComplete()
  }

  function onKeydown(event: KeyboardEvent): void {
    if (event.repeat) return
    if (event.key !== 'Enter' && event.key !== ' ' && event.key !== 'Escape') return
    finish()
  }

  function handoff(_node: HTMLElement) {
    return {
      duration: motion?.matches ? 0 : LAUNCH_OUTRO_MS,
      easing: cubicInOut,
      css: (visible: number) => 'opacity:' + visible,
    }
  }

  function showQuick(): () => void {
    quick = true
    stage = 4
    const timer = window.setTimeout(finish, LAUNCH_QUICK_MS)
    return () => window.clearTimeout(timer)
  }

  onMount(() => {
    if (motion?.matches) {
      quick = true
      stage = 4
      finish()
      return
    }
    const force = typeof location !== 'undefined' && new URLSearchParams(location.search).has('launch')
    if (!force && hasPlayedLaunch()) return showQuick()
    markLaunchPlayed()

    const timers: number[] = []
    playLaunchChime(sound)
    timers.push(window.setTimeout(() => { stage = 2 }, LAUNCH_STAGES[1].at))
    timers.push(window.setTimeout(() => { stage = 3; burst += 1 }, LAUNCH_STAGES[2].at))
    timers.push(window.setTimeout(() => { stage = 4 }, LAUNCH_STAGES[3].at))
    timers.push(window.setTimeout(finish, LAUNCH_TOTAL_MS))

    const onMotionChange = () => { if (motion?.matches) finish() }
    motion?.addEventListener('change', onMotionChange)
    return () => {
      timers.forEach(id => window.clearTimeout(id))
      motion?.removeEventListener('change', onMotionChange)
    }
  })
</script>

<svelte:window onkeydown={onKeydown} />

<div class="launch-animation stage-{stage}" class:launch-quick={quick} data-stage={stage} role="status" aria-label="正在启动哲听" out:handoff>
  <button class="launch-skip" type="button" aria-label="跳过启动动画" onclick={finish}></button>
  <LaunchParticles {burst} />
  <svg class="launch-threads" viewBox="0 0 326 660" preserveAspectRatio="none" aria-hidden="true">
    <line class="thread-line thread-a" x1="-10" y1="70" x2="336" y2="540" />
    <line class="thread-line thread-b" x1="336" y1="90" x2="-10" y2="520" />
  </svg>
  <div class="launch-core">
    <LaunchMark />
    <LaunchBrand />
  </div>
</div>

<style>
  .launch-animation {
    --launch-ease-out-expo: cubic-bezier(0.16, 1, 0.3, 1);
    --launch-ease-out-quint: cubic-bezier(0.22, 1, 0.36, 1);
    --launch-ease-snap: cubic-bezier(0.2, 0.9, 0.25, 1.08);
    --launch-paper: var(--launch-base, var(--bg, #0e0e10));
    --launch-ink: var(--text, #f2f0eb);
    --launch-sub: var(--text-secondary, #88857e);
    --launch-accent: var(--accent, #c82528);
    --launch-line: var(--border, rgba(24, 23, 21, 0.14));
    --launch-paper-fill: var(--bg-elevated, #ffffff);
    position: fixed;
    inset: 0;
    z-index: 100000;
    display: grid;
    place-items: center;
    overflow: hidden;
    padding: env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left);
    background: var(--launch-paper);
    color: var(--launch-ink);
    cursor: pointer;
    user-select: none;
  }
  .launch-animation::before {
    content: '';
    position: absolute;
    inset: 0;
    pointer-events: none;
    background-image: radial-gradient(rgba(0, 0, 0, 0.032) 0.7px, transparent 0.7px);
    background-size: 14px 14px;
  }
  :global(html[data-theme='dark']) .launch-animation::before {
    background-image: radial-gradient(rgba(255, 255, 255, 0.024) 0.7px, transparent 0.7px);
  }

  .launch-skip { position: absolute; inset: 0; z-index: 3; padding: 0; border: 0; background: transparent; cursor: pointer; }
  .launch-threads { position: absolute; inset: 0; z-index: 1; width: 100%; height: 100%; pointer-events: none; }
  .thread-line { stroke: var(--launch-accent); stroke-width: 1.15; stroke-linecap: round; opacity: 0; transform-box: view-box; will-change: transform, opacity; }
  .thread-a { transform-origin: -10px 70px; }
  .thread-b { transform-origin: 336px 90px; }
  .launch-animation.stage-1 .thread-a { opacity: 1; animation: launch-thread 520ms var(--launch-ease-out-expo) forwards; }
  .launch-animation.stage-1 .thread-b { opacity: 1; animation: launch-thread 520ms var(--launch-ease-out-expo) 40ms forwards; }

  .launch-core {
    position: relative;
    z-index: 2;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: clamp(6px, 1.4vh, 14px);
    width: 100%;
    height: 100%;
    padding: 0 24px;
  }

  @keyframes launch-thread {
    0% { opacity: 0.25; transform: scale(0.04); }
    55% { opacity: 1; transform: scale(1.02); }
    80% { opacity: 0.85; transform: scale(1.04); }
    100% { opacity: 0.2; transform: scale(1.18); }
  }
</style>
