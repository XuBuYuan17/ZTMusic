<script lang="ts">
  import Icon from './ui/Icon.svelte'
  import { coverUrl } from '../utils/image.ts'

  // 榜单：沿用页面的 toplists 数据与缓存，失败只在本模块内提示。
  interface ChartItem {
    id?: unknown
    name?: unknown
    coverImgUrl?: unknown
    updateFrequency?: unknown
  }

  let {
    toplists = [],
    loading = false,
    error = '',
    limit = 12,
    title = '排行榜',
    onOpenPlaylist,
    onRetry,
  }: {
    toplists?: ChartItem[]
    loading?: boolean
    error?: string
    limit?: number
    title?: string
    onOpenPlaylist?: (chart: ChartItem) => void
    onRetry?: () => void
  } = $props()

  let expanded = $state(false)
  const visible = $derived(expanded ? toplists : toplists.slice(0, limit))
  const truncated = $derived(toplists.length > limit)
  const failed = $derived(Boolean(error) && !toplists.length)
</script>

{#if loading || toplists.length || error}
    <section class="music-discovery-section music-toplist-panel" aria-label="榜单">
      <div class="music-section-head">
        <h2>{title}</h2>
        {#if truncated}<button class="music-preview-more" type="button" aria-expanded={expanded} onclick={() => expanded = !expanded}>{expanded ? '收起' : `展开全部 ${toplists.length} 个`}</button>{/if}
      </div>
      {#if failed}
        <div class="toplist-state" role="status">
          <p>榜单加载失败</p>
          {#if onRetry}<button type="button" onclick={() => onRetry?.()}>重试</button>{/if}
        </div>
      {:else if loading && !toplists.length}
        <div class="toplist-index">
          {#each Array(limit) as _, index (index)}
            <div class="toplist-index__row"><span class="toplist-index__art skeleton-block"></span><span class="toplist-index__copy"><span class="skeleton-line"></span></span></div>
          {/each}
        </div>
      {:else}
        <div class="toplist-index">
          {#each visible as chart, index (chart.id)}
            {@const cover = coverUrl(chart.coverImgUrl, 96)}
            <button type="button" class="toplist-index__row" class:discover-extra={index >= limit} onclick={() => onOpenPlaylist?.(chart)}>
              <span class="toplist-index__art">
                <Icon name="music" size={18} />
                {#if cover}
                  <img src={cover} alt="" loading="lazy" referrerpolicy="no-referrer" onerror={({ currentTarget }) => {
                    if (currentTarget instanceof HTMLImageElement) currentTarget.style.visibility = 'hidden'
                  }} />
                {/if}
              </span>
              <span class="toplist-index__copy">
                <strong>{String(chart.name ?? '')}</strong>
                <small>{String(chart.updateFrequency ?? '') || '持续更新'}</small>
              </span>
              <Icon name="chevron-right" size={16} />
            </button>
          {/each}
        </div>
      {/if}
    </section>
{/if}

<style>
  .toplist-state { min-height: 96px; display: grid; place-items: center; gap: 10px; color: var(--text-tertiary); font-size: 12px; }
  .toplist-state p { margin: 0; }
  .toplist-state button { min-height: 32px; padding: 0 14px; border-radius: var(--radius-lg); background: var(--accent-bg); color: var(--accent); font-size: 12px; font-weight: 700; }
  .toplist-state button:hover { background: var(--accent-bg-hover); }

  .toplist-index { display: grid; }
  .toplist-index__row { display: grid; grid-template-columns: 40px minmax(0, 1fr) 16px; align-items: center; gap: 10px; min-width: 0; min-height: var(--discover-row-size); padding: 5px 8px; border-bottom: 1px solid var(--border); border-radius: var(--radius-sm); color: var(--text-secondary); text-align: left; }
  .toplist-index__row:hover { background: var(--bg-hover); }
  .toplist-index__row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .toplist-index__art { position: relative; display: grid; place-items: center; width: 40px; height: 40px; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-surface); }
  .toplist-index__art img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .toplist-index__copy { display: grid; gap: 3px; min-width: 0; }
  .toplist-index__copy :is(strong, small) { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .toplist-index__copy strong { color: var(--text); font-size: var(--discover-item-size); font-weight: 500; }
  .toplist-index__copy small { font-size: var(--discover-meta-size); }
  .toplist-index__row:hover strong { color: var(--accent); }
  @media (prefers-reduced-motion: no-preference) {
    .toplist-index__row { transition: background-color var(--discover-fast) var(--discover-ease); }
    .toplist-index__copy strong { transition: color var(--discover-fast) var(--discover-ease); }
  }
</style>
