<script lang="ts">
  import { coverUrl, progressiveCover } from '../utils/image.ts'
  import { flyCover } from '../app/desktop-motion.ts'
  import { responsive } from '../utils/responsive.ts'
  import { player } from '../stores/player.svelte.ts'
  import { tick } from 'svelte'
  import type { SongId } from '../types/music.ts'
  import PlaylistActionSheet, { playlistPortal, type PlaylistAction } from './PlaylistActionSheet.svelte'
  import { heroCreatorName, heroMetaText, heroPlayback } from './playlist-hero-content.ts'
  import Icon from './ui/Icon.svelte'
  import BackButton from './ui/BackButton.svelte'
  import LikedCoverFalls from './LikedCoverFalls.svelte'

  interface HeroDetail {
    id?: SongId
    name: string
    coverImgUrl?: string
    picUrl?: string
    creator?: unknown
    description?: string
    trackIds?: unknown[]
    tracks?: unknown[]
  }

  let {
    detail = null,
    loading = false,
    loadingMore = false,
    heroColor = '#141414',
    detailType = '歌单',
    coverTiles = [],
    coverIsBundled = false,
    showPlayingRecord = true,
    totalCount = 0,
    visibleCount = 0,
    totalDuration = 0,
    showMenu = $bindable(false),
    onPlayAll,
    onShuffle,
    onQueue,
    onNext,
    onMore,
    onShare,
    onTools,
    favorite = false,
    favoriteDisabled = false,
    favoriteLabel = '收藏歌单',
    onFavorite,
    extraMenu = [],
    onBack,
  }: {
    detail?: HeroDetail | null
    loading?: boolean
    loadingMore?: boolean
    heroColor?: string
    detailType?: string
    coverIsBundled?: boolean
    coverTiles?: string[]
    showPlayingRecord?: boolean
    totalCount?: number
    visibleCount?: number
    totalDuration?: number
    showMenu?: boolean
    onPlayAll?: () => void
    onShuffle?: () => void
    onQueue?: () => void
    onNext?: () => void
    /** 由页面统一提供的「更多」入口；顶部栏与内容区都走这里 */
    onMore?: () => void
    /** 由页面统一提供的分享入口 */
    onShare?: () => void
    onTools?: () => void
    favorite?: boolean
    favoriteDisabled?: boolean
    favoriteLabel?: string
    onFavorite?: () => void
    /** 页面自己追加的菜单项（例如 B 站收藏夹的添加/删除） */
    extraMenu?: PlaylistAction[]
    onBack?: () => void
  } = $props()

  const cover = $derived(detail?.coverImgUrl || detail?.picUrl || '')
  // 固定推荐封面来自打包资源；API 图片仍使用原来的 URL 校验和渐进加载。
  const resolvedCover = (size: number) => coverIsBundled ? cover : coverUrl(cover, size)
  function loadCover(node: HTMLImageElement, options: { source: string; size: number; bundled: boolean }) {
    let action: ReturnType<typeof progressiveCover> | null = null
    function apply(next: typeof options) {
      action?.destroy(); action = null
      if (next.bundled) node.src = next.source
      else action = progressiveCover(node, next)
    }
    apply(options)
    return { update: apply, destroy() { action?.destroy() } }
  }
  const likedTiles = $derived(coverTiles.filter(Boolean))
  const creator = $derived(rec(detail?.creator))
  const playlistTrackIds = $derived((detail?.trackIds?.length ? detail.trackIds : detail?.tracks || []).map(trackIdOf).filter((id): id is SongId => id !== null))
  const containsCurrentTrack = $derived(player.id != null && player.id !== 0 && playlistTrackIds.some(id => String(id) === String(player.id)))
  // 播放态沿用播放器状态来源；按钮语义（暂停/继续 vs 播放全部）由纯函数决定，见 playlist-hero-content.ts
  const playback = $derived(heroPlayback({
    containsCurrentTrack,
    playing: player.playing,
    visibleCount,
    compact: $responsive.isMobile,
  }))
  let menuClosing = $state(false)
  let pendingAction: (() => void) | null = null
  // 打开由页面驱动（顶部栏和 hero 按钮共用 showMenu），这里只负责清掉上一次的退场标记
  $effect(() => { if (showMenu) menuClosing = false })
  function closeMenu(action: (() => void) | null = null) { pendingAction = action; menuClosing = true }
  function finishMenu() { showMenu = false; const action = pendingAction; pendingAction = null; if (action) void tick().then(action) }
  function toggleHeroPlayback(): void {
    if (playback.mode === 'toggle') player.togglePlay()
    else onPlayAll?.()
  }
  const menuActions = $derived<PlaylistAction[]>([
    { label: playback.menuLabel, icon: playback.icon, disabled: playback.disabled, group: 'play', onSelect: () => closeMenu(toggleHeroPlayback) },
    ...(onShuffle ? [{ label: '随机播放', icon: 'shuffle-lg', disabled: !visibleCount, group: 'play', onSelect: () => closeMenu(onShuffle) }] : []),
    ...(onQueue ? [{ label: '加入播放队列', icon: 'add', disabled: !visibleCount, group: 'queue', onSelect: () => closeMenu(onQueue) }] : []),
    ...(onNext ? [{ label: '下一首插播', icon: 'queue', disabled: !visibleCount, group: 'queue', onSelect: () => closeMenu(onNext) }] : []),
    ...(onShare ? [{ label: `分享${detailType}`, icon: 'share', disabled: detail?.id == null, group: 'share', onSelect: () => closeMenu(onShare) }] : []),
    ...(onTools ? [{ label: '搜索与排序', icon: 'search', group: 'share', onSelect: () => closeMenu(onTools) }] : []),
    ...(detail?.description ? [{ label: `${detailType}简介`, icon: 'info', group: 'share', onSelect: () => closeMenu(() => descriptionExpanded = true) }] : []),
    // 页面追加项也要等菜单退场后再执行，否则弹层会被菜单挡在后面
    ...extraMenu.map(action => ({ ...action, group: action.group ?? (action.danger ? 'danger' : 'extra'), onSelect: () => closeMenu(action.onSelect) })),
  ])
  const creatorName = $derived(heroCreatorName(detail?.creator))
  const metaSummary = $derived(heroMetaText({ creatorName: '', totalCount, loading, totalDuration, loadingMore }).replace(/^ · /, ''))
  const likedCountLabel = $derived(totalCount > 0 ? `${totalCount} 首歌曲` : metaSummary)
  let descriptionExpanded = $state(false)
  let coverFailed = $state(false)
  $effect(() => { detail; descriptionExpanded = false; coverFailed = false })

  function trackIdOf(value: unknown): SongId | null {
    if (typeof value === 'string' || typeof value === 'number') return value
    const record = rec(value)
    return typeof record?.id === 'string' || typeof record?.id === 'number' ? record.id : null
  }

  // 展示用格式化（时长/元信息）见 playlist-hero-content.ts
  function rec(v: unknown): Record<string, unknown> | null {
    return typeof v === 'object' && v !== null && !Array.isArray(v) ? v as Record<string, unknown> : null
  }
