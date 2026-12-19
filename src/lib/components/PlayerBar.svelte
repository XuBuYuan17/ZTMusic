<script lang="ts">
  import { player } from '../stores/player.svelte.ts'
  import { playerMorph } from '../stores/player-morph.svelte.ts'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { useLyrics } from '../composables/useLyrics.svelte.ts'
  import { useLike } from '../composables/useLike.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import type { PlayerGestureController } from '../player-motion/gesture.ts'
  import MobileMiniPlayer from './MobileMiniPlayer.svelte'
  import BiliFavoritePicker from './BiliFavoritePicker.svelte'
  import Icon from './ui/Icon.svelte'
  import BiliStar from './ui/BiliStar.svelte'

  let { onOpenSheet, onToggleQueue, showQueuePanel = false }: {
    onOpenSheet: (origin: Element) => void
    onToggleQueue: () => void
    showQueuePanel?: boolean
  } = $props()

  const lyrics = useLyrics()
  const lyric = $derived(player.playing && !player.loading ? lyrics.lyrics[lyrics.highlightIndex] : undefined)
  const like = useLike((text) => toast.show(text))
  const duration = $derived(player.duration || (player.currentTrack?.dt || 0) / 1000)
  const currentTime = $derived(Number.isFinite(player.currentTime) ? Math.max(0, player.currentTime) : 0)
  function clock(seconds: number): string {
    const total = Math.max(0, Math.floor(Number.isFinite(seconds) ? seconds : 0))
    return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, '0')}`
  }

  const controller: PlayerGestureController = {
    get phase() { return playerMorph.phase },
    beginDrag: (y) => playerMorph.beginDrag(y),
    dragTo: (y) => playerMorph.dragTo(y),
    release: () => playerMorph.endDrag(),
    cancelDrag: () => playerMorph.cancelDrag(),
  }
  let showVolume = $state(false)
  let volumeButton: HTMLButtonElement

  function closeVolumeOnOutsideClick(event: MouseEvent): void {
    if (showVolume && !(event.target instanceof Element && event.target.closest('.desktop-mini-volume'))) showVolume = false
  }

  function closeVolumeOnEscape(event: KeyboardEvent): void {
    if (event.key !== 'Escape' || !showVolume) return
    event.stopPropagation()
    showVolume = false
    volumeButton.focus()
  }
</script>

<svelte:window onclick={closeVolumeOnOutsideClick} />

<MobileMiniPlayer
  desktop
  {controller}
  {onOpenSheet}
  {onToggleQueue}
  {showQueuePanel}
  {lyric}
  showLyricTranslation={playerPresentation.showTranslation}
  morphHidden={playerMorph.isOpen}
>
  {#snippet beforePlay()}
    <span class="desktop-mini-extra desktop-mini-time" aria-label="播放时间">{clock(currentTime)} / {clock(duration)}</span>
    <button class="desktop-mini-extra desktop-mini-button" type="button" aria-label="上一首" disabled={!player.id} onclick={() => player.prev()}>
      <Icon name="prev" size={21} fill="currentColor" />
    </button>
  {/snippet}
  {#snippet afterPlay()}
    <button class="desktop-mini-extra desktop-mini-button" type="button" aria-label="下一首" disabled={!player.id} onclick={() => player.next()}>
      <Icon name="next" size={21} fill="currentColor" />
    </button>
    <button class="desktop-mini-extra desktop-mini-button desktop-mini-like" class:active={like.liked} class:bili-like={like.bili}
      style={like.bili && like.liked ? 'color: #e84b7b' : undefined}
      type="button" aria-label={like.label} aria-pressed={like.bili ? undefined : like.liked}
      disabled={!player.id || like.busy} onclick={() => void like.toggle()}>
      {#if like.bili}
        <BiliStar size={22} filled={like.liked} />
      {:else}
        <Icon name={like.liked ? 'heart-filled' : 'heart'} size={19} strokeWidth={1.8} fill={like.liked ? 'currentColor' : 'none'} />
      {/if}
    </button>
    <div class="desktop-mini-extra desktop-mini-volume" class:open={showVolume}>
      <span class="desktop-mini-volume__shell">
        <button class="desktop-mini-button" class:active={showVolume} type="button" bind:this={volumeButton}
          aria-label={showVolume ? '收起音量调节' : '展开音量调节'} aria-expanded={showVolume} onkeydown={closeVolumeOnEscape} onclick={(event) => { event.stopPropagation(); showVolume = !showVolume }}>
          <Icon name={player.volume > 0 ? 'volume-full' : 'volume-off'} size={21} strokeWidth={2.4} />
        </button>
        {#if showVolume}
          <span class="desktop-mini-volume__track">
            <input type="range" aria-label="调整音量" min="0" max="100" step="1" value={Math.round(player.volume * 100)}
              onkeydown={closeVolumeOnEscape} oninput={(event) => player.setVolume(event.currentTarget.valueAsNumber / 100)} />
            <span class="desktop-mini-volume__fill" style={`width:${Math.round(player.volume * 100)}%`}></span>
          </span>
        {/if}
      </span>
    </div>
  {/snippet}
</MobileMiniPlayer>

{#if like.biliTarget}<BiliFavoritePicker {...like.biliTarget} onClose={like.closeBili} />{/if}

<style>
  .desktop-mini-time {
    flex: none;
    margin-right: 2px;
    color: var(--text-secondary);
    font-size: 11px;
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }
  .desktop-mini-button {
    flex: none;
    display: grid;
    place-items: center;
    width: var(--desktop-mini-control-size);
    height: var(--desktop-mini-control-size);
    padding: 0;
    border: 0;
    border-radius: var(--radius-sm);
    background: transparent;
    color: var(--text-secondary);
    cursor: pointer;
  }
  .desktop-mini-button:hover { background: var(--bg-hover); color: var(--text); }
  .desktop-mini-like.active { background: transparent; color: var(--accent); }
  .desktop-mini-like.active:hover { background: var(--bg-hover); color: var(--accent); }
  .desktop-mini-button:disabled { opacity: .45; cursor: default; }
  .desktop-mini-volume {
    display: flex;
    align-items: center;
    flex: 0 0 var(--desktop-mini-control-size);
    min-width: var(--desktop-mini-control-size);
    overflow: hidden;
    transition: flex-basis .34s cubic-bezier(.16, 1, .3, 1);
  }
  .desktop-mini-volume.open { flex-basis: 164px; }
  .desktop-mini-volume__shell {
    width: 100%;
    max-width: var(--desktop-mini-control-size);
    height: var(--desktop-mini-control-size);
    display: flex;
    align-items: center;
    gap: 10px;
    border-radius: var(--radius-sm);
    overflow: hidden;
    transition: max-width .34s cubic-bezier(.16, 1, .3, 1), padding .28s cubic-bezier(.16, 1, .3, 1), background-color .2s ease;
  }
  .desktop-mini-volume.open .desktop-mini-volume__shell {
    max-width: 164px;
    padding-right: 12px;
    background: var(--bg-hover);
  }
  .desktop-mini-volume.open .desktop-mini-button { background: transparent; color: var(--text); }
  .desktop-mini-volume__track {
    position: relative;
    flex: 1 1 102px;
    min-width: 88px;
    height: 6px;
    border-radius: 999px;
    background: var(--border);
  }
  .desktop-mini-volume__fill {
    position: absolute;
    inset: 0 auto 0 0;
    border-radius: inherit;
    background: var(--accent);
    pointer-events: none;
  }
  .desktop-mini-volume__track input {
    position: absolute;
    inset: -9px 0;
    z-index: 1;
    width: 100%;
    height: 24px;
    margin: 0;
    opacity: 0;
    cursor: pointer;
  }
</style>
