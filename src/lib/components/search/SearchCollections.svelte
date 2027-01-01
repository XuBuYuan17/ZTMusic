<script lang="ts">
  import type { ProviderArtist, ProviderPlaylist, SongId } from '../../types/music.ts'
  import { coverUrl as imageCoverUrl } from '../../utils/image.ts'
  import { queuePlaylist } from '../PlaylistActionSheet.svelte'
  import Icon from '../ui/Icon.svelte'

  let {
    artists = [],
    playlists = [],
    category = 'overview',
    onOpenArtist,
    onOpenPlaylist,
    onPrefetchPlaylist,
    onShowAll,
  }: {
    artists?: ProviderArtist[]
    playlists?: ProviderPlaylist[]
    category?: 'overview' | 'artists' | 'playlists'
    onOpenArtist?: (id: unknown) => void
    onOpenPlaylist?: (id: SongId, push?: boolean, preview?: unknown) => void
    onPrefetchPlaylist?: (id: SongId) => void
    onShowAll?: (category: 'artists' | 'playlists') => void
  } = $props()

  const avatarOf = (artist: ProviderArtist) => artist.picUrl || artist.imageUrl || ''
  const coverOf = (playlist: ProviderPlaylist) => playlist.picUrl || playlist.coverUrl || ''
  const shownPlaylists = $derived(category === 'overview' ? playlists.slice(0, 6) : playlists)
  const shownArtists = $derived(category === 'overview' ? artists.slice(0, 8) : artists)

  function playPlaylist(event: MouseEvent, playlist: ProviderPlaylist): void {
    event.stopPropagation()
    void queuePlaylist(playlist.id, 'play')
  }
</script>