</script>

{#if !detail}
  <section class="editorial-hero playlist-detail-hero playlist-detail-hero--loading" class:editorial-hero--compact={$responsive.isMobile} aria-label="正在加载歌单">
    <div class="editorial-poster" aria-hidden="true">
      <div class="playlist-hero-fallback"><Icon name="music" size={220} strokeWidth={1} /></div>
    </div>
    <div class="editorial-back"><BackButton tone="overlay" label="返回" onclick={() => onBack?.()} /></div>
    <div class="editorial-inner">
      <div class="editorial-cover editorial-cover--loading skeleton-block"></div>
      <div class="editorial-info">
        <div class="skeleton-line short"></div>
        <div class="skeleton-line medium" style="height:36px;margin:10px 0"></div>
        <div class="skeleton-line narrow"></div>
      </div>
    </div>
  </section>
{:else}
  <section class="editorial-hero playlist-detail-hero" class:editorial-hero--compact={$responsive.isMobile} class:is-syncing={loading} style={`--playlist-hero-color:${heroColor}`} aria-label={detail.name}>
    <div class="editorial-poster" aria-hidden="true">
      {#if cover && !coverFailed}
        <img class="editorial-hero-bg active" src={resolvedCover(96)} alt="" referrerpolicy="no-referrer" decoding="async" />
      {:else}
        <div class="playlist-hero-fallback"><Icon name="music" size={220} strokeWidth={1} /></div>
      {/if}
    </div>

    <div class="editorial-back"><BackButton tone="overlay" label="返回" onclick={() => onBack?.()} /></div>

    <div class="editorial-inner">
      <div class="editorial-cover" class:is-liked={likedTiles.length > 0}>
        {#if likedTiles.length > 0}
          <div class="playlist-liked-mosaic" aria-hidden="true"><LikedCoverFalls covers={likedTiles} threeColumns /></div>
          <button type="button" class="playlist-liked-open" aria-label={`播放 ${detail.name}`} onclick={toggleHeroPlayback}>
            <span class="playlist-liked-info">
              <strong>{detail.name}</strong>
              <small>{likedCountLabel}</small>
            </span>
          </button>
          <button type="button" class="playlist-liked-play" aria-label={playback.pressed ? '暂停播放' : '播放我喜欢的音乐'} aria-pressed={playback.pressed} onclick={toggleHeroPlayback} disabled={playback.disabled}>
            <Icon name={playback.icon} size={18} fill="currentColor" />
          </button>
        {:else}
          <div class="playlist-cover-open">
            {#if cover && !coverFailed}
              <img class="playlist-cover editorial-cover-img active" use:loadCover={{ source: cover, size: $responsive.isMobile ? 480 : 720, bundled: coverIsBundled }} alt={detail.name} referrerpolicy="no-referrer" fetchpriority="high" use:flyCover onerror={() => coverFailed = true} decoding="async" />
            {:else}
              <span class="playlist-cover playlist-cover--empty"><Icon name="music" size={160} strokeWidth={1} /></span>
            {/if}
          </div>
        {/if}
      </div>

      <div class="editorial-info">
        <div class="editorial-tag">{detailType}</div>
        <h1 class="editorial-title">{detail.name}</h1>
        <p class="editorial-meta playlist-meta">
          {#if creator?.avatarUrl}<img class="playlist-meta-avatar" src={coverUrl(creator.avatarUrl as string, 48)} alt="" referrerpolicy="no-referrer" decoding="async" />{/if}
          {#if creatorName}<span class="playlist-mobile-creator">{creatorName}</span><span aria-hidden="true">·</span>{/if}
          <span>{metaSummary}</span>
        </p>
        {#if detail.description}
          <div class="playlist-desc" class:is-expanded={descriptionExpanded} title={detail.description}>{detail.description}</div>
        {/if}

        <div class="editorial-actions playlist-hero-actions">
          <button class="editorial-play playlist-play-btn" aria-label={playback.pressed ? '暂停播放' : '播放全部'} aria-pressed={playback.pressed} onclick={toggleHeroPlayback} disabled={playback.disabled}>
            <Icon name={playback.icon} size={16} fill="currentColor" />
            <span>{playback.label}</span>
          </button>
          {#if onShuffle}
            <button class="editorial-shuffle playlist-shuffle-btn" aria-label="随机播放" onclick={onShuffle} disabled={!visibleCount}>
              <Icon name="shuffle" size={16} strokeWidth={2} />
              <span>随机播放</span>
            </button>
          {/if}
          {#if onFavorite}<button class="playlist-favorite-btn" type="button" aria-label={favoriteLabel} title={favoriteLabel} aria-pressed={favorite} disabled={favoriteDisabled} onclick={onFavorite}><Icon name={favorite ? 'heart-filled' : 'heart'} size={17} fill={favorite ? 'currentColor' : 'none'} /></button>{/if}
          {#if onMore}<button class="playlist-more-btn" type="button" aria-label={`${detailType}操作`} aria-haspopup="dialog" aria-expanded={showMenu} onclick={() => onMore?.()}><Icon name="more" size={18} /></button>{/if}
        </div>
      </div>
    </div>
  </section>
{/if}

{#if showMenu && detail}
  <div class="library-options-portal" use:playlistPortal>
  <PlaylistActionSheet show={!menuClosing} title={detail.name} subtitle={[creatorName, metaSummary].filter(Boolean).join(' · ')} cover={cover} {coverIsBundled} actions={menuActions} label={`${detailType}操作`} bottomOnDesktop
    onPlay={visibleCount || containsCurrentTrack ? () => closeMenu(toggleHeroPlayback) : undefined} onClose={() => closeMenu()} onClosed={finishMenu} />
  </div>
{/if}

<style>
  .playlist-more-btn { display: none; }
  .playlist-favorite-btn { display: none; }

  .playlist-hero-fallback {
    position: absolute;
    inset: 0;
    display: grid;
    place-items: center;
    color: rgba(255, 255, 255, .2);
    background:
      radial-gradient(120% 150% at 18% 8%, rgba(255, 255, 255, .16), transparent 50%),
      linear-gradient(140deg, #33363d, #1a1c20 68%, #111214 100%);
  }

  .playlist-hero-fallback :global(svg) {
    width: clamp(160px, 24vw, 240px);
    height: auto;
  }

  .playlist-cover--empty {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    display: grid;
    place-items: center;
    background: #1a1a1f;
    color: var(--hero-text-tertiary);
  }

  .playlist-cover--empty :global(svg) { width: 42%; height: auto; }

  .editorial-cover.is-liked::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: 1;
    border-radius: inherit;
    background: linear-gradient(to top, rgb(0 0 0 / .94) 0%, rgb(0 0 0 / .52) 11%, rgb(0 0 0 / .12) 19%, transparent 27%);
    pointer-events: none;
  }
  .playlist-liked-mosaic { position: absolute; inset: 0; z-index: 0; overflow: hidden; border-radius: inherit; background: var(--bg-layer); }
  .playlist-liked-mosaic :global(.liked-falls-badge) { display: none; }
  .playlist-liked-open { position: absolute; inset: 0; z-index: 2; display: block; width: 100%; padding: 0; border: 0; background: transparent; color: #fff; font: inherit; text-align: left; cursor: pointer; }
  .playlist-liked-open:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .playlist-liked-info { position: absolute; inset: auto 0 0 0; display: grid; gap: 2px; padding: 16px 62px 16px 16px; }
  .playlist-liked-info strong { overflow: hidden; font-size: clamp(18px, 1.9vw, 24px); font-weight: 700; line-height: 1.25; text-overflow: ellipsis; text-shadow: 0 1px 3px rgb(0 0 0 / .45); white-space: nowrap; }
  .playlist-liked-info small { color: rgb(255 255 255 / .86); font-size: 12px; }
  .playlist-liked-play { position: absolute; right: 14px; bottom: 14px; z-index: 3; display: grid; place-items: center; width: 40px; height: 40px; padding: 0; border: 1px solid rgb(255 255 255 / .25); border-radius: 50%; background: var(--accent); color: #fff; cursor: pointer; box-shadow: 0 6px 18px color-mix(in srgb, var(--accent) 45%, transparent), var(--card-highlight); transition: scale 150ms ease, background-color 150ms ease; }
  .playlist-liked-play:hover { scale: 1.06; background: var(--accent-hover); }
  .playlist-liked-play:disabled { opacity: .65; cursor: default; scale: 1; }
  .playlist-liked-play:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
  :global(html.mobile-runtime) .playlist-liked-info { padding: 10px 44px 10px 10px; }
  :global(html.mobile-runtime) .playlist-liked-info strong { font-size: 15px; }
  :global(html.mobile-runtime) .playlist-liked-info small { font-size: 11px; }
  :global(html.mobile-runtime) .playlist-liked-play { right: 8px; bottom: 8px; width: 32px; height: 32px; }

  .playlist-desc {
    max-width: min(620px, 100%);
    margin-top: 8px;
    overflow: hidden;
    color: var(--hero-text-secondary);
    font-size: 12px;
    line-height: 1.45;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .playlist-desc.is-expanded {
    display: -webkit-box;
    -webkit-box-orient: vertical;
    line-clamp: 4;
    -webkit-line-clamp: 4;
    white-space: normal;
  }

  .playlist-favorite-btn,
  .playlist-more-btn {
    width: 38px;
    height: 38px;
    padding: 0;
    place-items: center;
    border: 0;
    border-radius: 999px;
    background: var(--hero-surface-pill);
    color: var(--hero-text);
    cursor: pointer;
    backdrop-filter: blur(14px);
    -webkit-backdrop-filter: blur(14px);
    transition: background-color .15s ease, transform .12s ease;
  }

  :global(html.mobile-runtime) .playlist-favorite-btn,
  :global(html.mobile-runtime) .playlist-more-btn { background: var(--md-container-high, var(--bg-elevated)); color: var(--text); backdrop-filter: none; -webkit-backdrop-filter: none; }
  .playlist-favorite-btn[aria-pressed="true"] { color: var(--accent); background: rgba(250, 35, 59, .14); }
  .playlist-favorite-btn:disabled { opacity: .4; cursor: default; }
  .playlist-more-btn :global(svg) { transform: rotate(90deg); }

  :global(html:not(.mobile-runtime)) .playlist-favorite-btn,
  :global(html:not(.mobile-runtime)) .playlist-more-btn { display: grid; }
  :global(html.mobile-runtime) :is(.playlist-favorite-btn, .playlist-more-btn) { display: grid; }

  .playlist-favorite-btn:hover:not(:disabled),
  .playlist-more-btn:hover { background: var(--hero-surface-pill-hover); }
  .playlist-favorite-btn:active:not(:disabled),
  .playlist-more-btn:active { transform: scale(.94); }

  .playlist-favorite-btn:focus-visible,
  .playlist-more-btn:focus-visible {
    outline: 2px solid var(--accent);
    outline-offset: 2px;
  }

  :global(html.mobile-runtime) .playlist-desc { max-width: 100%; }

  :global(html.cover-flight-reveal) .editorial-info { animation: heroInfoReveal .3s cubic-bezier(.22, 1, .36, 1) 60ms both; }
  @keyframes heroInfoReveal {
    from { opacity: 0; transform: translateY(14px); }
    to { opacity: 1; transform: none; }
  }

  @media (prefers-reduced-motion: reduce) {
    .playlist-hero-fallback { animation: none; }
    :global(html.cover-flight-reveal) .editorial-info { animation: none; }
  }
</style>