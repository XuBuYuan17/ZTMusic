<script lang="ts">
  import { fade } from 'svelte/transition'
  import { mobileSheet, mobileSheetTiming } from '../app/mobile-interaction.ts';
  import { afterLayout } from '../app/after-layout.ts'
  import SheetHandle from './ui/SheetHandle.svelte'
  import { dialogFocus, desktopFeedback, reducedMotion } from '../app/desktop-motion.ts'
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

  let { show = false, onClose, onOpenArtist, mobileVisible = false }: {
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
  let dragIndex = $state<number | null>(null)
  let dragOverIndex = $state<number | null>(null)

  $effect(() => {
    if (pendingIndex !== null && (player.error || (player.queueIndex === pendingIndex && !player.loading))) pendingIndex = null
  })

  function handleDragStart(e: DragEvent, index: number): void {
    dragIndex = index
    e.dataTransfer!.effectAllowed = 'move'
  }

  function handleDragOver(e: DragEvent, index: number): void {
    e.preventDefault()
    e.dataTransfer!.dropEffect = 'move'
    if (dragOverIndex !== index) dragOverIndex = index
  }

  function handleDragLeave(): void {
    dragOverIndex = null
  }

  function handleDrop(e: DragEvent, index: number): void {
    e.preventDefault()
    const from = dragIndex
    if (from === null || from === index) { dragIndex = null; dragOverIndex = null; return }
    player.moveQueueItem(from, index)
    dragIndex = null
    dragOverIndex = null
  }

  function handleDragEnd(): void {
    dragIndex = null
    dragOverIndex = null
  }

  let touchDrag: { pointer: number; queue: readonly CompactTrack[]; y: number } | null = null
  let scrollFrame = 0

  function beginTouchDrag(event: PointerEvent, index: number): void {
    if (event.button !== 0 || touchDrag || player.queue.length < 2) return
    event.stopPropagation()
    const handle = event.currentTarget as HTMLElement
    handle.setPointerCapture(event.pointerId)
    touchDrag = { pointer: event.pointerId, queue: player.queue, y: event.clientY }
    dragIndex = index
    dragOverIndex = index
  }

  function updateTouchDrag(): void {
    scrollFrame = 0
    const list = queueListEl
    if (!touchDrag || !list || touchDrag.queue !== player.queue) return
    const bounds = list.getBoundingClientRect()
    const edge = 40
    const y = touchDrag.y
    const speed = y < bounds.top + edge ? -Math.min(12, (bounds.top + edge - y) / 4)
      : y > bounds.bottom - edge ? Math.min(12, (y - bounds.bottom + edge) / 4) : 0
    const previous = list.scrollTop
    if (speed) list.scrollTop += speed
    const hit = document.elementFromPoint(bounds.left + bounds.width / 2, Math.max(bounds.top + 1, Math.min(y, bounds.bottom - 1)))
      ?.closest<HTMLElement>('[data-queue-index]')
    if (hit && list.contains(hit)) dragOverIndex = Number(hit.dataset.queueIndex)
    if (list.scrollTop !== previous) scrollFrame = requestAnimationFrame(updateTouchDrag)
  }

  function moveTouchDrag(event: PointerEvent): void {
    if (!touchDrag || event.pointerId !== touchDrag.pointer) return
    touchDrag.y = event.clientY
    if (!scrollFrame) scrollFrame = requestAnimationFrame(updateTouchDrag)
  }

  function finishTouchDrag(event?: PointerEvent, cancelled = false): void {
    if (!touchDrag || (event && event.pointerId !== touchDrag.pointer)) return
    const sameQueue = touchDrag.queue === player.queue
    if (!cancelled && sameQueue && scrollFrame) {
      cancelAnimationFrame(scrollFrame)
      updateTouchDrag()
    }
    const from = dragIndex
    const to = dragOverIndex
    touchDrag = null
    if (scrollFrame) cancelAnimationFrame(scrollFrame)
    scrollFrame = 0
    handleDragEnd()
    if (!cancelled && sameQueue && from !== null && to !== null && from !== to) player.moveQueueItem(from, to)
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

  $effect(() => { if (show) return () => { queueEdits.cancelClear(); if (mobileVisible) finishTouchDrag(undefined, true) } })

  $effect(() => {
    if (show && player.queue.length) {
      const behavior = mobileVisible || reducedMotion() ? 'auto' : 'smooth'
      return afterLayout(() => { if (show) scrollToCurrent(behavior) })
    }
  })

</script>

{#if show}
  <!-- svelte-ignore a11y_click_events_have_key_events -->
  <div class="queue-panel-backdrop" class:queue-panel-mobile-visible={mobileVisible} transition:fade={{ duration: mobileVisible && !reducedMotion() ? mobileSheetTiming.backdrop : 0 }} role="button" tabindex="0" aria-label="关闭面板" onclick={onClose} onkeydown={handleBackdropKeyDown}></div>
  <div class="queue-panel" in:mobileSheet out:mobileSheet use:dialogFocus={() => onClose?.()} use:desktopFeedback role="dialog" aria-modal={mobileVisible ? true : undefined} tabindex="-1" aria-label="播放队列" class:queue-panel-mobile-visible={mobileVisible}>
    <SheetHandle onClose={() => onClose?.()} />
    <div class="queue-header">
      <div class="queue-heading">
        <div class="queue-title">播放列表</div>
        {#if mobileVisible && player.queue.length > 0}
          <div class="queue-subtitle">{player.queue.length} 首 · 正在播放第 {player.queueIndex + 1} 首</div>
        {/if}
      </div>
      <div class="queue-header-actions">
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
            class:drag-over={dragOverIndex === i}
            class:dragging={dragIndex === i}
            class:drag-after={mobileVisible && dragIndex !== null && dragIndex < i}
            data-queue-index={i}
            draggable={!mobileVisible}
            role={mobileVisible ? 'group' : 'button'}
            tabindex={mobileVisible ? -1 : 0}
            onclick={() => handlePlayTrack(track, i)}
            onkeydown={(e) => handleItemKeyDown(e, track, i)}
            ondragstart={(e) => handleDragStart(e, i)}
            ondragover={(e) => handleDragOver(e, i)}
            ondragleave={handleDragLeave}
            ondrop={(e) => handleDrop(e, i)}
            ondragend={handleDragEnd}
          >
            {#if mobileVisible}<button class="queue-item-open" type="button" aria-label={`播放 ${track.name}`} aria-busy={pendingIndex === i && player.loading} onclick={(e) => { e.stopPropagation(); handlePlayTrack(track, i) }}></button>{/if}
            <div class="queue-item-cover">
              {#if cover}
                <img
                  src={coverUrl(cover, 100)}
                  alt={track.name}
                  loading="lazy"
                  referrerpolicy="no-referrer"
                />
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
            {#if mobileVisible}
              <button class="queue-drag-handle" type="button" aria-label={'拖动调整 ' + track.name + ' 的顺序'} disabled={player.queue.length < 2}
                onclick={event => event.stopPropagation()} onpointerdown={event => beginTouchDrag(event, i)}
                onpointermove={moveTouchDrag} onpointerup={event => finishTouchDrag(event)} onpointercancel={event => finishTouchDrag(event, true)}
                onlostpointercapture={event => finishTouchDrag(event, true)} onkeydown={event => moveByKey(event, i)}>
                <Icon name="menu" size={16} />
              </button>
            {/if}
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
    background: var(--bg-surface);
    backdrop-filter: blur(40px) saturate(180%);
    -webkit-backdrop-filter: blur(40px) saturate(180%);
    border-radius: var(--radius-lg);
    border: 1px solid var(--border);
    box-shadow: var(--shadow-md);
    z-index: calc(var(--z-overlay) + 1);
    display: flex;
    flex-direction: column;
    overflow: hidden;
    animation: slideIn var(--dur-slow) var(--ease-out);
  }

  /* 桌面自定义标题栏：面板从标题栏下方 12px 开始；≤760px 是移动底部 sheet，不避让 */
  @media (min-width: 761px) {
    :global(html.desktop-titlebar) .queue-panel {
      top: calc(var(--titlebar-h) + 12px);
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
    padding: 20px 20px 16px;
    border-bottom: 1px solid var(--border);
  }

  .queue-header-actions {
    display: flex;
    align-items: center;
    gap: 8px;
  }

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
    transition: all var(--dur-fast);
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
    transition: all var(--dur-fast);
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

  .queue-item {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 20px;
    cursor: grab;
    transition: background 0.1s, opacity 0.15s;
    width: 100%;
    text-align: left;
    border: none;
    position: relative;
  }
  .queue-item:active { cursor: grabbing; }
  .queue-item.dragging { opacity: 0.4; }
  .queue-item.drag-over::before {
    content: '';
    position: absolute;
    top: -1px;
    left: 0;
    right: 0;
    height: 2px;
    background: var(--accent);
  }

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
  .queue-item-remove:hover { background: rgba(255, 59, 48, 0.12); color: #ff3b30; }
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

  @media (max-width: 760px) {
    .queue-panel-backdrop,
    .queue-panel {
      display: none;
    }

    .queue-panel-backdrop.queue-panel-mobile-visible {
      display: block;
      position: fixed;
      inset: 0;
      z-index: 100;
      background: rgba(0, 0, 0, .4);
    }

    .queue-panel.queue-panel-mobile-visible {
      display: flex;
      position: fixed;
      left: 0;
      right: 0;
      top: auto;
      bottom: 0;
      z-index: 101;
      width: 100%;
      height: 68vh;
      max-height: 520px;
      border-radius: var(--radius-lg) var(--radius-lg) 0 0;
      border: 1px solid var(--border);
      border-bottom: none;
      background: var(--bg-surface);
      backdrop-filter: blur(40px) saturate(180%);
      -webkit-backdrop-filter: blur(40px) saturate(180%);
      box-shadow: var(--shadow-lg);
    }

    .queue-panel.queue-panel-mobile-visible .queue-list {
      padding: 8px 0;
      scroll-padding-block: 8px;
    }

    .queue-panel.queue-panel-mobile-visible .queue-item.active {
      margin: 4px 10px;
      width: calc(100% - 20px);
      border-radius: var(--radius-lg);
      box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--accent) 22%, transparent);
    }
  }
</style>
