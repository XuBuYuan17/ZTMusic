<script lang="ts">
  import Icon from './ui/Icon.svelte'

  // 榜单：底部轻胶囊行，沿用页面的 toplists 数据与缓存，失败只在本模块内提示。
  interface ChartItem {
    id?: unknown
    name?: unknown
    coverImgUrl?: unknown
    updateFrequency?: unknown
  }

  const GRADIENTS = [
    'linear-gradient(135deg, #818cf8, #6366f1)',
    'linear-gradient(135deg, #34d399, #10b981)',
    'linear-gradient(135deg, #fb7185, #f43f5e)',
    'linear-gradient(135deg, #38bdf8, #0284c7)',
    'linear-gradient(135deg, #a3e635, #65a30d)',
    'linear-gradient(135deg, #fb923c, #ea580c)',
  ]
  const GLYPHS: Record<string, string> = {
    飙升榜: '飙', 新歌榜: '新', 热歌榜: '热', 原创榜: '原', 电音榜: '电', 说唱榜: '说', 中文说唱榜: '说',
  }

  let {
    toplists = [],
    loading = false,
    error = '',
    limit = 6,
    title = '排行榜',
    mobile = false,
    onOpenPlaylist,
    onRetry,
  }: {
    toplists?: ChartItem[]
    loading?: boolean
    error?: string
    limit?: number
    title?: string
    mobile?: boolean
    onOpenPlaylist?: (chart: ChartItem) => void
    onRetry?: () => void
  } = $props()

  let expanded = $state(false)
  const visible = $derived(expanded ? toplists : toplists.slice(0, limit))
  const truncated = $derived(toplists.length > limit)
  const failed = $derived(Boolean(error) && !toplists.length)

  function glyphOf(chart: ChartItem, index: number): string {
    const name = String(chart.name ?? '').trim()
    return GLYPHS[name] || name.charAt(0) || String(index + 1)
  }

  function gradientOf(index: number): string {
    return GRADIENTS[index % GRADIENTS.length] ?? GRADIENTS[0]!
  }
</script>

{#if loading || toplists.length || error}
  <section class="music-discovery-section music-toplist-panel" class:is-mobile={mobile} aria-label="榜单">
    <div class="music-section-head"><h2>{title}</h2></div>

    {#if failed}
      <div class="toplist-state" role="status">
        <p>榜单加载失败</p>
        {#if onRetry}<button type="button" onclick={() => onRetry?.()}><Icon name="refresh" size={12} strokeWidth={2.2} /><span>重试</span></button>{/if}
      </div>
    {:else}
      <div class="charts-row" class:is-expanded={expanded}>
        {#if loading && !toplists.length}
          {#each Array(limit) as _, index (index)}
            <span class="chart-pill chart-pill--skeleton skeleton-block" aria-hidden="true"></span>
          {/each}
        {:else}
          {#each visible as chart, index (chart.id ?? index)}
            <button type="button" class="chart-pill" onclick={() => onOpenPlaylist?.(chart)}>
              <span class="chart-icon" style={`background:${gradientOf(index)}`} aria-hidden="true">{glyphOf(chart, index)}</span>
              <span class="chart-name">{String(chart.name ?? '')}</span>
            </button>
          {/each}
          {#if truncated}
            <button type="button" class="chart-pill chart-pill--more" aria-expanded={expanded} onclick={() => expanded = !expanded}>
              <span>{expanded ? '收起' : `全部 ${toplists.length} 个`}</span>
              <span class="chart-more-arrow" aria-hidden="true">{expanded ? '‹' : '›'}</span>
            </button>
          {/if}
        {/if}
      </div>
    {/if}
  </section>
{/if}

<style>
  .music-toplist-panel { min-width: 0; }
  .charts-row { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; min-width: 0; }
  .music-toplist-panel.is-mobile .charts-row {
    flex-wrap: nowrap; overflow-x: auto; scrollbar-width: none;
    margin: 0 calc(-1 * var(--mobile-content-gutter, 18px));
    padding: 2px var(--mobile-content-gutter, 18px) 6px;
    scroll-padding-left: var(--mobile-content-gutter, 18px);
    -webkit-overflow-scrolling: touch;
  }
  .music-toplist-panel.is-mobile .charts-row::-webkit-scrollbar { display: none; }

  .chart-pill {
    flex: none; display: inline-flex; align-items: center; gap: 7px; height: 40px;
    padding: 0 12px 0 6px; border: 1px solid var(--border); border-radius: 999px;
    background: var(--bg-elevated); color: var(--text); font: inherit; font-size: 13px; font-weight: 500;
    cursor: pointer; box-shadow: 0 3px 10px rgba(15, 18, 28, 0.06);
    transition: transform 0.16s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.15s ease;
  }
  .chart-pill:hover { transform: translateY(-2px); background: var(--bg-hover); }
  .chart-pill:active { transform: scale(0.97); }
  .chart-pill:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .chart-icon {
    width: 26px; height: 26px; flex: none; display: inline-grid; place-items: center;
    border-radius: 50%; color: #ffffff; font-size: 11px; font-weight: 700; line-height: 1;
  }
  .chart-name { max-width: 120px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .chart-pill--more { padding: 0 11px; background: transparent; color: var(--text-secondary); box-shadow: none; }
  .chart-pill--more:hover { color: var(--text); }
  .chart-more-arrow { font-size: 15px; line-height: 1; }
  .chart-pill--skeleton { width: 112px; padding: 0; border-color: transparent; box-shadow: none; cursor: default; }
  .chart-pill--skeleton:hover { transform: none; background: var(--bg-elevated); }

  .toplist-state { display: flex; align-items: center; gap: 10px; min-height: 40px; color: var(--text-tertiary); font-size: 12px; }
  .toplist-state p { margin: 0; }
  .toplist-state button {
    min-height: 32px; display: inline-flex; align-items: center; gap: 5px; padding: 0 14px;
    border: 0; border-radius: 999px; background: var(--accent-bg); color: var(--accent);
    font: inherit; font-size: 12px; font-weight: 700; cursor: pointer;
  }
  .toplist-state button:hover { background: var(--accent-bg-hover); }
  .toplist-state button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

  @media (prefers-reduced-motion: reduce) {
    .chart-pill { transition: none; }
    .chart-pill:hover, .chart-pill:active { transform: none; }
  }
</style>