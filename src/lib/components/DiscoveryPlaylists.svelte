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
  <section class="discovery-hub" class:mobile aria-label="专属歌单">
    <div class="discovery-hub__heading"><h2>专属歌单</h2></div>
    <div class="discovery-hub__grid">
      {#each discoveryPlaylists as playlist (playlist.key)}
        <button class="discovery-hub__item" type="button" data-motion="card" data-discovery={playlist.key} onclick={() => open(playlist.key)}>
          <img src={cover(playlist.key, playlist.coverImgUrl)} alt="" loading="eager" referrerpolicy="no-referrer" onerror={(event) => coverFailed(event, playlist.coverImgUrl)} />
          <span class="discovery-hub__copy"><strong>{playlist.name}</strong><small>{playlist.description}</small></span>
        </button>
      {/each}
    </div>
    {#if message}<p role="status">{message}</p>{/if}
  </section>
{/if}

<style>
  .discovery-hub { display: grid; gap: 14px; min-width: 0; }
  .discovery-hub__heading h2 { margin: 0; font-size: 21px; line-height: 1.3; }
  .discovery-hub__grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; }
  .discovery-hub__item { display: flex; align-items: center; gap: 12px; min-width: 0; min-height: 78px; padding: 8px 0; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text); text-align: left; transition: background-color 180ms var(--ease-out); }
  .discovery-hub__item:hover { background: var(--bg-hover); }
  .discovery-hub__item:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .discovery-hub__item img { width: 62px; height: 62px; flex: none; border-radius: var(--radius-md); object-fit: cover; }
  .discovery-hub__copy { min-width: 0; display: grid; gap: 5px; }
  .discovery-hub__copy strong { overflow: hidden; font-size: 15px; line-height: 1.3; text-overflow: ellipsis; white-space: nowrap; }
  .discovery-hub__copy small { display: -webkit-box; overflow: hidden; -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; color: var(--text-secondary); font-size: 12px; line-height: 1.4; }
  @media (max-width: 900px) { .discovery-hub__grid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
  .discovery-hub.mobile .discovery-hub__grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .discovery-hub.mobile .discovery-hub__item { min-height: 64px; padding: 6px 0; gap: 9px; }
  .discovery-hub.mobile .discovery-hub__item img { width: 52px; height: 52px; }
  .discovery-hub.mobile .discovery-hub__copy strong { font-size: 14px; }
  .discovery-hub.mobile .discovery-hub__copy small { display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  @media (prefers-reduced-motion: reduce) { .discovery-hub__item { transition: none; } }
</style>
