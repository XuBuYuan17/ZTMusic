<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { discoveryPlaylists } from '../app/discovery-playlists.ts'
  import type { DiscoveryPlaylistKey } from '../app/discovery-playlists.ts'
  let { mobile = false, onOpenRecommendation, onOpenLogin }: {
    mobile?: boolean
    onOpenRecommendation?: (key: DiscoveryPlaylistKey) => void
    onOpenLogin?: () => void
  } = $props()
  let message = $state('')
  $effect(() => { auth.user; auth.cookieOk; message = '' })
  function cover(key: DiscoveryPlaylistKey, fallback: string): string {
    return coverUrl(router.recommendationCovers[key], 360) || fallback
  }
  function coverFailed(event: Event, fallback: string): void {
    const image = event.currentTarget as HTMLImageElement
    if (image.src !== new URL(fallback, location.href).href) image.src = fallback
  }
  function open(key: DiscoveryPlaylistKey): void {
    message = ''
    if (!auth.isLoggedIn || !auth.cookieOk) { message = '登录后查看专属歌单'; onOpenLogin?.(); return }
    onOpenRecommendation?.(key)
  }
</script>

{#if auth.isLoggedIn}
  <section class="music-discovery-section discovery-hub" class:mobile aria-label="专属歌单">
    <div class="music-section-head"><h2>专属歌单</h2></div>
    <div class="discovery-hub__grid">
      {#each discoveryPlaylists as playlist (playlist.key)}
        <button class="discovery-hub__item" type="button" data-motion="card" data-discovery={playlist.key} onclick={() => open(playlist.key)}>
          <span class="discovery-hub__copy"><strong>{playlist.name}</strong><small>{playlist.description}</small></span>
          <img src={cover(playlist.key, playlist.coverImgUrl)} alt="" loading="eager" referrerpolicy="no-referrer" onerror={(event) => coverFailed(event, playlist.coverImgUrl)} />
        </button>
      {/each}
    </div>
    {#if message}<p role="status">{message}</p>{/if}
  </section>
{/if}

<style>
  .discovery-hub__grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: var(--discover-grid-gap); }
  .discovery-hub__item {
    --hub-cover: clamp(48px, 8.5cqi, 76px);
    display: grid; grid-template-columns: minmax(0, 1fr) var(--hub-cover); align-items: center; gap: 10px;
    min-width: 0; min-height: 104px; padding: 12px; border: 1px solid var(--border); border-radius: var(--radius-md);
    background: var(--bg-surface); color: var(--text); text-align: left;
  }
  .discovery-hub__item:hover { background: var(--bg-hover); border-color: var(--border-strong); }
  .discovery-hub__item:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .discovery-hub__item img { display: block; width: 100%; aspect-ratio: 1; object-fit: cover; border-radius: var(--radius-sm); background: var(--bg-layer); }
  .discovery-hub__copy { min-width: 0; display: grid; gap: 4px; }
  .discovery-hub__copy strong { overflow-wrap: anywhere; font-size: clamp(15px, 1.75cqi, 18px); font-weight: 700; line-height: 1.3; }
  .discovery-hub__item:hover .discovery-hub__copy strong { color: var(--accent); }
  .discovery-hub__copy small { display: -webkit-box; max-width: 12em; min-height: 2.8em; overflow: hidden; -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; color: var(--text-secondary); font-size: var(--discover-meta-size); line-height: 1.4; }
  @container discover (min-width: 680px) {
    .discovery-hub:not(.mobile) .discovery-hub__grid { grid-template-columns: repeat(4, minmax(0, 1fr)); }
  }
  .discovery-hub.mobile .discovery-hub__item { min-height: 88px; padding: 10px; }
  @media (prefers-reduced-motion: no-preference) {
    .discovery-hub__item { transition: background-color var(--discover-fast) var(--discover-ease), border-color var(--discover-fast) var(--discover-ease); }
    .discovery-hub__copy strong { transition: color var(--discover-fast) var(--discover-ease); }
  }
</style>
