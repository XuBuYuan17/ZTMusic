<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'
  import DiscoveryPager from './DiscoveryPager.svelte'
  import { coverUrl } from '../utils/image.ts'

  // 推荐歌单预览（主列表与次级列表共用一个模块），数据与动作都由页面给。
  interface PlaylistItem {
    id?: unknown
    name?: unknown
    picUrl?: unknown
    copywriter?: unknown
    trackCount?: unknown
  }

  let {
    playlists = [],
    loading = false,
    mobile = false,
    limit = 6,
    title = '推荐歌单',
    label = '推荐歌单',
    spotlightLayout = false,
    onOpenPlaylist,
  }: {
    playlists?: PlaylistItem[]
    loading?: boolean
    mobile?: boolean
    limit?: number
    title?: string
    /** 无障碍用的分区名，移动端与桌面端共用 */
    label?: string
    spotlightLayout?: boolean
    onOpenPlaylist?: (playlist: PlaylistItem) => void
  } = $props()

  let collectionWidth = $state(0)
  const pageSize = $derived(spotlightLayout ? limit : Math.min(limit, collectionWidth >= 680 ? 4 : collectionWidth >= 560 ? 3 : 2))

  function metaOf(playlist: PlaylistItem): string {
    const copywriter = String(playlist.copywriter ?? '')
    if (copywriter && (!mobile || copywriter !== '歌单')) return copywriter
    const count = Number(playlist.trackCount ?? 0)
    return count > 0 ? `${count} 首歌曲` : mobile ? '' : '歌单'
  }
</script>

{#if loading || playlists.length}
  <div class="collection-pager" bind:clientWidth={collectionWidth}>
    <DiscoveryPager items={playlists} {pageSize} {title} {label}>
      {#snippet children(page)}
        {#if loading && !playlists.length}
          <div class="collection-list" style:--collection-columns={pageSize} aria-hidden="true">
            {#each Array(pageSize) as _, index (index)}
              <div class="music-cover-card skeleton-row">
                <span class="music-cover-placeholder skeleton-block"></span>
                <strong class="skeleton-line"></strong>
                <em class="skeleton-line narrow"></em>
              </div>
            {/each}
          </div>
        {:else if spotlightLayout && page[0]}
          {@const lead = page[0]}
          {@const cover = coverUrl(lead.picUrl, 640)}
          {@const meta = metaOf(lead)}
          <div class="collection-spread" class:single={page.length === 1}>
            <button class="collection-lead" type="button" onclick={() => onOpenPlaylist?.(lead)}>
              {#if cover}
                <img src={cover} alt="" loading="lazy" referrerpolicy="no-referrer" onerror={({ currentTarget }) => {
                  if (currentTarget instanceof HTMLImageElement) currentTarget.style.visibility = 'hidden'
                }} />
              {/if}
              <span class="collection-lead__copy">
                <strong>{String(lead.name ?? '') || '打开歌单'}</strong>
                {#if meta && meta !== '歌单'}<small>{meta}</small>{/if}
              </span>
            </button>
            {#if page.length > 1}
              <div class="collection-secondary">
                {#each page.slice(1) as playlist (playlist.id)}
                  <PreviewCard title={String(playlist.name ?? '')} cover={String(playlist.picUrl ?? '')} onSelect={() => onOpenPlaylist?.(playlist)} />
                {/each}
              </div>
            {/if}
          </div>
        {:else}
          <div class="collection-list" style:--collection-columns={pageSize}>
            {#each page as playlist (playlist.id)}
              <PreviewCard title={String(playlist.name ?? '')} meta={metaOf(playlist)} cover={String(playlist.picUrl ?? '')} onSelect={() => onOpenPlaylist?.(playlist)} />
            {/each}
          </div>
        {/if}
      {/snippet}
    </DiscoveryPager>
  </div>
{/if}

<style>
  .collection-pager { min-width: 0; }
  .collection-list { display: grid; grid-template-columns: repeat(var(--collection-columns), minmax(0, 1fr)); gap: var(--discover-grid-gap); min-width: 0; }
  .collection-spread { display: grid; grid-template-columns: minmax(0, 1.25fr) minmax(0, 1fr); gap: var(--discover-grid-gap); height: clamp(204px, 44cqi, 280px); }
  .collection-spread.single { grid-template-columns: minmax(0, 1fr); }
  .collection-lead {
    display: flex; position: relative; isolation: isolate; flex-direction: column; justify-content: end;
    min-width: 0; min-height: 0; padding: clamp(10px, 1.6cqi, 16px); overflow: hidden;
    border-radius: var(--radius-md); background: var(--discover-disc); color: var(--text); text-align: left;
  }
  .collection-lead img { position: absolute; inset: 0; z-index: -2; width: 100%; height: 100%; object-fit: cover; }
  .collection-lead::after { content: ''; position: absolute; inset: 0; z-index: -1; background: linear-gradient(180deg, transparent 26%, rgb(17 17 20 / .88)); }
  .collection-lead__copy { display: grid; gap: 6px; color: white; }
  .collection-lead__copy :is(strong, small) { display: -webkit-box; overflow: hidden; overflow-wrap: anywhere; -webkit-box-orient: vertical; }
  .collection-lead__copy strong { font-size: clamp(16px, 1.9cqi, 20px); font-weight: 700; line-height: 1.3; line-clamp: 3; -webkit-line-clamp: 3; }
  .collection-lead__copy small { font-size: var(--discover-meta-size); line-clamp: 2; -webkit-line-clamp: 2; }
  .collection-lead:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .collection-secondary { display: grid; grid-template-rows: repeat(2, minmax(0, 1fr)); gap: var(--discover-content-gap); min-width: 0; min-height: 0; }
  .collection-secondary :global(.music-cover-card) { display: grid; grid-template-rows: minmax(0, 1fr) auto; gap: 6px; min-height: 0; }
  .collection-secondary :global(.music-cover-card img),
  .collection-secondary :global(.music-cover-placeholder) { height: 100%; min-height: 0; aspect-ratio: auto; margin-bottom: 0; }
  @container discover (width >= 680px) {
    :global(.discovery-ledger:not(.mobile)) .collection-spread { height: calc(5 * var(--discover-row-size)); }
  }
  @media (hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference) {
    .collection-lead img { transition: scale var(--discover-enter) var(--discover-ease); }
    .collection-lead:hover img { scale: 1.04; }
  }
</style>
