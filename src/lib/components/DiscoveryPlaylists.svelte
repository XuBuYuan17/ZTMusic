<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { player } from '../stores/player.svelte.ts'
  import { discoveryPlayback } from '../stores/discovery-playback.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { discoveryPlaylists } from '../app/discovery-playlists.ts'
  import type { DiscoveryPlaylistKey } from '../app/discovery-playlists.ts'
  import Icon from './ui/Icon.svelte'

  let { mobile = false, onOpenRecommendation, onPlayRecommendation, onOpenLogin }: {
    mobile?: boolean
    onOpenRecommendation?: (key: DiscoveryPlaylistKey) => void
    onPlayRecommendation?: (key: DiscoveryPlaylistKey) => boolean | void | Promise<boolean | void>
    onOpenLogin?: () => void
  } = $props()

  const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'] as const
  const now = new Date()
  const todayLabel = `${String(now.getDate()).padStart(2, '0')} ${MONTHS[now.getMonth()]}`
  const cardMeta: Record<DiscoveryPlaylistKey, { kicker: string; icon: string; badge: string; glow: string }> = {
    daily: { kicker: 'DAILY MIX', icon: 'daily', badge: '', glow: 'rgba(233, 184, 117, 0.34)' },
    heart: { kicker: 'HEARTBEAT', icon: 'heart-filled', badge: '心动', glow: 'rgba(207, 133, 111, 0.34)' },
    roaming: { kicker: 'DISCOVERY', icon: 'disc', badge: '电台', glow: 'rgba(109, 149, 144, 0.38)' },
    radar: { kicker: 'PERSONAL RADAR', icon: 'radar', badge: '雷达', glow: 'rgba(150, 148, 210, 0.34)' },
  }

  let message = $state('')
  let playingKey = $state<DiscoveryPlaylistKey | null>(null)
  let playPending = $state<DiscoveryPlaylistKey | null>(null)
  let grid = $state<HTMLElement | null>(null)
  let dotIndex = $state(0)
  let lastDiscoveryKind: string | null = null

  const activeKey = $derived(!player.playing ? null : playingKey ?? discoveryPlayback.kind)

  $effect(() => {
    auth.user
    auth.cookieOk
    message = ''
    if (!auth.isLoggedIn) playingKey = null
  })

  $effect(() => {
    const kind = discoveryPlayback.kind
    if (kind && kind !== lastDiscoveryKind) playingKey = null
    lastDiscoveryKind = kind
  })

  function isPlaying(key: DiscoveryPlaylistKey): boolean {
    return activeKey === key
  }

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

  async function togglePlay(event: MouseEvent, key: DiscoveryPlaylistKey): Promise<void> {
    event.stopPropagation()
    message = ''
    if (!auth.isLoggedIn || !auth.cookieOk) { message = '登录后查看专属歌单'; onOpenLogin?.(); return }
    if (isPlaying(key)) { player.pause(); return }
    if (playPending) return
    if (!onPlayRecommendation) { open(key); return }
    playPending = key
    try {
      const played = await onPlayRecommendation(key)
      if (played !== false) playingKey = key
    } catch (error) {
      playingKey = null
      message = error instanceof Error ? error.message : '播放失败，请稍后重试'
    } finally {
      playPending = null
    }
  }

  function syncDots(): void {
    const node = grid
    if (!node) return
    const first = node.querySelector<HTMLElement>('.editorial-card')
    if (!first) return
    const step = first.offsetWidth + 14
    if (step <= 0) return
    const max = node.scrollWidth - node.clientWidth
    const index = max > 0 && node.scrollLeft >= max - 2
      ? discoveryPlaylists.length - 1
      : Math.round(node.scrollLeft / step)
    dotIndex = Math.max(0, Math.min(discoveryPlaylists.length - 1, index))
  }
</script>

