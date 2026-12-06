<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'
  import DiscoveryRail from './DiscoveryRail.svelte'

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
  const shown = $derived(playlists.slice(0, limit))
  // 一屏放得下全部歌单（每张至少 96px）就铺一行；放不下才拆成上下两行、两行各占一半。
  // 歌单封面永远是正方形，行高只跟卡片宽走，所以两行正好填满左栏的高度。
  const fitAll = $derived(Math.max(2, Math.floor((collectionWidth + 12) / 108)))
  const twoRows = $derived(!mobile && shown.length > fitAll)
  const columns = $derived(mobile
    ? Math.min(6, Math.max(2, Math.round(collectionWidth / 126)))
    : twoRows ? Math.ceil(shown.length / 2) : Math.min(6, Math.max(2, shown.length)))
  // 手机上不翻页：一页装下全部，靠原生横滑 + 右侧露半张卡提示还有内容
  const pageSize = $derived(mobile ? Math.max(1, shown.length) : columns)
  const skeletonCount = $derived(mobile ? Math.min(limit, 4) : pageSize)
  // 每行一条独立轨道：拖动 / 方向键只动自己这一行
  const rows = $derived.by(() => {
    if (!twoRows) return [shown]
    const half = Math.ceil(shown.length / 2)
    return [shown.slice(0, half), shown.slice(half)]
  })

  function metaOf(playlist: PlaylistItem): string {
    const copywriter = String(playlist.copywriter ?? '')
    if (copywriter && (!mobile || copywriter !== '歌单')) return copywriter
    const count = Number(playlist.trackCount ?? 0)
    return count > 0 ? `${count} 首歌曲` : mobile ? '' : '歌单'
  }
</script>

{#if loading || playlists.length}
  <div class="collection-pager" bind:clientWidth={collectionWidth}>
    <section class="music-discovery-section" aria-label={label}>
      <div class="music-section-head"><h2>{title}</h2></div>

      <div class="music-discovery-body">
        {#if loading && !playlists.length}
          <div class="collection-list" style:--collection-columns={columns} aria-hidden="true">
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
            <DiscoveryRail items={row} pageSize={pageSize} label={rowIndex ? `${label}第二行` : label}>
              {#snippet children(page)}
                <div class="collection-list" style:--collection-columns={columns}>
                  {#each page as playlist (playlist.id)}
                    <PreviewCard title={String(playlist.name ?? '')} meta={metaOf(playlist)} cover={String(playlist.picUrl ?? '')} onSelect={() => onOpenPlaylist?.(playlist)} />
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
  /* 右栏比左栏矮时把内容撑开：两行各自对齐，底边和左边的歌曲列表落在同一条线上 */
  .collection-pager { min-width: 0; align-self: stretch; }
  /* 卡片顶到和左栏同高：撑开的是卡里的内容，标题仍贴着卡上沿 */
  .collection-pager > section { height: 100%; }
  /* 歌单封面永远是正方形：卡片多宽，封面就多高。
     卡片最宽 132px —— 两行加起来才和左边歌曲列表的高度对得上，封面也不会在宽栏里被拉大 */
  .collection-list { display: grid; grid-template-columns: repeat(var(--collection-columns), minmax(0, 1fr)); gap: var(--discover-grid-gap); min-width: 0; justify-items: center; }
  .collection-list :global(.music-cover-card) { width: 100%; max-width: 132px; }
  /* 手机：不翻页，卡片改成定宽单行——右侧自然露出半张，提示还能往左滑 */
  :global(html.mobile-runtime) .collection-list {
    grid-template-columns: none;
    grid-auto-flow: column;
    grid-auto-columns: min(38vw, 132px);
    justify-items: stretch;
  }
  :global(html.mobile-runtime) .collection-list :global(.music-cover-card) { max-width: none; }
</style>
