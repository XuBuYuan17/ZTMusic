<script lang="ts">
  import { onDestroy } from 'svelte'
  import DiscoverSongRow from './DiscoverSongRow.svelte'
  import { toSongRows } from './song-row.ts'
  import { player } from '../stores/player.svelte.ts'
  import Icon from './ui/Icon.svelte'

  interface SongItem {
    id?: unknown
    name?: unknown
    picUrl?: unknown
    ar?: unknown
    artists?: unknown
  }

  let {
    songs = [],
    loading = false,
    mobile = false,
    title = '新歌速递',
    onPlaySong,
    onPlayAll,
    onRefresh,
    onOpenArtist,
    bindSongRow,
  }: {
    songs?: SongItem[]
    loading?: boolean
    mobile?: boolean
    title?: string
    onPlaySong?: (song: SongItem) => void
    onPlayAll?: (songs: SongItem[]) => void
    onRefresh?: () => void | Promise<void>
    bindSongRow?: (song: SongItem) => { oncontextmenu: (event: MouseEvent) => void }
    onOpenArtist?: (id: unknown) => void
  } = $props()

  const BATCH_SIZE = 6
  const rows = $derived(toSongRows(songs))
  const batchCount = $derived(Math.max(1, Math.ceil(rows.length / BATCH_SIZE)))
  let batchIndex = $state(0)
  const safeBatch = $derived(Math.min(batchIndex, batchCount - 1))
  const visibleRows = $derived(rows.slice(safeBatch * BATCH_SIZE, safeBatch * BATCH_SIZE + BATCH_SIZE))
  const visibleSongs = $derived(songs.slice(safeBatch * BATCH_SIZE, safeBatch * BATCH_SIZE + BATCH_SIZE))
  const rowActions = $derived(bindSongRow ? (track: unknown) => bindSongRow(track as SongItem) : null)

  let spinning = $state(false)
  let refreshing = $state(false)
  let alive = true
  let spinTimer: ReturnType<typeof setTimeout> | undefined
  let swapTimer: ReturnType<typeof setTimeout> | undefined
  onDestroy(() => {
    alive = false
    clearTimeout(spinTimer)
    clearTimeout(swapTimer)
  })

  function playRow(row: (typeof visibleRows)[number]): void {
    onPlaySong?.(row.source as SongItem)
  }

  function playAll(): void {
    const first = visibleRows[0]
    if (!first) return
    if (onPlayAll) onPlayAll(visibleSongs)
    else onPlaySong?.(first.source as SongItem)
  }

  async function refreshBatch(): Promise<void> {
    if (spinning) return
    spinning = true
    refreshing = true
    clearTimeout(spinTimer)
    spinTimer = setTimeout(() => { spinning = false }, 520)
    try {
      if (batchCount > 1) {
        await new Promise<void>(resolve => { swapTimer = setTimeout(resolve, 180) })
        if (!alive) return
        batchIndex = (safeBatch + 1) % batchCount
      } else if (onRefresh) {
        await Promise.resolve(onRefresh())
        if (!alive) return
      } else {
        await new Promise<void>(resolve => { swapTimer = setTimeout(resolve, 180) })
        if (!alive) return
      }
    } catch {
      // 刷新失败时保留当前这一批
    } finally {
      if (alive) refreshing = false
    }
  }
</script>