{#if auth.isLoggedIn}
  <section class="music-discovery-section discovery-hub" class:mobile aria-label="专属歌单">
    <div class="music-section-head"><h2>专属歌单</h2></div>
    <div class="discovery-hub__grid" bind:this={grid} onscroll={syncDots}>
      {#each discoveryPlaylists as playlist (playlist.key)}
        {@const meta = cardMeta[playlist.key]}
        <article class="editorial-card" class:is-playing={isPlaying(playlist.key)} style={`--card-glow:${meta.glow}`} data-discovery={playlist.key}>
          <button type="button" class="editorial-card__open" data-motion="card" data-discovery={playlist.key}
            aria-label={`打开${playlist.name}`} onclick={() => open(playlist.key)}>
            <img class="card-art-main" src={cover(playlist.key, playlist.coverImgUrl)} alt="" loading="eager" referrerpolicy="no-referrer" onerror={(event) => coverFailed(event, playlist.coverImgUrl)} />
            <img class="card-art-blur" src={cover(playlist.key, playlist.coverImgUrl)} alt="" aria-hidden="true" loading="eager" referrerpolicy="no-referrer" onerror={(event) => coverFailed(event, playlist.coverImgUrl)} />
            <span class="card-bottom-scrim" aria-hidden="true"></span>
            <span class="card-specular" aria-hidden="true"></span>
            <span class="card-top-badge" class:is-today={playlist.key === 'daily'}>
              {#if playlist.key === 'daily'}
                <span>{todayLabel}</span>
              {:else}
                <Icon name={meta.icon} size={11} strokeWidth={2.2} />
                <span>{meta.badge}</span>
              {/if}
            </span>
            <span class="card-footer">
              <span class="card-text-group">
                <span class="card-kicker">{meta.kicker}</span>
                <strong class="card-title">{playlist.name}</strong>
                <span class="card-desc">{playlist.description}</span>
              </span>
            </span>
          </button>
          <button type="button" class="editorial-play" aria-label={`${isPlaying(playlist.key) ? '暂停' : '播放'} ${playlist.name}`}
            aria-pressed={isPlaying(playlist.key)} aria-busy={playPending === playlist.key} onclick={(event) => void togglePlay(event, playlist.key)}>
            {#if isPlaying(playlist.key)}
              <span class="eq-wave" aria-hidden="true"><span></span><span></span><span></span></span>
            {:else}
              <Icon name="play" size={14} fill="currentColor" />
            {/if}
          </button>
        </article>
      {/each}
    </div>
    {#if discoveryPlaylists.length > 1}
      <div class="editorial-dots" aria-hidden="true">
        {#each discoveryPlaylists as playlist, index (playlist.key)}
          <span class="ms-dot" class:active={index === dotIndex}></span>
        {/each}
      </div>
    {/if}
    {#if message}<p class="discovery-hub__message" role="status">{message}</p>{/if}
  </section>
{/if}

<style>
  .discovery-hub { --hub-gutter: var(--mobile-content-gutter, 16px); }
  .discovery-hub__grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 20px; min-width: 0; }

  .editorial-card {
    position: relative;
    aspect-ratio: 4 / 5;
    border-radius: var(--radius-editorial);
    overflow: hidden;
    background: #16161b;
    border: 1px solid rgba(255, 255, 255, 0.12);
    box-shadow: 0 14px 32px rgba(0, 0, 0, 0.28);
    isolation: isolate;
    transition: transform 0.32s cubic-bezier(0.22, 1, 0.36, 1), box-shadow 0.32s ease;
  }

  .editorial-card__open {
    position: absolute;
    inset: 0;
    z-index: 1;
    display: block;
    width: 100%;
    height: 100%;
    padding: 0;
    border: 0;
    border-radius: inherit;
    background: transparent;
    color: #fff;
    font-family: inherit;
    text-align: left;
    cursor: pointer;
  }
  .editorial-card__open:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: inherit; }

  .card-art-main,
  .card-art-blur {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: center 22%;
  }
  .card-art-main { z-index: 1; transition: transform 0.55s cubic-bezier(0.22, 1, 0.36, 1); }
  .card-art-blur {
    z-index: 2;
    pointer-events: none;
    filter: blur(26px) saturate(160%) brightness(0.72);
    -webkit-filter: blur(26px) saturate(160%) brightness(0.72);
    transform: scale(1.16);
    -webkit-mask-image: linear-gradient(to bottom, transparent 0%, transparent 46%, rgba(0, 0, 0, 0.72) 64%, black 78%, black 100%);
    mask-image: linear-gradient(to bottom, transparent 0%, transparent 46%, rgba(0, 0, 0, 0.72) 64%, black 78%, black 100%);
  }

  .card-bottom-scrim {
    position: absolute;
    inset: 0;
    z-index: 3;
    pointer-events: none;
    background: linear-gradient(to bottom, rgba(0, 0, 0, 0.16) 0%, transparent 28%, transparent 48%, rgba(12, 12, 16, 0.58) 72%, rgba(12, 12, 16, 0.86) 100%);
  }

  .card-specular {
    position: absolute;
    inset: 0;
    z-index: 4;
    pointer-events: none;
    border-radius: inherit;
    box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.28);
  }

  .card-top-badge {
    position: absolute;
    top: 12px;
    left: 12px;
    z-index: 5;
    display: inline-flex;
    align-items: center;
    gap: 5px;
    height: 24px;
    padding: 0 9px;
    border-radius: 999px;
    background: rgba(16, 16, 22, 0.52);
    backdrop-filter: blur(14px);
    -webkit-backdrop-filter: blur(14px);
    border: 1px solid rgba(255, 255, 255, 0.18);
    color: rgba(255, 255, 255, 0.94);
    font-size: 10.5px;
    font-weight: 700;
    letter-spacing: 0.05em;
    font-variant-numeric: tabular-nums;
    pointer-events: none;
  }
  .card-top-badge.is-today { background: var(--accent); border-color: rgba(255, 255, 255, 0.26); }

  .card-footer {
    position: absolute;
    left: 16px;
    right: 60px;
    bottom: 15px;
    z-index: 6;
    display: flex;
    align-items: flex-end;
    pointer-events: none;
  }
  .card-text-group { min-width: 0; display: flex; flex-direction: column; gap: 3px; }
  .card-kicker {
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.08em;
    text-transform: uppercase;
    color: rgba(255, 255, 255, 0.62);
  }
  .card-title {
    font-size: 18px;
    font-weight: 700;
    color: #ffffff;
    line-height: 1.2;
    text-shadow: 0 2px 10px rgba(0, 0, 0, 0.25);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .card-desc {
    font-size: 12px;
    color: rgba(255, 255, 255, 0.76);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .editorial-play {
    position: absolute;
    right: 14px;
    bottom: 13px;
    z-index: 7;
    width: 38px;
    height: 38px;
    padding: 0;
    border-radius: 999px;
    border: 1px solid rgba(255, 255, 255, 0.24);
    background: rgba(24, 24, 30, 0.56);
    backdrop-filter: blur(16px);
    -webkit-backdrop-filter: blur(16px);
    color: #ffffff;
    font-family: inherit;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
    cursor: pointer;
    opacity: 0;
    transform: translateY(6px) scale(0.92);
    transition: opacity 0.22s ease, transform 0.26s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.16s ease, border-color 0.16s ease;
    box-shadow: 0 8px 20px rgba(0, 0, 0, 0.35);
  }
  .editorial-play:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
  .editorial-card:focus-within .editorial-play,
  .editorial-card.is-playing .editorial-play { opacity: 1; transform: translateY(0) scale(1); }
  .editorial-play:hover { background: var(--accent); border-color: var(--accent); transform: scale(1.07); }
  .editorial-card.is-playing .editorial-play { background: var(--accent); border-color: rgba(255, 255, 255, 0.3); }

  .eq-wave { display: inline-flex; align-items: flex-end; gap: 2px; height: 12px; }
  .eq-wave span { width: 2.5px; background: #ffffff; border-radius: 999px; animation: eqWave 0.8s ease-in-out infinite; }
  .eq-wave span:nth-child(1) { height: 6px; animation-delay: 0s; }
  .eq-wave span:nth-child(2) { height: 12px; animation-delay: 0.18s; }
  .eq-wave span:nth-child(3) { height: 8px; animation-delay: 0.36s; }
  @keyframes eqWave { 0%, 100% { transform: scaleY(0.4); } 50% { transform: scaleY(1); } }

  .editorial-dots { display: none; align-items: center; justify-content: center; gap: 5px; margin-top: -2px; }
  .ms-dot { width: 5px; height: 5px; border-radius: 999px; background: var(--border-strong); transition: width 0.25s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.2s ease; }
  .ms-dot.active { width: 18px; background: var(--text); }

  .discovery-hub__message { margin: 0; color: var(--text-secondary); font-size: 12px; }

  @media (hover: hover) and (pointer: fine) {
    .editorial-card:hover { transform: translateY(-6px); box-shadow: 0 24px 48px rgba(0, 0, 0, 0.42), 0 10px 28px var(--card-glow, rgba(250, 35, 59, 0.28)); }
    .editorial-card:hover .card-art-main { transform: scale(1.055); }
    .editorial-card:hover .editorial-play { opacity: 1; transform: translateY(0) scale(1); }
  }
  .editorial-card:active { transform: scale(0.985); }

  @media (max-width: 768px) {
    .discovery-hub__grid {
      display: flex;
      gap: 14px;
      overflow-x: auto;
      padding: 4px var(--hub-gutter) 14px;
      margin: 0 calc(-1 * var(--hub-gutter));
      scroll-snap-type: x mandatory;
      scroll-padding-left: var(--hub-gutter);
      scrollbar-width: none;
      -webkit-overflow-scrolling: touch;
    }
    .discovery-hub__grid::-webkit-scrollbar { display: none; }
    .editorial-card { flex: 0 0 196px; scroll-snap-align: start; border-radius: var(--radius-lg); }
    .editorial-card:hover, .editorial-card:active { transform: none; box-shadow: 0 14px 32px rgba(0, 0, 0, 0.28); }
    .editorial-card:hover .card-art-main { transform: none; }
    .card-footer { left: 13px; right: 52px; bottom: 13px; }
    .card-title { font-size: 16px; }
    .editorial-play { right: 12px; bottom: 12px; width: 32px; height: 32px; opacity: 0.92; transform: none; }
    .editorial-dots { display: flex; }
  }

  @media (prefers-reduced-motion: reduce) {
    .editorial-card, .card-art-main, .editorial-play, .ms-dot { transition: none; }
    .editorial-card:hover, .editorial-card:active { transform: none; }
    .editorial-card:hover .card-art-main { transform: none; }
    .eq-wave span { animation: none; }
  }
</style>
