<script lang="ts">
  import type { SongRowData } from '../song-row.ts'
  import { withRowKeys } from '../song-row.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { openArtistRef } from '../../app/nav-refs.ts'
  import SearchTrackRow from './SearchTrackRow.svelte'

  let {
    rows = [],
    variant = 'grid',
    keyword = '',
    rowActions = null,
    onPlay,
    onNext,
    onOpenArtist = openArtistRef,
  }: {
    rows?: SongRowData[]
    variant?: 'grid' | 'full'
    keyword?: string
    rowActions?: ((track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) | null
    onPlay?: (row: SongRowData) => void
    onNext?: (row: SongRowData) => void
    onOpenArtist?: (id: unknown) => void
  } = $props()

  const keyed = $derived(withRowKeys(rows))
  const isCurrent = (row: SongRowData) => player.id != null && (player.id === row.id || String(player.id) === String(row.id))
</script>

<div class="sr-track-surface" class:full={variant === 'full'}>
  {#if variant === 'full' && rows.length}
    <div class="sr-track-head" aria-hidden="true">
      <span></span>
      <span>歌曲 / 歌手</span>
      <span>专辑</span>
      <span>音源</span>
      <span class="sr-track-head__dur">时长</span>
      <span class="sr-track-head__act">操作</span>
    </div>
  {/if}
  {#if rows.length}
    <div class="sr-tracks" class:full={variant === 'full'} role="list">
      {#each keyed as { key, row } (key)}
        <SearchTrackRow
          {row}
          {variant}
          {keyword}
          {rowActions}
          current={isCurrent(row)}
          playing={isCurrent(row) && player.playing}
          onPlay={(entry) => onPlay?.(entry)}
          onNext={(entry) => onNext?.(entry)}
          {onOpenArtist}
        />
      {/each}
    </div>
  {:else if variant === 'full'}
    <p class="sr-track-empty">当前筛选条件下暂无单曲结果</p>
  {/if}
</div>

<style>
  .sr-track-surface { min-width: 0; }
  .sr-tracks { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 4px 20px; min-width: 0; }
  .sr-tracks.full { grid-template-columns: minmax(0, 1fr); gap: 2px; }

  .sr-track-head {
    display: grid;
    grid-template-columns: 46px minmax(0, 1.55fr) minmax(0, 1fr) 64px 66px 84px;
    align-items: center;
    gap: 12px;
    padding: 0 10px 6px 8px;
    color: var(--text-tertiary);
    font-size: 11px;
    line-height: 16px;
    font-weight: 500;
  }
  .sr-track-head__dur { text-align: right; }
  .sr-track-head__act { text-align: center; }

  :global(html.mobile-runtime) .sr-tracks { grid-template-columns: minmax(0, 1fr); gap: 2px; }
  :global(html.mobile-runtime) .sr-track-head { display: none; }
  .sr-track-empty { margin: 0; padding: 36px 0; color: var(--text-tertiary); font-size: 13px; text-align: center; }
</style>
