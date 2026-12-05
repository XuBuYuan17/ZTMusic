<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'
  import DiscoveryPager from './DiscoveryPager.svelte'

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
    onOpenPlaylist,
  }: {
    playlists?: PlaylistItem[]
    loading?: boolean
    mobile?: boolean
    limit?: number
    title?: string
    /** 无障碍用的分区名，移动端与桌面端共用 */
    label?: string
    onOpenPlaylist?: (playlist: PlaylistItem) => void
  } = $props()

  let collectionWidth = $state(0)
  // 列数按可用宽度摊开，让封面稳定落在 150~190px 这一档：不会撑大，也不会挤成一条缝
  const columns = $derived(Math.min(6, Math.max(2, Math.round(collectionWidth / 168))))
  // 只有两列时铺成 2×2 四宫格，其余情况每页正好一行
  const pageSize = $derived(Math.min(limit, columns === 2 ? 4 : columns))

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
          <div class="collection-list" style:--collection-columns={columns} aria-hidden="true">
            {#each Array(pageSize) as _, index (index)}
              <div class="music-cover-card skeleton-row">
                <span class="music-cover-placeholder skeleton-block"></span>
                <strong class="skeleton-line"></strong>
                <em class="skeleton-line narrow"></em>
              </div>
            {/each}
          </div>
        {:else}
          <div class="collection-list" style:--collection-columns={columns}>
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
  /* 两列时卡片变宽，正方形封面会显得过大：压成 3:2 短封面，宽度和右对齐都不变 */
  .collection-pager :global(.music-cover-card img),
  .collection-pager :global(.music-cover-card .music-cover-placeholder) { aspect-ratio: 3 / 2; }
</style>
