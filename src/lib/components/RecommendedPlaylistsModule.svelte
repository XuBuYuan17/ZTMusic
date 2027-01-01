<script lang="ts">
  import PreviewCard from './PreviewCard.svelte'
  import { coverUrl } from '../utils/image.ts'

  // 推荐歌单与雷达歌单合并为一个轻量 Tab 区块；只接收数据与动作，不自己请求。
  interface PlaylistItem {
    id?: unknown
    name?: unknown
    picUrl?: unknown
  }

  interface PlaylistTab {
    key: string
    title: string
    playlists?: PlaylistItem[]
  }

  let {
    tabs = [],
    loading = false,
    mobile = false,
    limit = 6,
    label = '精选歌单',
    onOpenPlaylist,
    onPlayPlaylist,
  }: {
    tabs?: PlaylistTab[]
    loading?: boolean
    mobile?: boolean
    limit?: number
    label?: string
    onOpenPlaylist?: (playlist: PlaylistItem) => void
    onPlayPlaylist?: (playlist: PlaylistItem) => void
  } = $props()

  let activeKey = $state('')
  const activeTab = $derived(tabs.find(tab => tab.key === activeKey) ?? tabs[0] ?? null)
  const shown = $derived((activeTab?.playlists ?? []).slice(0, limit))
  const hasPlaylists = $derived(tabs.some(tab => (tab.playlists?.length ?? 0) > 0))
</script>

{#if loading || hasPlaylists}
  <section class="music-discovery-section clean-playlists" class:is-mobile={mobile} aria-label={label} aria-busy={loading && !shown.length}>
    <div class="music-section-head clean-pl-head">
      {#if tabs.length}
        <div class="pl-tabs" role="tablist" aria-label="歌单分类">
          {#each tabs as tab (tab.key)}
            <button type="button" class="pl-tab" class:active={tab.key === activeTab?.key} role="tab"
              id={`pl-tab-${tab.key}`} aria-selected={tab.key === activeTab?.key} aria-controls={`pl-panel-${tab.key}`}
              onclick={() => { activeKey = tab.key }}>{tab.title}</button>
          {/each}
        </div>
      {:else}
        <h2>推荐歌单</h2>
      {/if}
    </div>

    {#if loading && !shown.length}
      <div class="clean-grid-6" class:is-mobile={mobile} aria-hidden="true">
        {#each Array(mobile ? 4 : limit) as _, index (index)}
          <div class="clean-pl-skeleton">
            <span class="skeleton-block"></span>
            <span class="skeleton-line skeleton-block"></span>
          </div>
        {/each}
      </div>
    {:else if activeTab}
      {#key activeTab.key}
        <div class="clean-grid-6" class:is-mobile={mobile} role="tabpanel"
          id={`pl-panel-${activeTab.key}`} aria-labelledby={`pl-tab-${activeTab.key}`}>
          {#each shown as playlist, index (String(playlist.id ?? index))}
            <PreviewCard title={String(playlist.name ?? '')} cover={coverUrl(playlist.picUrl, 360)}
              onSelect={() => onOpenPlaylist?.(playlist)}
              onPlay={onPlayPlaylist ? () => onPlayPlaylist(playlist) : undefined} />
          {/each}
        </div>
      {/key}
    {/if}
  </section>
{/if}

<style>
  .clean-pl-head { align-items: center; }
  .pl-tabs { display: flex; align-items: baseline; gap: 18px; min-width: 0; }
  .pl-tab {
    position: relative; padding: 0 0 4px; border: 0; background: transparent;
    color: var(--text-tertiary); font: inherit; font-size: 20px; font-weight: 700;
    line-height: 1.25; letter-spacing: -0.02em; white-space: nowrap; cursor: pointer;
    transition: color 0.18s ease;
  }
  .pl-tab:hover { color: var(--text-secondary); }
  .pl-tab.active { color: var(--text); }
  .pl-tab::after {
    content: ''; position: absolute; left: 0; right: 0; bottom: 0; height: 2.5px;
    border-radius: 999px; background: var(--accent);
    opacity: 0; transform: scaleX(.35);
    transition: opacity 0.18s ease, transform 0.24s cubic-bezier(0.22, 1, 0.36, 1);
  }
  .pl-tab.active::after { opacity: 1; transform: scaleX(1); }
  .pl-tab:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; border-radius: var(--radius-xs); }

  .clean-playlists.is-mobile .pl-tabs { gap: 14px; overflow-x: auto; scrollbar-width: none; }
  .clean-playlists.is-mobile .pl-tabs::-webkit-scrollbar { display: none; }
  .clean-playlists.is-mobile .pl-tab { font-size: 17.5px; }
  .clean-playlists.is-mobile .pl-tab::before { content: ''; position: absolute; inset: -9px 0; }

  .clean-pl-skeleton { display: flex; flex-direction: column; gap: 9px; min-width: 0; }
  .clean-pl-skeleton .skeleton-block:first-child { display: block; width: 100%; aspect-ratio: 4 / 5; border-radius: var(--radius-md); }
  .clean-pl-skeleton .skeleton-line { display: block; width: 82%; height: 10px; border-radius: 999px; }
  .clean-pl-skeleton .skeleton-line.skeleton-block { aspect-ratio: auto; }

  @media (prefers-reduced-motion: reduce) {
    .pl-tab, .pl-tab::after { transition: none; }
  }
</style>