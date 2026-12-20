<script lang="ts">
  import { player } from '../stores/player.svelte.ts'
  import { chrome } from '../app/chrome-visibility.svelte.ts'
  import Icon from './ui/Icon.svelte'

  let { onOpenChange }: { onOpenChange?: (open: boolean) => void } = $props()
  let open = $state(false)
  let dragging = $state(false)
  let lastVolume = .8
  let trackRect: DOMRect | null = null
  let buttonEl: HTMLButtonElement | null = null
  const volume = $derived(Math.max(0, Math.min(1, Number(player.volume) || 0)))
  const percent = $derived(Math.round(volume * 100))
  const iconOnFill = $derived(open && percent >= 19)

  $effect(() => { if (volume > 0) lastVolume = volume })
  $effect(() => { onOpenChange?.(open) })
  // 整组顶部浮层收起时弹窗必须一起收起：原来它只响应外部点击和 Escape，
  // 会在地已经隐去的音量按钮上继续悬停，与旁边的窗户控制器不同步。
  $effect(() => { if (!chrome.visible && open) open = false })

  function setFromClientX(clientX: number): void {
    if (!trackRect || trackRect.width <= 0) return
    player.setVolume(Math.max(0, Math.min(1, (clientX - trackRect.left) / trackRect.width)))
  }
  function down(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    if (event.button !== 0 || !event.isPrimary) return
    event.preventDefault()
    event.stopPropagation()
    event.currentTarget.focus({ preventScroll: true })
    trackRect = event.currentTarget.getBoundingClientRect()
    dragging = true
    try { event.currentTarget.setPointerCapture(event.pointerId) } catch {}
    setFromClientX(event.clientX)
  }
  function move(event: PointerEvent): void {
    if (!dragging) return
    event.preventDefault()
    event.stopPropagation()
    setFromClientX(event.clientX)
  }
  function up(event: PointerEvent): void {
    if (!dragging) return
    event.stopPropagation()
    dragging = false
    setFromClientX(event.clientX)
  }
  function key(event: KeyboardEvent): void {
    let next: number
    if (event.key === 'ArrowUp' || event.key === 'ArrowRight') next = volume + .05
    else if (event.key === 'ArrowDown' || event.key === 'ArrowLeft') next = volume - .05
    else if (event.key === 'Home') next = 0
    else if (event.key === 'End') next = 1
    else return
    event.preventDefault()
    event.stopPropagation()
    player.setVolume(Math.max(0, Math.min(1, next)))
  }
  function toggleMute(): void {
    if (volume > 0) player.setVolume(0)
    else player.setVolume(lastVolume || .8)
  }
  function toggleOpen(): void {
    if (!open) { open = true; return }
    toggleMute()
  }
  function closeOnOutside(event: MouseEvent): void {
    if (!open) return
    if (event.target instanceof Element && event.target.closest('.ly-volume-wrap')) return
    open = false
  }
  function closeOnEscape(event: KeyboardEvent): void {
    if (!open || event.key !== 'Escape') return
    event.stopPropagation()
    open = false
    buttonEl?.focus()
  }
</script>

<svelte:window onclick={closeOnOutside} onkeydown={closeOnEscape} />

<div class="ly-volume-wrap" class:open style:--volume={`${percent}%`}>
  <button class="ly-ctrl-btn ly-volume-btn" class:active={open} class:on-fill={iconOnFill} bind:this={buttonEl} type="button"
    aria-label={open ? (volume > 0 ? '静音' : '取消静音') : '展开音量调节'} aria-expanded={open}
    title={open ? (volume > 0 ? '静音' : '取消静音') : '调节音量'}
    onclick={(event) => { event.stopPropagation(); toggleOpen() }}>
    <Icon name={volume > 0 ? 'volume-full' : 'volume-off'} size={24} strokeWidth={2.6} />
  </button>
  {#if open}
    <div class="ly-volume-pop" role="dialog" aria-label="音量">
      <div class="ly-volume-track" class:dragging role="slider" tabindex="0" aria-label="音量" aria-orientation="horizontal"
        aria-valuemin="0" aria-valuemax="100" aria-valuenow={percent}
        onpointerdown={down} onpointermove={move} onpointerup={up} onpointercancel={up} onlostpointercapture={up} onkeydown={key}></div>
    </div>
  {/if}
</div>

<style>
  .ly-volume-wrap { position: relative; display: flex; align-items: center; }
  .ly-volume-btn { position: relative; z-index: 2; }
  .ly-volume-pop {
    position: absolute;
    inset: 0;
    z-index: 1;
    display: flex;
    align-items: stretch;
    animation: lyVolumeContentIn .24s cubic-bezier(.16, 1, .3, 1);
  }
  .ly-volume-track {
    position: relative;
    flex: 1 1 auto;
    min-width: 0;
    height: 100%;
    cursor: pointer;
    touch-action: none;
    outline: none;
  }
  .ly-volume-track:focus-visible { outline: 2px solid var(--text-secondary, rgba(255, 255, 255, .4)); outline-offset: -3px; }
  @keyframes lyVolumeContentIn {
    from { opacity: 0; }
    to { opacity: 1; }
  }
  @media (prefers-reduced-motion: reduce) {
    .ly-volume-pop { animation: none; }
  }
</style>
