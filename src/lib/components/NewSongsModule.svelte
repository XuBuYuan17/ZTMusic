<script lang="ts">
  import Icon from './ui/Icon.svelte'
  import ArtistNames from './ArtistNames.svelte'
  import SongMoreButton from './SongMoreButton.svelte'
  import DiscoveryPager from './DiscoveryPager.svelte'
  import { progressiveCover } from '../utils/image.ts'
  import type { SongId } from '../types/music.ts'

  // 新歌预览：数据与动作都由页面给，列表按组横向排列。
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
    limit = 12,
    title = '新歌速递',
    onPlaySong,
    bindSongRow,
    onOpenArtist,
  }: {
    songs?: SongItem[]
    loading?: boolean
    limit?: number
    title?: string
    onPlaySong?: (song: SongItem) => void
    bindSongRow?: (song: SongItem) => { oncontextmenu: (event: MouseEvent) => void }
    onOpenArtist?: (id: unknown) => void
  } = $props()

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
  <DiscoveryPager items={songs} pageSize={limit} {title} label="新歌精选">
    {#snippet children(page)}
    {#if loading && !songs.length}
      <div class="song-index">
        {#each Array(limit) as _, index (index)}
          <div class="song-index__row">
            <span class="song-index__art skeleton-block"></span>
            <span class="song-index__copy"><span class="skeleton-line"></span><span class="skeleton-line narrow"></span></span>
          </div>
        {/each}
      </div>
    {:else}
      <div class="song-index">
        {#each page as song (song.id)}
          <div class="song-index__row">
            <span class="song-index__art">{#if song.picUrl}<img use:progressiveCover={{ source: String(song.picUrl), size: 160 }} alt="" onerror={hideBrokenImage} loading="lazy" referrerpolicy="no-referrer" />{:else}<Icon name="music" size={20} />{/if}</span>
            <div class="song-index__copy">
              <button class="song-index__main" type="button" aria-label={`播放 ${String(song.name ?? '')}`} onclick={() => onPlaySong?.(song)}>{String(song.name ?? '')}</button>
              <span class="song-index__artists"><ArtistNames artists={artistsOf(song)} {onOpenArtist} fallback="未知艺人" /></span>
            </div>
            <SongMoreButton songName={String(song.name ?? '')} onOpen={(event) => bindSongRow?.(song)?.oncontextmenu(event)} />
          </div>
        {/each}
      </div>
    {/if}
    {/snippet}
  </DiscoveryPager>
{/if}

<style>

  .song-index { display: grid; }
  .song-index__row { position: relative; display: grid; grid-template-columns: 32px minmax(0, 1fr) 32px; align-items: center; gap: 8px; min-height: var(--discover-row-size); padding: 3px 6px; border-bottom: 1px solid var(--border); border-radius: var(--radius-sm); }
  .song-index__row:hover, .song-index__row:focus-within { background: var(--bg-hover); }
  /* 行内的更多按钮跟着行一起收小，别让 44px 的点击区撑高整行 */
  .song-index__row :global(button.song-more-button) { width: 32px; height: 32px; }
  .song-index__main { display: block; width: 100%; min-width: 0; overflow: hidden; padding: 0; color: var(--text); text-align: left; text-overflow: ellipsis; white-space: nowrap; font-size: var(--discover-item-size); font-weight: 500; }
  .song-index__main::after { content: ''; position: absolute; inset: 0; border-radius: var(--radius-sm); }
  .song-index__main:focus-visible::after { outline: 2px solid var(--accent); outline-offset: -2px; }
  .song-index__art { width: 32px; height: 32px; display: grid; place-items: center; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-surface); color: var(--text-tertiary); }
  .song-index__art img { width: 100%; height: 100%; object-fit: cover; }
  .song-index__copy { min-width: 0; display: grid; gap: 3px; }
  .song-index__main:hover { color: var(--accent); }
  .song-index__artists { position: relative; justify-self: start; max-width: 100%; overflow: hidden; color: var(--text-secondary); font-size: var(--discover-meta-size); text-overflow: ellipsis; white-space: nowrap; }
  .song-index__row .skeleton-line { height: 12px; }
  @media (prefers-reduced-motion: no-preference) {
    .song-index__row { transition: background-color var(--discover-fast) var(--discover-ease); }
    .song-index__main { transition: color var(--discover-fast) var(--discover-ease); }
  }
</style>
