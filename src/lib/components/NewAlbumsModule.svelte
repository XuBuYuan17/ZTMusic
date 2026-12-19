<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'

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

  const PAGE_SIZE = 6
  let page = $state(0)
  const pageCount = $derived(Math.max(1, Math.ceil(albums.length / PAGE_SIZE)))
  const safePage = $derived(Math.min(page, pageCount - 1))
  const visibleAlbums = $derived(mobile ? albums : albums.slice(safePage * PAGE_SIZE, safePage * PAGE_SIZE + PAGE_SIZE))

  function step(by: number): void {
    page = Math.max(0, Math.min(pageCount - 1, safePage + by))
  }
</script>

{#if loading || albums.length}
  <section class="music-discovery-section clean-albums" class:is-mobile={mobile} aria-label="新专辑">
    <div class="music-section-head">
      <h2>{title}</h2>
      {#if !mobile && pageCount > 1}
        <div class="album-pager" role="group" aria-label="新专辑翻页">
          <span class="album-pager__label" aria-live="polite">{safePage + 1} / {pageCount}</span>
          <button type="button" class="album-pager__btn" aria-label="上一页" disabled={safePage <= 0} onclick={() => step(-1)}>‹</button>
          <button type="button" class="album-pager__btn" aria-label="下一页" disabled={safePage >= pageCount - 1} onclick={() => step(1)}>›</button>
        </div>
      {/if}
    </div>

    {#if loading && !albums.length}
      <div class="clean-grid-6" class:is-mobile={mobile} aria-hidden="true">
        {#each Array(mobile ? 4 : PAGE_SIZE) as _, index (index)}
          <div class="clean-album-skeleton">
            <span class="skeleton-block"></span>
            <span class="skeleton-line skeleton-block"></span>
            <span class="skeleton-line short skeleton-block"></span>
          </div>
        {/each}
      </div>
    {:else}
      {#key mobile ? 'mobile' : safePage}
        <div class="clean-grid-6" class:is-mobile={mobile}>
          {#each visibleAlbums as album (album.id)}
            <PreviewCard title={String(album.name ?? '')} meta={String(album.artistName ?? '') || '新专辑'}
              cover={String(album.picUrl ?? '')} onSelect={() => onOpenAlbum?.(album.id)} />
          {/each}
        </div>
      {/key}
    {/if}
  </section>
{/if}

<style>
  .clean-albums { min-width: 0; }
  .album-pager { display: flex; align-items: center; gap: 8px; flex: none; }
  .album-pager__label { color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .album-pager__btn {
    width: 28px; height: 28px; padding: 0; display: inline-grid; place-items: center;
    border: 1px solid var(--border); border-radius: 50%; background: var(--bg-elevated);
    color: var(--text-secondary); font: inherit; font-size: 18px; line-height: 1; cursor: pointer;
    transition: background-color 0.16s ease, color 0.16s ease, scale 0.14s ease;
  }
  .album-pager__btn:hover:not(:disabled) { background: var(--bg-hover); color: var(--text); }
  .album-pager__btn:active:not(:disabled) { scale: 0.92; }
  .album-pager__btn:disabled { opacity: 0.35; cursor: default; }
  .album-pager__btn:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

  .clean-album-skeleton { display: flex; flex-direction: column; gap: 8px; min-width: 0; }
  .clean-album-skeleton .skeleton-block:first-child { display: block; width: 100%; aspect-ratio: 4 / 5; border-radius: var(--radius-md); }
  .clean-album-skeleton .skeleton-line { display: block; width: 78%; height: 10px; border-radius: 999px; }
  .clean-album-skeleton .skeleton-line.short { width: 48%; height: 8px; }
  .clean-album-skeleton .skeleton-line.skeleton-block { aspect-ratio: auto; }

  @media (prefers-reduced-motion: reduce) {
    .album-pager__btn { transition: none; }
  }
</style>