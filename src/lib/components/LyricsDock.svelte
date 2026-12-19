<script lang="ts">
  import { onDestroy, onMount } from 'svelte'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { createHoverReveal } from '../utils/hover-reveal.ts'
  import Icon from './ui/Icon.svelte'

  let { menuOpen = false, onLyricSettings }: {
    menuOpen?: boolean
    onLyricSettings?: (anchor: HTMLElement) => void
  } = $props()

  let dockEl = $state<HTMLDivElement | null>(null)
  let visible = $state(false)
  let hovered = false
  let hideTimer: ReturnType<typeof setTimeout> | null = null
  const dockReveal = createHoverReveal()

  function clearHide(): void {
    if (hideTimer) { clearTimeout(hideTimer); hideTimer = null }
  }
  function scheduleHide(): void {
    clearHide()
    hideTimer = setTimeout(() => {
      hideTimer = null
      if (!hovered && !menuOpen) { visible = false; dockReveal.reset() }
    }, 2600)
  }
  function wake(): void {
    visible = true
    clearHide()
  }
  function enter(): void {
    hovered = true
    visible = true
    clearHide()
  }
  function leave(): void {
    hovered = false
    scheduleHide()
  }
  function inDockZone(event: PointerEvent): boolean {
    const rect = dockEl?.getBoundingClientRect()
    if (!rect || rect.width <= 0) return false
    return event.clientX >= rect.left - 72 && event.clientX <= rect.right + 48 &&
      event.clientY >= rect.top - 64 && event.clientY <= rect.bottom + 48
  }

  onMount(() => {
    const onMove = (event: PointerEvent) => {
      const inside = inDockZone(event)
      if (!inside) { dockReveal.reset(); return }
      if (visible) return
      if (dockReveal.move(true, event.clientX, event.clientY)) wake()
    }
    window.addEventListener('pointermove', onMove, { passive: true })
    return () => window.removeEventListener('pointermove', onMove)
  })
  onDestroy(clearHide)

  $effect(() => {
    if (menuOpen) { visible = true; clearHide(); return }
    if (visible && !hovered) scheduleHide()
  })
</script>

<div class="ly-dock" class:visible bind:this={dockEl} role="group" aria-label="歌词选项"
  onpointerenter={enter} onpointerleave={leave} onfocusin={enter} onfocusout={leave}>
  <div class="ly-dock-group" role="group" aria-label="歌词与词源">
    <button type="button" class="ly-dock-btn" class:active={playerPresentation.showTranslation}
      aria-pressed={playerPresentation.showTranslation} title="双语翻译 (T)" aria-label="双语翻译"
      onclick={() => { playerPresentation.showTranslation = !playerPresentation.showTranslation }}>
      <Icon name="translate" size={19} strokeWidth={2.2} />
    </button>
    <button type="button" class="ly-dock-btn ly-dock-btn--text" class:active={menuOpen}
      aria-pressed={menuOpen} title="词源选择" aria-label="词源选择"
      onclick={(event) => onLyricSettings?.(event.currentTarget)}>源</button>
  </div>
</div>

<style>
  .ly-dock {
    position: absolute;
    right: clamp(16px, calc(28px * var(--pc-scale, 1)), 36px);
    bottom: clamp(14px, calc(24px * var(--pc-scale, 1)), 30px);
    z-index: 36;
    display: inline-flex;
    align-items: center;
    gap: 8px;
    opacity: 0;
    visibility: hidden;
    transform: translateY(4px);
    pointer-events: none;
    transition: opacity .18s ease, transform .2s ease, visibility .18s;
  }
  .ly-dock.visible {
    opacity: 1;
    visibility: visible;
    transform: translateY(0);
    pointer-events: auto;
  }
  .ly-dock-group {
    display: inline-flex;
    align-items: center;
    gap: 2px;
    padding: 3px;
    border: 1px solid var(--floating-chrome-border, rgba(255, 255, 255, .12));
    border-radius: 999px;
    background: var(--floating-chrome-bg, color-mix(in srgb, var(--bg-elevated, #242424) 68%, transparent));
    backdrop-filter: blur(20px) saturate(160%);
    -webkit-backdrop-filter: blur(20px) saturate(160%);
    color: var(--text-secondary);
  }
  .ly-dock-btn {
    display: inline-grid;
    place-items: center;
    width: 34px;
    height: 34px;
    padding: 0;
    border: 0;
    border-radius: 50%;
    background: transparent;
    color: var(--text-secondary);
    cursor: pointer;
    transition: background-color .16s ease, color .16s ease;
  }
  .ly-dock-btn--text {
    font: inherit;
    font-size: 14px;
    font-weight: 500;
    line-height: 1;
  }
  .ly-dock-btn:hover { background: var(--bg-hover, rgba(255, 255, 255, .08)); color: var(--text); }
  .ly-dock-btn.active {
    background: var(--bg-hover);
    color: var(--text);
    box-shadow: inset 0 0 0 1px var(--floating-chrome-border, rgba(255, 255, 255, .12));
  }
  .ly-dock-btn.active:hover {
    background: var(--bg-hover);
    color: var(--text);
    box-shadow: inset 0 0 0 1px var(--floating-chrome-border, rgba(255, 255, 255, .12));
  }
  .ly-dock-btn:focus-visible { outline: 2px solid var(--text-secondary, #fff); outline-offset: 2px; }
  @media (prefers-reduced-motion: reduce) {
    .ly-dock, .ly-dock-btn { transition: none; }
  }
</style>
