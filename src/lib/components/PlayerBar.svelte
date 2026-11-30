<script lang="ts">
  import { player } from '../stores/player.svelte.ts'
  import { playerMorph } from '../stores/player-morph.svelte.ts'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { useLyrics } from '../composables/useLyrics.svelte.ts'
  import type { PlayerGestureController } from '../player-motion/gesture.ts'
  import MobileMiniPlayer from './MobileMiniPlayer.svelte'
  import Icon from './ui/Icon.svelte'

  let { onOpenSheet, onToggleQueue, showQueuePanel = false }: {
    onOpenSheet: (origin: Element) => void
    onToggleQueue: () => void
    showQueuePanel?: boolean
  } = $props()

  const lyrics = useLyrics()
  const lyric = $derived(player.playing && !player.loading ? lyrics.lyrics[lyrics.highlightIndex] : undefined)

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
  morphHidden={playerMorph.active}
>
  {#snippet beforePlay()}
    <button class="desktop-mini-extra desktop-mini-button" type="button" aria-label="上一首" disabled={!player.id} onclick={() => player.prev()}>
      <Icon name="prev" size={21} fill="currentColor" />
    </button>
  {/snippet}
  {#snippet afterPlay()}
    <button class="desktop-mini-extra desktop-mini-button" type="button" aria-label="下一首" disabled={!player.id} onclick={() => player.next()}>
      <Icon name="next" size={21} fill="currentColor" />
    </button>
    <div class="desktop-mini-extra desktop-mini-volume">
      <button class="desktop-mini-button" class:active={showVolume} type="button" bind:this={volumeButton}
        aria-label="音量" aria-expanded={showVolume} onkeydown={closeVolumeOnEscape} onclick={(event) => { event.stopPropagation(); showVolume = !showVolume }}>
        <Icon name={player.volume > 0 ? 'volume-full' : 'volume-off'} size={21} strokeWidth={2.4} />
      </button>
      {#if showVolume}
        <div class="desktop-mini-volume__panel">
          <input type="range" aria-label="调整音量" min="0" max="100" step="1" value={Math.round(player.volume * 100)}
            onkeydown={closeVolumeOnEscape} oninput={(event) => player.setVolume(event.currentTarget.valueAsNumber / 100)} />
        </div>
      {/if}
    </div>
  {/snippet}
</MobileMiniPlayer>

<style>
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
  .desktop-mini-button:is(:hover, .active) { background: var(--bg-hover); color: var(--text); }
  .desktop-mini-button:disabled { opacity: .45; cursor: default; }
  .desktop-mini-volume { position: relative; flex: none; }
  .desktop-mini-volume__panel {
    position: absolute;
    z-index: 1;
    inset: auto 0 calc(100% + 12px) auto;
    padding: 8px 14px;
    background: var(--bg-surface);
    border: 1px solid var(--border);
    border-radius: var(--radius-lg);
    box-shadow: 0 4px 18px rgb(0 0 0 / .14);
  }
  .desktop-mini-volume__panel input { display: block; width: 120px; accent-color: var(--accent); }
</style>
