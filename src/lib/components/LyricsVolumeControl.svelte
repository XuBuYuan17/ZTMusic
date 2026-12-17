<script lang="ts">
  import { player } from '../stores/player.svelte.ts'
  import { desktopPanel } from '../app/desktop-motion.ts'
  import Icon from './ui/Icon.svelte'

  let open = $state(false)
  let dragging = $state(false)
  let lastVolume = .8
  let trackRect: DOMRect | null = null
  let buttonEl: HTMLButtonElement | null = null
  const volume = $derived(Math.max(0, Math.min(1, Number(player.volume) || 0)))
  const percent = $derived(Math.round(volume * 100))

  $effect(() => { if (volume > 0) lastVolume = volume })

  function setFromClientY(clientY: number): void {
    if (!trackRect || trackRect.height <= 0) return
    player.setVolume(Math.max(0, Math.min(1, 1 - (clientY - trackRect.top) / trackRect.height)))
  }
  function down(event: PointerEvent & { currentTarget: HTMLDivElement }): void {
    if (event.button !== 0 || !event.isPrimary) return
    event.preventDefault()
    event.stopPropagation()
    event.currentTarget.focus({ preventScroll: true })
    trackRect = event.currentTarget.getBoundingClientRect()
    dragging = true
    try { event.currentTarget.setPointerCapture(event.pointerId) } catch {}
    setFromClientY(event.clientY)
  }
  function move(event: PointerEvent): void {
    if (!dragging) return
    event.preventDefault()
    event.stopPropagation()
    setFromClientY(event.clientY)
  }
  function up(event: PointerEvent): void {
    if (!dragging) return
    event.stopPropagation()
    dragging = false
    setFromClientY(event.clientY)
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

<div class="ly-volume-wrap">
  <button class="ly-ctrl-btn ly-volume-btn" class:active={open} bind:this={buttonEl} type="button"
    aria-label={open ? '收起音量调节' : '展开音量调节'} aria-expanded={open} title="调节音量"
    onclick={(event) => { event.stopPropagation(); open = !open }}>
    <Icon name={volume > 0 ? 'volume-full' : 'volume-off'} size={24} strokeWidth={2.4} />
  </button>
  {#if open}
    <div class="ly-volume-pop" role="dialog" aria-label="音量" in:desktopPanel out:desktopPanel>
      <span class="ly-volume-value">{percent}</span>
      <div class="ly-volume-track" class:dragging role="slider" tabindex="0" aria-label="音量" aria-orientation="vertical"
        aria-valuemin="0" aria-valuemax="100" aria-valuenow={percent}
        onpointerdown={down} onpointermove={move} onpointerup={up} onpointercancel={up} onlostpointercapture={up} onkeydown={key}>
        <span class="ly-volume-track__fill" style={`height:${percent}%`}></span>
      </div>
      <button class="ly-volume-mute" type="button" onclick={toggleMute}>{volume > 0 ? '静音' : '恢复'}</button>
    </div>
  {/if}
</div>

<style>
  .ly-volume-wrap { position: relative; display: flex; align-items: center; justify-content: center; }
  .ly-volume-pop {
    position: absolute;
    left: 50%;
    bottom: calc(100% + 10px);
    transform: translateX(-50%);
    width: 46px;
    padding: 12px 8px 9px;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    border: 1px solid var(--border, rgba(255, 255, 255, .1));
    border-radius: var(--radius-xl);
    background: color-mix(in srgb, var(--bg-elevated, #242424) 94%, transparent);
    backdrop-filter: blur(26px) saturate(160%);
    -webkit-backdrop-filter: blur(26px) saturate(160%);
    box-shadow: var(--shadow-xl, 0 16px 36px rgba(0, 0, 0, .45));
    z-index: 50;
  }
  .ly-volume-value { color: var(--text-secondary, rgba(255, 255, 255, .62)); font-size: 11px; line-height: 1; font-variant-numeric: tabular-nums; }
  .ly-volume-track {
    position: relative;
    width: 20px;
    height: 96px;
    display: flex;
    justify-content: center;
    cursor: pointer;
    touch-action: none;
    outline: none;
  }
  .ly-volume-track::before {
    content: '';
    position: absolute;
    top: 0;
    bottom: 0;
    left: 50%;
    width: 5px;
    transform: translateX(-50%);
    border-radius: 999px;
    background: rgba(255, 255, 255, .22);
  }
  .ly-volume-track__fill {
    position: absolute;
    left: 50%;
    bottom: 0;
    width: 5px;
    transform: translateX(-50%);
    border-radius: 999px;
    background: #fff;
    pointer-events: none;
    transition: height .08s linear;
  }
  .ly-volume-track.dragging .ly-volume-track__fill { transition: none; }
  .ly-volume-track:focus-visible::before { outline: 2px solid rgba(255, 255, 255, .34); outline-offset: 4px; }
  .ly-volume-mute { border: 0; padding: 0; background: none; color: rgba(255, 255, 255, .55); font: inherit; font-size: 10px; cursor: pointer; }
  .ly-volume-mute:hover { color: #fff; }
  @keyframes lyVolumeIn { from { opacity: 0; transform: translate(-50%, 6px) scale(.96); } to { opacity: 1; transform: translate(-50%, 0) scale(1); } }
  @media (prefers-reduced-motion: reduce) { .ly-volume-pop { animation: none; } .ly-volume-track__fill { transition: none; } }
</style>
