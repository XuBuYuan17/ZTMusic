<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { discoveryPlaylists } from '../app/discovery-playlists.ts'
  import type { DiscoveryPlaylistKey } from '../app/discovery-playlists.ts'
  import Icon from './ui/Icon.svelte'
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
          {#if playlist.key === 'heart'}
            <!-- 心动模式不用官方那张白爱心封面：换成一张红色发光的心，跟卡片底色融在一起 -->
            <span class="discovery-hub__heart" aria-hidden="true"><Icon name="liked" size={132} fill="currentColor" strokeWidth={0} /></span>
          {:else}
            <img src={cover(playlist.key, playlist.coverImgUrl)} alt="" loading="eager" referrerpolicy="no-referrer" onerror={(event) => coverFailed(event, playlist.coverImgUrl)} />
          {/if}
          <span class="discovery-hub__scrim" aria-hidden="true"></span>
        </button>
      {/each}
    </div>
    {#if message}<p role="status">{message}</p>{/if}
  </section>
{/if}

<style>
  .discovery-hub__grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: var(--discover-grid-gap); }
  /* 封面铺满整卡，文案压在底部渐变上：文字与封面是一张图，而不是左字右图两块 */
  .discovery-hub__item {
    position: relative; isolation: isolate; display: flex; flex-direction: column; justify-content: flex-end; gap: 6px;
    min-width: 0; min-height: 136px; padding: 14px; overflow: hidden;
    border: 1px solid var(--border); border-radius: var(--radius-md);
    background: var(--bg-layer); color: #fff; text-align: left;
  }
  .discovery-hub__item:hover { border-color: var(--border-strong); }
  .discovery-hub__item:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .discovery-hub__item img { position: absolute; inset: 0; z-index: -2; width: 100%; height: 100%; object-fit: cover; background: var(--bg-layer); }
  /* 心动模式：深底上一颗红色发虚的心，不用官方那张白爱心封面 */
  .discovery-hub__heart {
    position: absolute; inset: 0; z-index: -2; display: grid; place-items: center; overflow: hidden;
    background: radial-gradient(120% 105% at 70% 28%, #3d0b16 0%, #22070e 48%, var(--bg-layer) 88%);
    color: #ff3b5c;
  }
  .discovery-hub__heart :global(svg) { filter: blur(6px); opacity: .72; scale: 1.2; translate: 6% 4%; }
  .discovery-hub__scrim { position: absolute; inset: 0; z-index: -1; background: linear-gradient(to top, rgb(0 0 0 / .82) 0%, rgb(0 0 0 / .5) 38%, rgb(0 0 0 / .1) 72%, rgb(0 0 0 / .3) 100%); }
  .discovery-hub__copy { position: relative; min-width: 0; display: grid; gap: 3px; }
  .discovery-hub__copy strong { overflow-wrap: anywhere; color: #fff; font-size: clamp(15px, 1.75cqi, 18px); font-weight: 700; line-height: 1.3; text-shadow: 0 1px 3px rgb(0 0 0 / .5); }
  .discovery-hub__copy small { display: -webkit-box; min-height: 2.8em; overflow: hidden; -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; color: rgb(255 255 255 / .82); font-size: var(--discover-meta-size); line-height: 1.4; text-shadow: 0 1px 2px rgb(0 0 0 / .45); }
  @container discover (min-width: 680px) {
    .discovery-hub:not(.mobile) .discovery-hub__grid { grid-template-columns: repeat(4, minmax(0, 1fr)); }
  }
  .discovery-hub.mobile .discovery-hub__item { min-height: 112px; padding: 12px; }
  @media (prefers-reduced-motion: no-preference) {
    .discovery-hub__item { transition: border-color var(--discover-fast) var(--discover-ease); }
    .discovery-hub__item img { transition: scale 320ms var(--discover-ease); }
    .discovery-hub__item:hover img { scale: 1.05; }
  }
</style>
