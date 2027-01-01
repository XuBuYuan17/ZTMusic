<script lang="ts">
  import { onDestroy } from 'svelte'
  import { fade } from 'svelte/transition'
  import { mobileSheet, mobileSheetTiming } from '../app/mobile-interaction.ts';
  import { afterLayout } from '../app/after-layout.ts'
  import SheetHandle from './ui/SheetHandle.svelte'
  import { dialogFocus, desktopFeedback, desktopPanel, reducedMotion } from '../app/desktop-motion.ts'
  import type { SongId } from '../types/music.ts'
  import type { CompactTrack, CompactArtist } from '../player/queue.ts'
  import { player } from '../stores/player.svelte.ts'
  import { formatDuration } from '../format.ts'
  import { coverUrl } from '../utils/image.ts'
  import { extractCover } from '../utils/normalize.ts'
  import ArtistNames from './ArtistNames.svelte'
  import Icon from './ui/Icon.svelte'
  import IconActionButton from './ui/IconActionButton.svelte'
  import QueueEditFeedback from './QueueEditFeedback.svelte'
  import { queueEdits } from '../stores/queue-edits.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { openArtistRef } from '../app/nav-refs.ts'
  import { createQueueDrag } from './queue-drag.ts'

  let { show = false, onClose, onOpenArtist = openArtistRef, mobileVisible = false }: {
    show?: boolean
    onClose?: () => void
    onOpenArtist?: (id: number | null) => void
    mobileVisible?: boolean
  } = $props()
  let pendingIndex = $state<number | null>(null)
  function handleOpenArtist(id: SongId): void {
    onOpenArtist?.(id as number | null)
  }
  function handlePlayTrack(track: CompactTrack, index: number): void {
    pendingIndex = index
    player.playTrack(track, index)
  }
  function handleRemove(e: MouseEvent, index: number): void {
    e.stopPropagation()
    const removal = queueEdits.capture(index); if (player.removeQueueItem(index)) queueEdits.remember(removal)
  }

  function handleItemKeyDown(e: KeyboardEvent, track: CompactTrack, index: number): void {
    if (e.target !== e.currentTarget) return
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault()
      handlePlayTrack(track, index)
    }
  }

  function handleBackdropKeyDown(e: KeyboardEvent): void {
    if (e.key === 'Escape' || e.key === 'Enter' || e.key === ' ') {
      e.preventDefault()
      onClose?.()
    }
  }

  function scrollToCurrent(behavior: ScrollBehavior = 'smooth'): void {
    if (!queueListEl) return
    const item = queueListEl.querySelector<HTMLElement>('.queue-item.active')
    if (!item) return
    const container = queueListEl
    const itemTop = item.offsetTop - container.offsetTop
    const itemHeight = item.offsetHeight
    const containerHeight = container.clientHeight
    const centerTarget = itemTop - containerHeight / 2 + itemHeight / 2
    if (itemTop < containerHeight / 2) {
      container.scrollTo({ top: 0, behavior })
      return
    }
    container.scrollTo({ top: centerTarget, behavior })
  }

  let queueListEl = $state<HTMLDivElement | null>(null)
  const drag = createQueueDrag({
    list: () => queueListEl,
    queue: () => player.queue,
    move: (from, to) => { player.moveQueueItem(from, to) },
    isMobile: () => mobileVisible,
  })
  onDestroy(() => drag.destroy())

  $effect(() => {
    if (pendingIndex !== null && (player.error || (player.queueIndex === pendingIndex && !player.loading))) pendingIndex = null
  })

  function handleQueueItemClick(track: CompactTrack, index: number): void {
    if (drag.ignoreClick()) return
    handlePlayTrack(track, index)
  }

  function backToPlaylist(): void {
    if (router.returnToPlaylist()) onClose?.()
  }

  function moveByKey(event: KeyboardEvent, index: number): void {
    if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return
    event.preventDefault()
    event.stopPropagation()
    const target = index + (event.key === 'ArrowUp' ? -1 : 1)
    if (player.moveQueueItem(index, target)) {
      requestAnimationFrame(() => queueListEl?.querySelector<HTMLElement>('[data-queue-index="' + target + '"] .queue-drag-handle')?.focus())
    }
  }

  $effect(() => { if (show) return () => { queueEdits.cancelClear(); drag.cancel() } })

  $effect(() => {
    if (show && player.queue.length) {
      const behavior = mobileVisible || reducedMotion() ? 'auto' : 'smooth'
      return afterLayout(() => { if (show) scrollToCurrent(behavior) })
    }
  })

  function queueOut(node: Element, options: { duration?: number }, context: { direction?: 'in' | 'out' | 'both' }) {
    return document.documentElement.classList.contains('mobile-runtime')
      ? mobileSheet(node as HTMLElement, options, context)
      : desktopPanel(node, {}, context)
  }

