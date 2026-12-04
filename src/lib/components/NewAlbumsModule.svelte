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

</script>

{#if loading || albums.length}
  <DiscoveryPager items={albums} pageSize={2} {title} label="新专辑">
    {#snippet children(page)}
      <div class="album-grid">
        {#if loading && !albums.length}
          {#each [0, 1] as index (index)}
            <div class="music-cover-card skeleton-row">
              <span class="music-cover-placeholder skeleton-block"></span>
              <strong class="skeleton-line"></strong>
              <em class="skeleton-line narrow"></em>
            </div>
          {/each}
        {:else}
          {#each page as album (album.id)}
            <PreviewCard title={String(album.name ?? '')} meta={String(album.artistName ?? '') || '新专辑'} cover={String(album.picUrl ?? '')} onSelect={() => onOpenAlbum?.(album.id)} />
          {/each}
        {/if}
      </div>
    {/snippet}
  </DiscoveryPager>
{/if}

<style>
  .album-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: var(--discover-grid-gap); max-width: calc(448px + var(--discover-grid-gap)); }
  @container discover (width >= 680px) {
    :global(.discovery-ledger:not(.mobile)) .album-grid { max-width: none; }
  }
</style>