{#if loading || songs.length}
  <section class="music-discovery-section songs-radio" class:is-mobile={mobile} aria-label={title} aria-busy={loading && !songs.length}>
    <div class="music-section-head guess-head">
      <h2>{title}</h2>
      <div class="guess-actions">
        <button type="button" class="guess-action guess-action--primary" disabled={!visibleRows.length} onclick={playAll}>
          <Icon name="play" size={10} fill="currentColor" /><span>播放全部</span>
        </button>
        <button type="button" class="guess-action" class:is-spinning={spinning} disabled={spinning}
          aria-label="换一批" onclick={() => void refreshBatch()}>
          <Icon name="refresh" size={13} strokeWidth={2.2} /><span class="guess-action__label">换一批</span>
        </button>
      </div>
    </div>

    <div class="guess-grid" class:is-refreshing={refreshing}>
      {#if loading && !rows.length}
        {#each Array(6) as _, index (index)}
          <div class="djr-skeleton" aria-hidden="true">
            <span class="sk-cover skeleton-block"></span>
            <span class="sk-lines"><i class="sk-line skeleton-block"></i><i class="sk-line short skeleton-block"></i></span>
          </div>
        {/each}
      {:else}
        {#each visibleRows as row, index (row.id + ':' + index)}
          <DiscoverSongRow {row} {index} current={player.id != null && String(player.id) === String(row.id)} playing={player.playing}
            {rowActions} onPlay={playRow} {onOpenArtist} />
        {/each}
      {/if}
    </div>
  </section>
{/if}

<style>
  .songs-radio { min-width: 0; }
  .guess-head { align-items: center; gap: 10px; }
  .guess-head h2 { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .guess-actions { display: flex; align-items: center; gap: 8px; flex: none; }

  .guess-action {
    height: 30px; padding: 0 12px; display: inline-flex; align-items: center; justify-content: center; gap: 5px;
    border: 1px solid var(--border); border-radius: 999px; background: var(--bg-elevated);
    color: var(--text-secondary); font: inherit; font-size: 12px; font-weight: 500;
    cursor: pointer; white-space: nowrap;
    transition: background-color 0.15s ease, color 0.15s ease, border-color 0.15s ease, transform 0.14s cubic-bezier(0.22, 1, 0.36, 1);
  }
  .guess-action:hover:not(:disabled) { background: var(--bg-hover); color: var(--text); }
  .guess-action:active:not(:disabled) { transform: scale(0.95); }
  .guess-action:disabled { opacity: 0.5; cursor: default; }
  .guess-action:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .guess-action--primary { background: var(--accent); border-color: var(--accent); color: #ffffff; }
  .guess-action--primary:hover:not(:disabled) { background: var(--accent); color: #ffffff; filter: brightness(1.06); }
  .guess-action :global(svg) { flex: none; }
  .guess-action.is-spinning :global(svg) { transform: rotate(360deg); transition: transform 0.5s cubic-bezier(0.22, 1, 0.36, 1); }

  .guess-grid {
    display: grid; grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 6px 18px; min-width: 0;
    transition: opacity 0.22s ease, transform 0.3s cubic-bezier(0.22, 1, 0.36, 1);
  }
  .guess-grid.is-refreshing { opacity: 0; transform: translateY(8px) scale(0.99); pointer-events: none; }

  .djr-skeleton { display: flex; align-items: center; gap: 12px; padding: 7px 8px; min-width: 0; }
  .sk-cover { width: 48px; height: 48px; flex: none; border-radius: var(--radius-md); }
  .sk-lines { flex: 1; display: grid; gap: 8px; }
  .sk-line { display: block; width: 72%; height: 10px; border-radius: 999px; }
  .sk-line.short { width: 44%; height: 8px; }

  .songs-radio.is-mobile .guess-head { gap: 8px; }
  .songs-radio.is-mobile .guess-head h2 { font-size: 18px; }
  .songs-radio.is-mobile .guess-action { position: relative; height: 30px; padding: 0 11px; gap: 5px; font-size: 12px; }
  .songs-radio.is-mobile .guess-action::before { content: ''; position: absolute; left: 0; right: 0; top: 50%; height: 44px; transform: translateY(-50%); }
  .songs-radio.is-mobile .guess-action:not(.guess-action--primary) { width: 30px; padding: 0; }
  .songs-radio.is-mobile .guess-action:not(.guess-action--primary) .guess-action__label { display: none; }
  .songs-radio.is-mobile .guess-actions { gap: 8px; }
  .songs-radio.is-mobile .guess-grid {
    grid-auto-flow: column; grid-template-columns: none; grid-template-rows: repeat(3, auto); grid-auto-columns: 92%;
    gap: 2px 8px; overflow-x: auto; scroll-snap-type: x mandatory; scrollbar-width: none;
    margin: 0 calc(-1 * var(--mobile-content-gutter, 18px));
    padding: 0 var(--mobile-content-gutter, 18px) 6px;
    scroll-padding-left: var(--mobile-content-gutter, 18px);
    -webkit-overflow-scrolling: touch;
  }
  .songs-radio.is-mobile .guess-grid::-webkit-scrollbar { display: none; }
  .songs-radio.is-mobile .djr-skeleton { padding: 6px; }
  .songs-radio.is-mobile .sk-cover { width: 52px; height: 52px; }

  @media (prefers-reduced-motion: reduce) {
    .guess-action, .guess-grid { transition: none; }
  }
</style>