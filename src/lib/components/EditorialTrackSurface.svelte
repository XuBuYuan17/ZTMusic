<script lang="ts">
  import type { Snippet } from 'svelte'

  let { children }: { children: Snippet } = $props()
</script>

<div class="editorial-track-surface">
  {@render children()}
</div>

<style>
  .editorial-track-surface {
    position: relative;
    min-width: 0;
    border: 0;
    border-radius: 0;
    background: transparent;
  }

  :global(.editorial-track-surface .track-table) {
    width: 100%;
    border-collapse: separate;
    border-spacing: 0 2px;
    table-layout: fixed;
  }

  :global(.editorial-track-surface .track-table thead) { display: none; }

  :global(.editorial-track-surface .track-table tbody tr:not(.track-empty-row):not(.loading-more-row)) {
    display: grid;
    grid-template-columns: 44px minmax(0, 1.45fr) minmax(0, 1fr) minmax(0, .85fr) auto 36px;
    align-items: center;
    gap: 16px;
    height: 58px;
    padding: 0 10px;
    border: 0;
    border-radius: var(--radius-md);
    background: transparent;
    box-shadow: none;
    cursor: pointer;
    transition: background-color .15s ease;
  }

  :global(.editorial-track-surface .track-table tbody tr:not(.track-empty-row):not(.loading-more-row):hover) { background: var(--bg-hover); }
  :global(.editorial-track-surface .track-table tbody tr:not(.track-empty-row):not(.loading-more-row).active) { background: var(--accent-bg); }
  :global(.editorial-track-surface .track-table tbody tr::after) { content: none; }

  :global(.editorial-track-surface .track-table tbody td) {
    display: block;
    width: auto;
    height: auto;
    min-width: 0;
    padding: 0;
    border: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    font-size: 13px;
  }

  :global(.editorial-track-surface .track-table tbody td.col-num),
  :global(.editorial-track-surface .track-table tbody td.col-added) { display: none; }
  :global(.editorial-track-surface .track-table tbody td.col-cover) { width: 44px; overflow: hidden; text-overflow: clip; }
  :global(.editorial-track-surface .track-table tbody td.col-cover::after) { content: none; }
  :global(.editorial-track-surface .track-table .track-cover-img),
  :global(.editorial-track-surface .track-table .track-cover-placeholder) { width: 40px; height: 40px; border-radius: var(--radius-sm); }
  :global(.editorial-track-surface .track-table tbody td.col-title) { font-weight: 500; }
  :global(.editorial-track-surface .track-table tbody td.col-dur) { min-width: max-content; text-align: right; color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  :global(.editorial-track-surface .track-table tbody td.col-more) { display: grid; place-items: center; width: 36px; overflow: visible; }
  :global(.editorial-track-surface .track-table tbody td.col-more .m-track-more) { position: static; top: auto; right: auto; translate: none; width: 32px; height: 32px; display: grid; place-items: center; }

  :global(.editorial-track-surface .track-table tbody tr.track-empty-row),
  :global(.editorial-track-surface .track-table tbody tr.loading-more-row) {
    display: block;
    height: auto;
    padding: 0;
    border: 0;
    background: transparent;
    box-shadow: none;
  }

  :global(.editorial-track-surface .track-table tbody tr.track-empty-row td),
  :global(.editorial-track-surface .track-table tbody tr.loading-more-row td) {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 8px;
    min-height: 56px;
    color: var(--text-secondary);
    font-size: 13px;
  }

  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody tr:not(.track-empty-row):not(.loading-more-row)) {
    grid-template-columns: 44px minmax(0, 1fr) auto 36px;
    grid-template-rows: 20px 16px;
    gap: 2px 16px;
    min-height: 64px;
    height: auto;
    padding: 10px 6px;
    align-items: center;
    border-radius: var(--radius-md);
  }

  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody tr::after) { content: none; }
  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody td.col-cover) { grid-column: 1; grid-row: 1 / 3; width: 44px; }
  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody td.col-title) { grid-column: 2; grid-row: 1; font-size: 15px; line-height: 20px; }
  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody td.col-artist) { grid-column: 2; grid-row: 2; display: flex; align-items: center; color: var(--text-secondary); font-size: 12px; line-height: 16px; }
  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody td.col-album) { display: none; }
  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody td.col-dur) { display: block; grid-column: 3; grid-row: 1 / 3; align-self: center; min-width: max-content; color: var(--text-secondary); text-align: right; white-space: nowrap; }
  :global(html.mobile-runtime body .mobile-page-content .editorial-track-surface .track-table tbody td.col-more) { display: grid; grid-column: 4; grid-row: 1 / 3; align-self: center; width: 36px; }

  @media (prefers-reduced-motion: reduce) {
    :global(.editorial-track-surface .track-table tbody tr:not(.track-empty-row):not(.loading-more-row)) { transition: none; }
  }
</style>