</script>

{#if show}
  <!-- svelte-ignore a11y_click_events_have_key_events -->
  <div class="queue-panel-backdrop" class:queue-panel-mobile-visible={mobileVisible} transition:fade={{ duration: mobileVisible && !reducedMotion() ? mobileSheetTiming.backdrop : 0 }} role="button" tabindex="0" aria-label="关闭面板" onclick={onClose} onkeydown={handleBackdropKeyDown}></div>
  <div class="queue-panel" in:mobileSheet={{ duration: 360 }} out:queueOut={{ duration: 260 }} use:dialogFocus={() => onClose?.()} use:desktopFeedback role="dialog" aria-modal={mobileVisible ? true : undefined} tabindex="-1" aria-label="播放队列" class:queue-panel-mobile-visible={mobileVisible}>
    <SheetHandle onClose={() => onClose?.()} />
    <div class="queue-header">
      <div class="queue-heading">
        <div class="queue-title">播放列表</div>
        {#if mobileVisible && player.queue.length > 0}
          <div class="queue-subtitle">{player.queue.length} 首 · 正在播放第 {player.queueIndex + 1} 首</div>
        {/if}
      </div>
      <div class="queue-header-actions">
        {#if router.canReturnToPlaylist}
          <button type="button" class="queue-return-btn" onclick={backToPlaylist} title="返回当前队列所属歌单" aria-label="返回歌单">
            <Icon name="arrow-left" size={14} /><span>返回歌单</span>
          </button>
        {/if}
        <IconActionButton class="queue-close-btn" icon="music" size={18} label="定位当前歌曲" disabled={player.queueIndex < 0} onclick={() => scrollToCurrent(reducedMotion() ? 'auto' : 'smooth')} />
        <button class="queue-clear-btn" onclick={queueEdits.askClear} disabled={player.queue.length === 0}>
          清除
        </button>
        <IconActionButton class="queue-close-btn" icon="close" size={18} label="关闭" onclick={() => onClose?.()} />
      </div>
    </div>
    <QueueEditFeedback />
    <div class="queue-list" bind:this={queueListEl}>
      {#if player.queue.length === 0}
        <div class="queue-empty">
          <div class="queue-empty-icon">
            <Icon name="music" size={48} strokeWidth={1.2} />
          </div>
          <div class="queue-empty-text">暂无播放列表</div>
        </div>
      {:else}
        {#each player.queue as track, i}
          {@const cover = extractCover(track)}
          <!-- svelte-ignore a11y_no_noninteractive_tabindex (mobile rows group independent controls; desktop rows remain keyboard buttons) -->
          <div
            class="queue-item"
            class:active={player.queueIndex === i && !(pendingIndex === i && player.loading)}
            class:pending={pendingIndex === i && player.loading}
            data-queue-index={i}
            role={mobileVisible ? 'group' : 'button'}
            tabindex={mobileVisible ? -1 : 0}
            onpointerdown={(event) => drag.pointerDown(event, i)}
            onclick={() => handleQueueItemClick(track, i)}
            onkeydown={(e) => handleItemKeyDown(e, track, i)}
          >
            {#if mobileVisible}<button class="queue-item-open" type="button" aria-label={`播放 ${track.name}`} aria-busy={pendingIndex === i && player.loading} onclick={(e) => { e.stopPropagation(); handleQueueItemClick(track, i) }}></button>{/if}
            <div class="queue-item-cover">
              {#if cover}
                <img
                  src={coverUrl(cover, 100)}
                  alt={track.name}
                  loading="lazy"
                  referrerpolicy="no-referrer" decoding="async" />
              {:else}
                <div class="queue-item-cover-placeholder">
                  <Icon name="music" size={20} strokeWidth={1.5} />
                </div>
              {/if}
            </div>
            <div class="queue-item-info">
              <div class="queue-item-title">{track.name}</div>
              <div class="queue-item-artist">
                <ArtistNames artists={track.ar || (track as CompactTrack & { artists?: CompactArtist[] }).artists || []} onOpenArtist={handleOpenArtist} />
              </div>
            </div>
            <div class="queue-item-duration">
              {formatDuration(track.dt || (track as CompactTrack & { duration?: number }).duration || 0)}
            </div>
            <button class="queue-drag-handle" type="button" aria-label={'拖动调整 ' + track.name + ' 的顺序'} title="拖动调整顺序" disabled={player.queue.length < 2}
              onclick={event => event.stopPropagation()} onkeydown={event => moveByKey(event, i)}>
              <Icon name="menu" size={16} />
            </button>
            <button class="queue-item-remove" onclick={(e) => handleRemove(e, i)} aria-label="移除" title="移除">
              <Icon name="trash" size={17} />
            </button>
          </div>
        {/each}
      {/if}
    </div>
  </div>
{/if}

<style>
  .queue-panel-backdrop {
    position: fixed;
    inset: 0;
    z-index: var(--z-overlay);
  }

  .queue-panel {
    position: fixed;
    top: 12px;
    right: 12px;
    bottom: 12px;
    width: 340px;
    background: var(--bg-elevated);
    border-radius: var(--radius-lg);
    border: 1px solid var(--border);
    box-shadow: var(--shadow-md);
    z-index: calc(var(--z-overlay) + 1);
    display: flex;
    flex-direction: column;
    overflow: hidden;
  }

  /* 队列跟随运行时布局，而非窗口宽度；移动端动效交给 mobileSheet。 */
  :global(html.is-desktop:not(.mobile-runtime)) .queue-panel {
    padding-top: calc(var(--win-ctrl-height) + 4px);
  }

  @media (prefers-reduced-motion: no-preference) {
    :global(html:not(.mobile-runtime)) .queue-panel {
      animation: slideIn var(--motion-panel) var(--ease-out);
    }
  }

  @keyframes slideIn {
    from {
      opacity: 0;
      transform: translateX(20px);
    }
    to {
      opacity: 1;
      transform: translateX(0);
    }
  }

  .queue-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding: 8px 14px 12px 16px;
    border-bottom: 1px solid var(--border);
  }

  .queue-header-actions {
    display: flex;
    align-items: center;
    gap: 4px;
    min-width: 0;
  }

  .queue-return-btn {
    display: inline-flex; align-items: center; gap: 4px; height: 30px; padding: 0 10px; margin-right: 2px;
    border: 1px solid var(--border); border-radius: 999px; background: transparent;
    color: var(--text-secondary); font: inherit; font-size: 12px; font-weight: 500; white-space: nowrap; cursor: pointer;
    transition: background-color var(--motion-feedback), color var(--motion-feedback), border-color var(--motion-feedback);
  }
  .queue-return-btn:hover { background: var(--bg-hover); color: var(--text); border-color: var(--border-strong); }
  .queue-return-btn:active { background: var(--bg-active); color: var(--text); }
  .queue-return-btn:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  :global(html.mobile-runtime) .queue-return-btn { width: 40px; height: 40px; padding: 0; margin-right: 0; justify-content: center; }
  :global(html.mobile-runtime) .queue-return-btn span { display: none; }

  .queue-heading { min-width: 0; }

  .queue-subtitle {
    margin-top: 3px;
    color: var(--text-secondary);
    font-size: 12px;
    font-variant-numeric: tabular-nums;
  }

  .queue-panel :global(.queue-close-btn) {
    width: 32px;
    height: 32px;
    display: flex;
    align-items: center;
    justify-content: center;
    background: none;
    border: none;
    color: var(--text-tertiary);
    cursor: pointer;
    border-radius: 50%;
    transition: background-color var(--motion-feedback), color var(--motion-feedback), opacity var(--motion-feedback);
  }

  .queue-panel :global(.queue-close-btn:active) {
    scale: 1;
    background: var(--bg-active);
    color: var(--text);
  }

  .queue-title {
    font-size: 18px;
    font-weight: 700;
    letter-spacing: 0;
  }

  .queue-clear-btn {
    background: none;
    border: none;
    color: var(--accent);
    font-size: 14px;
    font-weight: 500;
    cursor: pointer;
    padding: 4px 8px;
    border-radius: var(--radius-xs);
    transition: background-color var(--motion-feedback), color var(--motion-feedback), opacity var(--motion-feedback);
  }

  .queue-clear-btn:hover:not(:disabled) {
    background: var(--accent-bg);
  }

  .queue-clear-btn:disabled {
    opacity: 0.4;
    cursor: not-allowed;
  }

  .queue-list {
    flex: 1;
    overflow-y: auto;
    padding: 8px 0;
  }

  .queue-list::-webkit-scrollbar {
    width: 4px;
  }

  .queue-list::-webkit-scrollbar-track {
    background: transparent;
  }

  .queue-list::-webkit-scrollbar-thumb {
    background: rgba(128, 128, 128, 0.15);
    border-radius: 2px;
  }

  .queue-list:global(.is-reordering) { user-select: none; cursor: grabbing; }
  .queue-list:global(.is-reordering) .queue-item { cursor: grabbing; }

  .queue-item {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 9px 14px 9px 16px;
    cursor: grab;
    transition: background 0.12s, opacity 0.15s, box-shadow 0.18s ease;
    width: 100%;
    text-align: left;
    border: none;
    position: relative;
    user-select: none;
    content-visibility: auto;
    contain-intrinsic-size: auto 56px;
  }
  .queue-item:global(.is-dragging),
  .queue-item:global(.is-dragging):hover {
    z-index: 6;
    cursor: grabbing;
    background: var(--bg-elevated);
    border-radius: var(--radius-md);
    box-shadow: 0 12px 28px rgba(0, 0, 0, 0.22), 0 0 0 1px var(--border);
    opacity: 0.98;
  }
  .queue-item:global(.is-shifting) { will-change: transform; }

  .queue-drag-handle {
    width: 28px; height: 28px; flex: none; display: inline-grid; place-items: center; padding: 0;
    border: 0; border-radius: 50%; background: transparent; color: var(--text-tertiary);
    cursor: grab; opacity: 0.55; touch-action: none;
    transition: opacity 0.15s ease, background-color 0.14s ease, color 0.14s ease;
  }
  .queue-item:hover .queue-drag-handle, .queue-item:focus-within .queue-drag-handle, .queue-item:global(.is-dragging) .queue-drag-handle { opacity: 1; }
  .queue-drag-handle:hover { background: var(--bg-hover); color: var(--text); }
  .queue-drag-handle:disabled { opacity: 0.25; cursor: default; }
  .queue-drag-handle:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }
  :global(html.mobile-runtime) .queue-drag-handle { opacity: 1; }

  .queue-item:hover {
    background: var(--bg-hover);
  }

  .queue-item.active {
    color: var(--accent);
    background: var(--accent-bg);
  }

  .queue-item.active .queue-item-title {
    font-weight: 700;
  }

  .queue-item-cover {
    width: 44px;
    height: 44px;
    border-radius: var(--radius-xs);
    overflow: hidden;
    flex-shrink: 0;
    background: var(--bg-layer);
  }

  .queue-item-cover img {
    width: 100%;
    height: 100%;
    object-fit: cover;
  }

  .queue-item-cover-placeholder {
    width: 100%;
    height: 100%;
    display: flex;
    align-items: center;
    justify-content: center;
    color: var(--text-tertiary);
  }

  .queue-item-info {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .queue-item-title {
    font-size: 14px;
    font-weight: 500;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .queue-item-artist {
    font-size: 12px;
    color: var(--text-secondary);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .queue-item-duration {
    font-size: 12px;
    color: var(--text-tertiary);
    flex-shrink: 0;
    font-variant-numeric: tabular-nums;
  }

  .queue-item-remove {
    width: 28px;
    height: 28px;
    display: flex;
    align-items: center;
    justify-content: center;
    border: none;
    border-radius: 50%;
    background: transparent;
    color: var(--text-tertiary);
    cursor: pointer;
    opacity: 0;
    flex-shrink: 0;
    transition: opacity 0.15s, background 0.15s, color 0.15s;
  }
  .queue-item-remove:hover { background: var(--danger-bg, rgba(255, 59, 48, 0.12)); color: var(--danger); }
  .queue-item:hover .queue-item-remove { opacity: 1; }

  .queue-empty {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    padding: 60px 20px;
    text-align: center;
  }

  .queue-empty-icon {
    color: var(--text-tertiary);
    opacity: 0.5;
    margin-bottom: 12px;
  }

  .queue-empty-text {
    color: var(--text-secondary);
    font-size: 14px;
  }

</style>