{#snippet playlistCard(playlist: ProviderPlaylist)}
  <article class="sr-playlist-card">
    <div class="sr-playlist-cover">
      <button
        type="button"
        class="sr-playlist-open"
        aria-label={`打开歌单：${playlist.name}`}
        onpointerenter={() => onPrefetchPlaylist?.(playlist.id)}
        onpointerdown={() => onPrefetchPlaylist?.(playlist.id)}
        onfocus={() => onPrefetchPlaylist?.(playlist.id)}
        onclick={() => onOpenPlaylist?.(playlist.id, true, playlist)}
      >
        {#if coverOf(playlist)}
          <img src={imageCoverUrl(coverOf(playlist), 280)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
        {:else}
          <span class="sr-playlist-ph"><Icon name="music-note" size={22} strokeWidth={1.5} /></span>
        {/if}
      </button>
      <button type="button" class="sr-playlist-fab" aria-label={`播放歌单：${playlist.name}`} onclick={(event) => playPlaylist(event, playlist)}>
        <Icon name="play" size={13} fill="currentColor" />
      </button>
    </div>
    <button
      type="button"
      class="sr-playlist-copy"
      onpointerenter={() => onPrefetchPlaylist?.(playlist.id)}
      onfocus={() => onPrefetchPlaylist?.(playlist.id)}
      onclick={() => onOpenPlaylist?.(playlist.id, true, playlist)}
    >
      <strong title={playlist.name}>{playlist.name}</strong>
      <span>{playlist.creator || playlist.creatorName || '歌单'} · {playlist.trackCount || 0} 首</span>
    </button>
  </article>
{/snippet}

{#snippet creatorCard(artist: ProviderArtist)}
  <button type="button" class="sr-creator-card" onclick={() => onOpenArtist?.(artist.id)}>
    <span class="sr-creator-avatar">
      {#if avatarOf(artist)}
        <img src={imageCoverUrl(avatarOf(artist), 160)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
      {:else}
        <span>{artist.name?.charAt(0) || '?'}</span>
      {/if}
    </span>
    <span class="sr-creator-info">
      <strong title={artist.name}>{artist.name}</strong>
      <small>{artist.musicSize || artist.trackCount || 0} 首</small>
    </span>
    <span class="sr-creator-chevron" aria-hidden="true">›</span>
  </button>
{/snippet}

<div class="sr-collections" class:overview={category === 'overview'}>
  {#if category === 'overview' || category === 'playlists'}
    {#if shownPlaylists.length}
      <section class="sr-block">
        <header class="sr-block-head">
          <h2>相关歌单</h2>
          {#if category === 'overview'}
            <button type="button" onclick={() => onShowAll?.('playlists')}>查看全部 ›</button>
          {:else}
            <span>{playlists.length}</span>
          {/if}
        </header>
        <div class="sr-playlists">
          {#each shownPlaylists as playlist (playlist.id)}{@render playlistCard(playlist)}{/each}
        </div>
      </section>
    {/if}
  {/if}

  {#if category === 'overview' || category === 'artists'}
    {#if shownArtists.length}
      <section class="sr-block">
        <header class="sr-block-head">
          <h2>相关创作者</h2>
          {#if category === 'overview'}
            <button type="button" onclick={() => onShowAll?.('artists')}>查看全部 ›</button>
          {:else}
            <span>{artists.length}</span>
          {/if}
        </header>
        <div class="sr-creators">
          {#each shownArtists as artist (artist.id)}{@render creatorCard(artist)}{/each}
        </div>
      </section>
    {/if}
  {/if}
</div>

<style>
  .sr-collections { display: grid; gap: 28px; min-width: 0; }
  .sr-block { min-width: 0; display: grid; gap: 10px; align-content: start; }
  .sr-block-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; min-width: 0; }
  .sr-block-head h2 { margin: 0; font-size: 16px; line-height: 22px; font-weight: 700; }
  .sr-block-head span { color: var(--text-tertiary); font-size: 12px; }
  .sr-block-head button { min-height: 26px; padding: 0 2px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12.5px; cursor: pointer; }
  .sr-block-head button:hover { color: var(--accent); }
  .sr-block-head button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

  .sr-playlists { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 18px 14px; min-width: 0; }
  .sr-creators { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px 12px; min-width: 0; }
  .sr-collections.overview .sr-playlists > :nth-child(n + 6) { display: none; }
  .sr-collections.overview .sr-creators > :nth-child(n + 7) { display: none; }

  .sr-playlist-card { display: flex; flex-direction: column; min-width: 0; contain: layout style; content-visibility: auto; contain-intrinsic-size: auto 220px; }
  .sr-playlist-cover {
    position: relative;
    width: 100%;
    aspect-ratio: 1 / 1;
    overflow: hidden;
    border: 1px solid var(--border);
    border-radius: var(--radius-lg);
    background: var(--bg-elevated);
    box-shadow: var(--shadow-sm);
    transition: transform .26s cubic-bezier(.22, 1, .36, 1), box-shadow .26s ease, border-color .26s ease;
  }
  .sr-playlist-open { position: absolute; inset: 0; display: block; width: 100%; height: 100%; padding: 0; border: 0; border-radius: inherit; background: transparent; color: var(--text-tertiary); cursor: pointer; }
  .sr-playlist-open img { display: block; width: 100%; height: 100%; object-fit: cover; transition: transform .4s cubic-bezier(.22, 1, .36, 1); }
  .sr-playlist-ph { display: grid; place-items: center; width: 100%; height: 100%; background: var(--bg-elevated); }
  .sr-playlist-fab {
    position: absolute;
    right: 8px;
    bottom: 8px;
    z-index: 2;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 32px;
    height: 32px;
    padding: 0;
    border: 1px solid rgba(255, 255, 255, .24);
    border-radius: 50%;
    background: rgba(18, 18, 22, .82);
    color: #fff;
    opacity: 0;
    transform: translateY(5px) scale(.92);
    cursor: pointer;
    transition: opacity .2s ease, transform .24s cubic-bezier(.22, 1, .36, 1), background-color .15s ease, border-color .15s ease;
  }
  .sr-playlist-fab:hover { background: var(--accent); border-color: var(--accent); }
  .sr-playlist-copy { display: block; width: 100%; margin-top: 8px; padding: 0; border: 0; background: transparent; color: inherit; font: inherit; text-align: left; cursor: pointer; }
  .sr-playlist-copy strong { display: -webkit-box; overflow: hidden; color: var(--text); font-size: 13px; line-height: 18px; font-weight: 500; -webkit-line-clamp: 2; line-clamp: 2; -webkit-box-orient: vertical; }
  .sr-playlist-copy span { display: block; margin-top: 2px; overflow: hidden; color: var(--text-tertiary); font-size: 11.5px; line-height: 16px; text-overflow: ellipsis; white-space: nowrap; }
  .sr-playlist-copy:hover strong { color: var(--accent); }
  .sr-playlist-open:focus-visible, .sr-playlist-copy:focus-visible, .sr-playlist-fab:focus-visible, .sr-creator-card:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

  .sr-creator-card {
    display: flex;
    align-items: center;
    gap: 10px;
    height: 62px;
    min-width: 0;
    padding: 0 10px;
    border: 1px solid var(--border);
    border-radius: var(--radius-md);
    background: var(--bg-elevated);
    color: var(--text);
    text-align: left;
    contain: layout style;
    content-visibility: auto;
    contain-intrinsic-size: auto 62px;
    cursor: pointer;
    transition: background-color .16s ease, border-color .16s ease;
  }
  .sr-creator-card:hover { background: var(--bg-hover); }
  .sr-creator-avatar { position: relative; flex: none; display: grid; place-items: center; width: 44px; height: 44px; overflow: hidden; border-radius: 50%; background: var(--bg-surface); color: var(--text-secondary); font-size: 18px; font-weight: 700; }
  .sr-creator-avatar::after { content: ''; position: absolute; inset: 0; border-radius: 50%; box-shadow: inset 0 0 0 1px rgba(128, 128, 128, .26); pointer-events: none; }
  .sr-creator-avatar img { display: block; width: 100%; height: 100%; object-fit: cover; }
  .sr-creator-info { display: grid; gap: 1px; min-width: 0; flex: 1 1 auto; }
  .sr-creator-info strong { overflow: hidden; color: var(--text); font-size: 13.5px; line-height: 19px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .sr-creator-info small { color: var(--text-tertiary); font-size: 11.5px; line-height: 16px; }
  .sr-creator-chevron { flex: none; color: var(--text-tertiary); font-size: 20px; line-height: 1; transition: transform .18s ease, color .18s ease; }
  .sr-creator-card:hover .sr-creator-chevron { transform: translateX(2px); color: var(--text-secondary); }

  @media (min-width: 1140px) {
    .sr-playlists { grid-template-columns: repeat(6, minmax(0, 1fr)); }
    .sr-creators { grid-template-columns: repeat(4, minmax(0, 1fr)); }
    .sr-collections.overview .sr-playlists > :nth-child(6) { display: flex; }
    .sr-collections.overview .sr-creators > :nth-child(7),
    .sr-collections.overview .sr-creators > :nth-child(8) { display: flex; }
  }

  @media (hover: hover) and (pointer: fine) {
    .sr-playlist-card:hover .sr-playlist-cover { transform: translateY(-3px); box-shadow: var(--shadow-md); border-color: var(--border-strong); }
    .sr-playlist-card:hover .sr-playlist-open img { transform: scale(1.04); }
    .sr-playlist-card:hover .sr-playlist-fab { opacity: 1; transform: translateY(0) scale(1); }
  }
  @media (prefers-reduced-motion: reduce) {
    .sr-playlist-cover, .sr-playlist-open img, .sr-playlist-fab, .sr-creator-card, .sr-creator-chevron { transition: none; }
    .sr-playlist-card:hover .sr-playlist-cover, .sr-playlist-card:hover .sr-playlist-open img, .sr-playlist-card:hover .sr-playlist-fab, .sr-creator-card:hover .sr-creator-chevron { transform: none; }
  }

  :global(html.mobile-runtime) .sr-collections { gap: 22px; }
  :global(html.mobile-runtime) .sr-playlists { grid-auto-flow: column; grid-template-columns: none; grid-auto-columns: 134px; gap: 12px; overflow-x: auto; padding-bottom: 4px; scrollbar-width: none; }
  :global(html.mobile-runtime) .sr-creators { grid-auto-flow: column; grid-template-columns: none; grid-auto-columns: 206px; gap: 10px; overflow-x: auto; padding-bottom: 4px; scrollbar-width: none; }
  :global(html.mobile-runtime) .sr-playlists::-webkit-scrollbar,
  :global(html.mobile-runtime) .sr-creators::-webkit-scrollbar { display: none; }
  :global(html.mobile-runtime) .sr-collections.overview .sr-playlists > :nth-child(n + 6),
  :global(html.mobile-runtime) .sr-collections.overview .sr-creators > :nth-child(n + 7) { display: none; }
  :global(html.mobile-runtime) .sr-playlist-fab { opacity: .92; transform: none; }
  :global(html.mobile-runtime) .sr-block-head h2 { font-size: 15px; }
</style>
