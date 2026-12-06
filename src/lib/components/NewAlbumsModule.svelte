<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'
  import DiscoveryRail from './DiscoveryRail.svelte'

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
    mobile = false,
    title = '本周新发行',
    onOpenAlbum,
  }: {
    albums?: AlbumItem[]
    loading?: boolean
    mobile?: boolean
    title?: string
    onOpenAlbum?: (id: unknown) => void
  } = $props()

  // 和推荐歌单同款：一屏放得下（每张至少 96px）就一行，放不下就拆两行、各自独立横滑
  let gridWidth = $state(0)
  const fitAll = $derived(Math.max(2, Math.floor((gridWidth + 12) / 108)))
  const twoRows = $derived(!mobile && albums.length > fitAll)
  const columns = $derived(twoRows
    ? Math.min(6, Math.max(2, Math.min(fitAll, Math.ceil(albums.length / 2))))
    : Math.min(6, Math.max(2, albums.length)))
  // 手机上不翻页：一页装下全部，靠原生横滑 + 右侧露半张卡提示还有内容
  const pageSize = $derived(mobile ? Math.max(1, albums.length) : columns)
  const skeletonCount = $derived(mobile ? 4 : pageSize)
  const rows = $derived.by(() => {
    if (!twoRows) return [albums]
    const half = Math.ceil(albums.length / 2)
    return [albums.slice(0, half), albums.slice(half)]
  })
</script>

{#if loading || albums.length}
  <div class="album-module" bind:clientWidth={gridWidth}>
    <section class="music-discovery-section" aria-label="新专辑">
      <div class="music-section-head"><h2>{title}</h2></div>

      <div class="music-discovery-body">
        {#if loading && !albums.length}
          <div class="album-grid" style:--album-columns={columns} aria-hidden="true">
            {#each Array(skeletonCount) as _, index (index)}
              <div class="music-cover-card skeleton-row">
                <span class="music-cover-placeholder skeleton-block"></span>
                <strong class="skeleton-line"></strong>
                <em class="skeleton-line narrow"></em>
              </div>
            {/each}
          </div>
        {:else}
          {#each rows as row, rowIndex (rowIndex)}
            <DiscoveryRail items={row} {pageSize} label={rowIndex ? `新专辑第 ${rowIndex + 1} 行` : '新专辑'}>
              {#snippet children(page)}
                <div class="album-grid" style:--album-columns={columns}>
                  {#each page as album (album.id)}
                    <PreviewCard title={String(album.name ?? '')} meta={String(album.artistName ?? '') || '新专辑'} cover={String(album.picUrl ?? '')} onSelect={() => onOpenAlbum?.(album.id)} />
                  {/each}
                </div>
              {/snippet}
            </DiscoveryRail>
          {/each}
        {/if}
      </div>
    </section>
  </div>
{/if}

<style>
  /* 专辑封面同样是正方形，卡片最宽 132px：两行加起来才和旁边的榜单栏高度对得上 */
  .album-module { min-width: 0; align-self: stretch; }
  .album-module > section { height: 100%; }
  .album-grid { display: grid; grid-template-columns: repeat(var(--album-columns), minmax(0, 1fr)); gap: var(--discover-grid-gap); min-width: 0; justify-items: center; }
  .album-grid :global(.music-cover-card) { width: 100%; max-width: 132px; }
  /* 手机：不翻页，定宽单行横滑，右侧露半张 */
  :global(html.mobile-runtime) .album-grid {
    grid-template-columns: none;
    grid-auto-flow: column;
    grid-auto-columns: min(38vw, 132px);
    justify-items: stretch;
  }
  :global(html.mobile-runtime) .album-grid :global(.music-cover-card) { max-width: none; }
</style>
