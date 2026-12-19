<script lang="ts">
  import type { Song, SongId, ProviderArtist, ProviderPlaylist } from '../../types/music.ts'
  import type { SongRowData } from '../song-row.ts'
  import SearchBestMatch from './SearchBestMatch.svelte'
  import SearchCollections from './SearchCollections.svelte'
  import SearchTrackSurface from './SearchTrackSurface.svelte'

  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }
  type HeroTrack = { kind: 'netease' | 'bilibili'; track: Song }

  let {
    heroTrack = null,
    tracks = [],
    artists = [],
    playlists = [],
    keyword = '',
    rowActions = null,
    onPlayHero,
    onNextHero,
    onNextTrack,
    onPlayRow,
    onOpenArtist,
    onOpenAlbum,
    onOpenPlaylist,
    onPrefetchPlaylist,
    onShowAll,
  }: {
    heroTrack?: HeroTrack | null
    tracks?: SongRowData[]
    artists?: ProviderArtist[]
    playlists?: ProviderPlaylist[]
    keyword?: string
    rowActions?: RowBinder | null
    onPlayHero: () => void
    onNextHero: () => void
    onNextTrack: (row: SongRowData) => void
    onPlayRow: (row: SongRowData) => void
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onOpenPlaylist?: (id: SongId, push?: boolean, preview?: unknown) => void
    onPrefetchPlaylist?: (id: SongId) => void
    onShowAll: (category: 'songs' | 'artists' | 'playlists') => void
  } = $props()

  const featuredRows = $derived(tracks
    .filter(row => !heroTrack || String(row.id) !== String(heroTrack.track.id))
    .slice(0, 6))
  const showEmptyTracks = $derived(tracks.length === 0 && (artists.length > 0 || playlists.length > 0))
</script>

<div class="sr-canvas overview-stack">
  {#if heroTrack}
    <section aria-label="最佳匹配">
      <SearchBestMatch track={heroTrack.track} kind={heroTrack.kind} {keyword} onPlay={onPlayHero} onNext={onNextHero} {onOpenArtist} />
    </section>
  {/if}

  {#if featuredRows.length || showEmptyTracks}
    <section class="sr-block" aria-label="单曲">
      <header class="sr-block-head">
        <h2>单曲</h2>
        {#if featuredRows.length}<button type="button" onclick={() => onShowAll('songs')}>查看全部 ›</button>{/if}
      </header>
      {#if featuredRows.length}
        <div class="sr-overview-tracks">
          <SearchTrackSurface rows={featuredRows} variant="grid" {keyword} {rowActions} onPlay={onPlayRow} onNext={onNextTrack} {onOpenArtist} />
        </div>
      {:else}
        <p class="sr-overview-empty">当前筛选条件下暂无单曲</p>
      {/if}
    </section>
  {/if}

  {#if artists.length || playlists.length}
    <SearchCollections {artists} {playlists} category="overview" {onOpenArtist} {onOpenPlaylist} {onPrefetchPlaylist} onShowAll={(category) => onShowAll(category)} />
  {/if}
</div>

<style>
  .overview-stack { display: grid; gap: 28px; min-width: 0; }
  .sr-block { min-width: 0; display: grid; gap: 8px; align-content: start; }
  .sr-block-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; min-width: 0; min-height: 22px; }
  .sr-block-head h2 { margin: 0; font-size: 16px; line-height: 22px; font-weight: 700; }
  .sr-block-head button { min-height: 26px; padding: 0 2px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12.5px; cursor: pointer; }
  .sr-block-head button:hover { color: var(--accent); }
  .sr-block-head button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .sr-overview-tracks { min-width: 0; }
  .sr-overview-empty { margin: 0; padding: 18px 0; color: var(--text-tertiary); font-size: 13px; text-align: center; }

  :global(html.mobile-runtime) .overview-stack { gap: 22px; }
  :global(html.mobile-runtime) .sr-block-head h2 { font-size: 15px; }
  :global(html.mobile-runtime) .sr-overview-tracks :global(.sr-tracks > .tr-row:nth-child(n + 5)) { display: none; }
</style>
