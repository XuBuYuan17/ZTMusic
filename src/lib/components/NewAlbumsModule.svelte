<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'
  import DiscoveryPager from './DiscoveryPager.svelte'

  // 新专辑预览：只接收数据与动作，不自己请求。
  interface AlbumItem {
    id?: unknown
    name?: unknown
    picUrl?: unknown
    artistName?: unknown
  }

  let {
    albums = [],
    loading = false,
    title = '本周新发行',
    onOpenAlbum,
  }: {
    albums?: AlbumItem[]
    loading?: boolean
    title?: string
    onOpenAlbum?: (id: unknown) => void
  } = $props()

  // 列数按可用宽度摊开，和推荐歌单保持同一档封面大小
  let gridWidth = $state(0)
  const columns = $derived(Math.min(6, Math.max(2, Math.round(gridWidth / 168))))
  // 只有两列时铺成 2×2 四宫格，和推荐歌单一样可以单独横向翻页
  const pageSize = $derived(columns === 2 ? 4 : columns)
</script>

{#if loading || albums.length}
  <div bind:clientWidth={gridWidth}>
    <DiscoveryPager items={albums} {pageSize} {title} label="新专辑">
      {#snippet children(page)}
        <div class="album-grid" style:--album-columns={columns}>
          {#if loading && !albums.length}
            {#each Array(pageSize) as _}
              <div class="music-cover-card skeleton-row">
                <span class="music-cover-placeholder skeleton-block"></span>
                <strong class="skeleton-line"></strong>
                <em class="skeleton-line narrow"></em>
              </div>
            {/each}
          {:else}
            {#each page as album}
              <PreviewCard title={String(album.name ?? '')} meta={String(album.artistName ?? '') || '新专辑'} cover={String(album.picUrl ?? '')} onSelect={() => onOpenAlbum?.(album.id)} />
            {/each}
          {/if}
        </div>
      {/snippet}
    </DiscoveryPager>
  </div>
{/if}

<style>
  .album-grid { display: grid; grid-template-columns: repeat(var(--album-columns), minmax(0, 1fr)); gap: var(--discover-grid-gap); }
  /* 和推荐歌单一致：两列时用 3:2 短封面，别让正方形封面占满整栏 */
  .album-grid :global(.music-cover-card img),
  .album-grid :global(.music-cover-card .music-cover-placeholder) { aspect-ratio: 3 / 2; }
</style>
