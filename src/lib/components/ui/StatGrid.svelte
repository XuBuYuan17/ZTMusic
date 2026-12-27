<script lang="ts">
  import Icon from './Icon.svelte'

  let { stats, class: className = '', label = '统计数据', variant = 'surface' }: {
    stats: readonly { label: string; value: string; icon?: string }[]
    class?: string
    label?: string
    variant?: 'surface' | 'hero'
  } = $props()
</script>

<dl class={`stat-grid ${className}`} class:hero={variant === 'hero'} aria-label={label}
  style:--stat-count={Math.max(1, stats.length)}>
  {#each stats as stat (stat.label)}
    <div>
      <dt>{#if stat.icon}<span class="stat-icon" aria-hidden="true"><Icon name={stat.icon} size={12} strokeWidth={1.9} /></span>{/if}{stat.label}</dt>
      <dd>{stat.value}</dd>
    </div>
  {/each}
</dl>

<style>
  .stat-grid {
    display: grid; grid-template-columns: repeat(var(--stat-count), minmax(0, 1fr));
    gap: var(--space-2); min-width: 0; margin: 0;
  }
  .stat-grid > div {
    display: flex; flex-direction: column; gap: 3px; min-width: 0; padding: 10px;
    border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-layer);
  }
  dt { color: var(--text-secondary); font-size: 11px; overflow-wrap: anywhere; }
  .stat-icon { display: inline-flex; align-items: center; vertical-align: -2px; margin-right: 4px; color: color-mix(in srgb, var(--accent) 78%, var(--text-secondary)); }
  dd {
    order: -1; margin: 0; color: var(--text); font-size: 17px; line-height: 1.25;
    font-weight: 700; font-variant-numeric: tabular-nums; overflow-wrap: anywhere;
  }
  /* The profile hero retains its dark artwork treatment without per-cell blur. */
  .hero { grid-template-columns: repeat(var(--stat-count), minmax(0, 126px)); }
  .hero > div { padding: 10px 12px; gap: 2px; border-color: rgb(255 255 255 / .14); background: rgb(0 0 0 / .32); }
  .hero dt { color: rgb(255 255 255 / .76); }
  .hero dd { color: white; }
  :global(.account-card:not(.is-wide)) .stat-grid > div { padding: 8px; }
  :global(.account-card:not(.is-wide)) .stat-grid dd { font-size: 16px; }
  :global(html.mobile-runtime) .hero { grid-template-columns: repeat(var(--stat-count), minmax(0, 1fr)); gap: 5px; }
  :global(html.mobile-runtime) .hero > div { padding: 8px 5px; text-align: center; }
  :global(html.mobile-runtime) .hero dd { font-size: 14px; }
</style>
