<script lang="ts">
  import Icon from './ui/Icon.svelte'
  import ArtistNames from './ArtistNames.svelte'
  import { progressiveCover } from '../utils/image.ts'
  import type { SongId } from '../types/music.ts'
  import PreviewCard from './PreviewCard.svelte'

  // 新歌预览：数据与动作都由页面给，模块只负责排列与截断说明。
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
    limit = 12,
    title = '新歌速递',
    onPlaySong,
    bindSongRow,
    onOpenArtist,
  }: {
    songs?: SongItem[]
    loading?: boolean
    mobile?: boolean
    limit?: number
    title?: string
    onPlaySong?: (song: SongItem) => void
    bindSongRow?: (song: SongItem) => { oncontextmenu: (event: MouseEvent) => void }
    onOpenArtist?: (id: unknown) => void
  } = $props()

  let expanded = $state(false)
  const visible = $derived(mobile || expanded ? songs : songs.slice(0, limit))
  const truncated = $derived(songs.length > limit)

  interface ArtistRef { id?: SongId; name: string }

  function artistsOf(song: SongItem): ArtistRef[] {
    const list = Array.isArray(song.ar) ? song.ar : Array.isArray(song.artists) ? song.artists : []
    return list as ArtistRef[]
  }

  function hideBrokenImage(event: Event): void {
    const image = event.currentTarget
    if (image instanceof HTMLElement) image.style.visibility = 'hidden'
  }
</script>

{#if loading || songs.length}
{#if mobile}
  <section class="mobile-discovery-section" aria-label="新歌精选">
    <h2>{title}</h2>
    <div class="discover-track-rail">
      {#if loading && !songs.length}
        {#each Array(3) as _, index (index)}<div class="discover-track"><span class="discover-track__art skeleton-block"></span><span class="skeleton-line"></span></div>{/each}
      {:else}
        {#each visible as song (song.id)}
          <div class="discover-track">
            <button class="discover-track__play" type="button" onclick={() => onPlaySong?.(song)} aria-label={`播放 ${String(song.name ?? '')}`}>
              <span class="discover-track__art">{#if song.picUrl}<img use:progressiveCover={{ source: String(song.picUrl), size: 360 }} alt="" onerror={hideBrokenImage} loading="lazy" referrerpolicy="no-referrer" />{:else}<Icon name="music" size={28} />{/if}</span>
              <strong>{String(song.name ?? '')}</strong>
              <small>{artistsOf(song).map(artist => String((artist as { name?: unknown })?.name ?? '')).filter(Boolean).join(' / ') || '未知歌手'}</small>
            </button>
            <button class="discover-track__more" type="button" aria-label={`更多操作：${String(song.name ?? '')}`} onclick={(event) => bindSongRow?.(song).oncontextmenu(event)}><Icon name="more" size={20} /></button>
          </div>
        {/each}
      {/if}
    </div>
  </section>
{:else}
  <section class="music-discovery-section music-new-songs-section">
    <div class="music-section-head">
      <h2>{title}</h2>
      {#if truncated}<button class="music-preview-more" type="button" aria-expanded={expanded} onclick={() => expanded = !expanded}>{expanded ? '收起' : `展开全部 ${songs.length} 首`}</button>{/if}
    </div>
    <div class="music-card-rail music-song-rail">
      {#if loading && !songs.length}
        {#each Array(8) as _, index (index)}
          <div class="music-cover-card skeleton-row">
            <span class="music-cover-placeholder skeleton-block"></span>
            <strong class="skeleton-line"></strong>
            <em class="skeleton-line narrow"></em>
          </div>
        {/each}
      {:else}
        {#each visible as song (song.id)}
          <button class="music-cover-card" type="button" data-motion="card" onclick={() => onPlaySong?.(song)}>
            {#if song.picUrl}<img use:progressiveCover={{ source: String(song.picUrl), size: 360 }} alt="" onerror={hideBrokenImage} loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="music-cover-placeholder">♪</span>{/if}
            <strong>{String(song.name ?? '')}</strong>
            <em><ArtistNames artists={artistsOf(song)} {onOpenArtist} fallback="未知艺人" /></em>
          </button>
        {/each}
      {/if}
    </div>
  </section>
{/if}
{/if}

<style>
  .discover-track-rail { display: grid; grid-auto-flow: column; grid-auto-columns: clamp(112px, 34%, 160px); gap: 14px; min-width: 0; overflow-x: auto; overscroll-behavior-x: contain; scroll-snap-type: x proximity; scrollbar-width: none; padding-bottom: 4px; }
  .discover-track-rail::-webkit-scrollbar { display: none; }
  .discover-track { position: relative; min-width: 0; scroll-snap-align: start; }
  .discover-track__play { display: grid; gap: 5px; width: 100%; min-width: 0; padding: 0; border: 0; background: transparent; color: var(--text); text-align: left; }
  .discover-track__play:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; border-radius: var(--radius-md); }
  .discover-track__art { display: grid; place-items: center; width: 100%; aspect-ratio: 1; overflow: hidden; border-radius: var(--radius-md); background: var(--bg-surface); color: var(--text-secondary); }
  .discover-track__art img { width: 100%; height: 100%; object-fit: cover; }
  .discover-track__play strong, .discover-track__play small { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .discover-track__play strong { font-size: 14px; font-weight: 500; }
  .discover-track__play small { color: var(--text-secondary); font-size: 12px; }
  .discover-track__more { position: absolute; top: 0; right: 0; display: grid; place-items: center; width: 44px; height: 44px; padding: 0; border: 0; color: white; background: transparent; }
  .discover-track__more :global(svg) { padding: 4px; width: 28px; height: 28px; border-radius: 50%; background: rgb(0 0 0 / .55); }
</style>
