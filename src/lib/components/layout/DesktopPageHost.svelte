<script lang="ts">
  import { settingsCategory } from '../../pages/settings-navigation.ts'
  import { router } from '../../stores/router.svelte.ts'
  import { pageMotion, captureReturnCover, flyBackToOrigin } from '../../app/desktop-motion.ts'
  import type { AccentThemeName } from '../../theme/accent.ts'
  import { lazyModule } from '../../app/lazy-module.ts'
  import { tick } from 'svelte'
  import { createScrollMemory, setScrollViewport } from '../../app/scroll-viewport.ts'
  import { requestBack } from '../../app/back-navigation.ts'
  import { createPageChromeHost, setPageChromeHost } from '../../app/page-chrome.svelte.ts'
  import { openAlbumRef, openArtistRef, openPlaylistRef } from '../../app/nav-refs.ts'
  import Icon from '../ui/Icon.svelte'
  import BackButton from '../ui/BackButton.svelte'
  import { provideLayoutSurface } from '../../app/layout-surface.ts'

  let {
    theme,
    accentTheme,
    onOpenLogin,
    onSetTheme,
    onSetAccentTheme,
    targetUser = null,
    onUnreadChange,
  }: {
    theme: string
    accentTheme: AccentThemeName
    onOpenLogin: () => void
    onSetTheme: (value: string) => void
    onSetAccentTheme: (value: string) => void
    targetUser?: unknown
    onUnreadChange?: (count: number) => void
  } = $props()
  provideLayoutSurface('desktop')

  // 向页面暴露滚动视口：页面不再按 class 查找 .content-scroll
    // 页面返回按钮与外壳返回走同一套层级：弹层 → 浮层 → 页面历史
  function goBackFromPage(): void { requestBack() }

let scrollEl = $state<HTMLElement | null>(null)
  const scrollMemory = createScrollMemory()
  let currentScrollKey = ''
  let observedScroller: HTMLElement | null = null
  let restoreToken = 0
  let stopRestoreCleanup: (() => void) | null = null
  setScrollViewport({
    element: () => scrollEl,
    top: () => scrollEl?.getBoundingClientRect().top ?? 0,
    entered: () => {},
    restoresScroll: true,
  })
  // 桌面没有顶部操作栏，只承接页面提供的返回行为
  const pageChrome = createPageChromeHost()
  setPageChromeHost(pageChrome)

  const PLAYLIST_VIEWS = new Set(['playlist', 'album', 'recommendation'])
  // 从这些主页面进入详情时保留它们的 DOM，返回时不再重挂（不重新请求、不重置滚动）
  const KEEP_ALIVE = new Set(['library', 'explore', 'search', 'recent', 'liked', 'cloud', 'dailyHistory', 'localMusic', 'listeningStats', 'settings', 'messages', 'about'])
  const keepAlive = (view: string) => KEEP_ALIVE.has(view) || !!settingsCategory(view)
  const scrollKeyForActive = () => {
    const view = router.activeView
    return keepAlive(view) ? view : `${view}:${router.selectedId ?? ''}`
  }
  function cancelScheduledRestore(): void {
    restoreToken++
    stopRestoreCleanup?.()
    stopRestoreCleanup = null
  }
  function scheduleScrollRestore(key: string, target: number): void {
    cancelScheduledRestore()
    const token = restoreToken
    const apply = () => {
      if (token !== restoreToken) return
      const scroller = scrollEl
      if (scroller && currentScrollKey === key) scroller.scrollTop = target
    }
    apply()
    requestAnimationFrame(apply)
    if (target <= 0) return
    const scroller = scrollEl
    if (!scroller) return
    let observer: ResizeObserver | null = null
    let timer: ReturnType<typeof setTimeout> | null = null
    const stop = () => {
      if (token !== restoreToken) return
      restoreToken++
      stopRestoreCleanup = null
      observer?.disconnect()
      if (timer) clearTimeout(timer)
      scroller.removeEventListener('wheel', stop)
      scroller.removeEventListener('touchstart', stop)
      scroller.removeEventListener('pointerdown', stop)
    }
    stopRestoreCleanup = stop
    const page = scroller.querySelector<HTMLElement>('.page-enter:not(.page-cache)')
    if (typeof ResizeObserver !== 'undefined' && page) {
      observer = new ResizeObserver(apply)
      observer.observe(page)
    }
    scroller.addEventListener('wheel', stop, { passive: true })
    scroller.addEventListener('touchstart', stop, { passive: true })
    scroller.addEventListener('pointerdown', stop, { passive: true })
    timer = setTimeout(stop, 1500)
  }
  $effect.pre(() => {
    const key = scrollKeyForActive()
    const scroller = scrollEl
    if (key === currentScrollKey && scroller === observedScroller) return
    if (observedScroller && currentScrollKey) {
      scrollMemory.remember(currentScrollKey, observedScroller.scrollTop)
    }
    cancelScheduledRestore()
    currentScrollKey = key
    observedScroller = scroller
    if (!scroller) return
    const target = scrollMemory.recall(key)
    void tick().then(() => {
      if (currentScrollKey !== key || scrollEl !== scroller) return
      scheduleScrollRestore(key, target)
    })
  })
  $effect(() => () => {
    if (observedScroller && currentScrollKey) {
      scrollMemory.remember(currentScrollKey, observedScroller.scrollTop)
    }
    cancelScheduledRestore()
  })
  let cachedView = $state<string | null>(null)
  let lastView = router.activeView
  let mountedViews = $derived(cachedView && cachedView !== router.activeView ? [cachedView, router.activeView] : [router.activeView])

  $effect.pre(() => {
    const view = router.activeView
    if (view === lastView) return
    // 从主页面进详情时把上一页留在 DOM 里；回到任一主页面就不再需要旧缓存
    if (keepAlive(view)) cachedView = null
    else if (keepAlive(lastView)) cachedView = lastView
    lastView = view
  })

  const loadExplorePage = lazyModule(() => import('../../pages/pc/Explore.svelte'))
  const loadDailyHistoryPage = lazyModule(() => import('../../pages/pc/DailyHistory.svelte'))
  const loadSearchPage = lazyModule(() => import('../../pages/SearchPage.svelte'))
  const loadArtistPage = lazyModule(() => import('../../pages/ArtistPage.svelte'))
  const loadMessagesPage = lazyModule(() => import('../../pages/pc/Messages.svelte'))
  const loadLibraryPage = lazyModule(() => import('../../pages/pc/Library.svelte'))
  const loadRecentPage = lazyModule(() => import('../../pages/pc/Recent.svelte'))
  const loadLocalMusicPage = lazyModule(() => import('../../pages/LocalMusicPage.svelte'))
  const loadCloudPage = lazyModule(() => import('../../pages/pc/CloudDisk.svelte'))
  const loadListeningStatsPage = lazyModule(() => import('../../pages/pc/ListeningReport.svelte'))
  const loadSettingsPage = lazyModule(() => import('../../pages/Settings.svelte'))
  const loadLikedPage = lazyModule(() => import('../../pages/pc/Liked.svelte'))
  const loadPlaylistPage = lazyModule(() => import('../../pages/PlaylistPage.svelte'))
  const loadAboutPage = lazyModule(() => import('../../pages/AboutPage.svelte'))

  $effect.pre(() => {
    // 离开歌单/专辑/推荐页时先把封面位置记下来，回来后再飞到原来那张卡上
    if (router.routeTransition !== 'back' || !PLAYLIST_VIEWS.has(router.previousView)) return
    captureReturnCover(scrollEl?.querySelector<HTMLImageElement>('.playlist-cover') ?? null)
    // 资料库自己会先恢复滚动位置再飞（顺序不同），这里只兜其它来源页
    if (router.activeView !== 'library') flyBackToOrigin()
  })

  // 空闲时按侧栏顺序预取全部页面模块；带超时兜底，持续动画时也能在后台完成预热
  $effect(() => {
    const idle = window.requestIdleCallback ?? ((fn: () => void) => setTimeout(fn, 0))
    const cancel = window.cancelIdleCallback ?? clearTimeout
    const loaders = [
      loadLibraryPage, loadExplorePage, loadSearchPage, loadRecentPage,
      loadLocalMusicPage, loadMessagesPage, loadSettingsPage, loadAboutPage,
      loadLikedPage, loadCloudPage, loadListeningStatsPage, loadPlaylistPage, loadArtistPage, loadDailyHistoryPage,
    ]
    let handle = idle(function next() {
      const loader = loaders.shift()
      if (!loader) return
      Promise.resolve(loader()).catch(() => {}).finally(() => { handle = idle(next, { timeout: 300 }) })
    }, { timeout: 300 })
    return () => { loaders.length = 0; cancel(handle) }
  })
</script>

<div class="content-scroll" id="main-content" bind:this={scrollEl}>
  <div class="content-inner">
    {#if router.isSecondaryView && !settingsCategory(router.activeView) && !['dailyHistory', 'recent', 'cloud', 'liked', 'playlist', 'album', 'recommendation', 'artist'].includes(router.activeView)}
      <div class="content-back-rail">
        <BackButton onclick={() => (pageChrome.current?.back ?? router.goBack)()} />
      </div>
    {/if}
    {#each mountedViews as view (view)}
      <div
        class="page-enter"
        class:desktop-page={true}
        class:page-cache={view !== router.activeView}
        inert={view !== router.activeView}
        use:pageMotion={{ identity: `${view}:${view === router.activeView ? router.selectedId : ''}`, direction: router.routeTransition }}
      >
        {@render pageContent(view)}
      </div>
    {/each}
  </div>
</div>

{#snippet pageContent(view: string)}
      {#if view === 'playlist' || view === 'album' || view === 'recommendation'}
        {#await loadPlaylistPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default
            recommendation={view === 'recommendation'}
            playlistDetail={router.playlistDetail}
            loading={router.playlistDetailLoading}
            loadingMore={router.playlistLoadingMore}
            hasMore={router.playlistHasMore}
            error={router.playlistDetailError}
            selectedId={router.selectedId}
            heroColor={router.heroColor}
            detailType={view === 'album' ? '专辑' : '歌单'}
            onBack={goBackFromPage}
            onPlayAll={router.playAll}
            onPlayTrack={router.playTrack}
            onOpenArtist={openArtistRef}
            onOpenAlbum={openAlbumRef}
            onLoadMore={router.loadMorePlaylist}
            onRetryLoad={router.retryDetail}
            {onOpenLogin}
          />
        {/await}
      {:else if view === 'search'}
        {#await loadSearchPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default active={view === router.activeView} onOpenArtist={openArtistRef} onOpenAlbum={openAlbumRef} onOpenPlaylist={openPlaylistRef} />
        {/await}
      {:else if view === 'artist'}
        {#await loadArtistPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default
            artist={router.artistDetail}
            songs={router.artistSongs}
            albums={router.artistAlbums}
            loading={router.artistLoading}
            error={router.artistError}
            onBack={goBackFromPage}
            onPlayAll={router.playArtistAll}
            onPlayTrack={router.playArtistTrack}
            onOpenAlbum={openAlbumRef}
            onOpenArtist={openArtistRef}
            onToggleFollow={router.toggleArtistFollow}
          />
        {/await}
      {:else if view === 'explore'}
        {#await loadExplorePage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default
            active={view === router.activeView}
            onOpenRecommendation={router.goRecommendation}
            onPlayRecommendation={router.playDiscovery}
            {onOpenLogin}
            onBannerClick={router.handleBannerClick}
            onOpenPlaylist={openPlaylistRef}
            onOpenAlbum={openAlbumRef}
            onPlaySong={router.playExploreSong as (track: unknown) => void}
            onOpenArtist={openArtistRef}
          />
        {/await}
      {:else if view === 'dailyHistory'}
        {#await loadDailyHistoryPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}<module.default onOpenArtist={openArtistRef} onOpenAlbum={openAlbumRef} onBack={goBackFromPage} />{/await}
      {:else if view === 'library'}
        {#await loadLibraryPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default onOpenLogin={onOpenLogin} onOpenPlaylist={openPlaylistRef} onNavigate={router.handleNav} />
        {/await}
      {:else if view === 'recent'}
        {#await loadRecentPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}<module.default onOpenArtist={openArtistRef} onOpenAlbum={openAlbumRef} onBack={goBackFromPage} />{/await}
      {:else if view === 'cloud'}
        {#await loadCloudPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}<module.default onOpenArtist={openArtistRef} onOpenAlbum={openAlbumRef} onBack={goBackFromPage} />{/await}
      {:else if view === 'localMusic'}
        {#await loadLocalMusicPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}<module.default active={view === router.activeView} />{/await}
      {:else if view === 'listeningStats'}
        {#await loadListeningStatsPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}<module.default />{/await}
      {:else if view === 'messages'}
        {#await loadMessagesPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default onNavigate={router.handleNav} {targetUser} {onUnreadChange} />
        {/await}
      {:else if view === 'liked'}
        {#await loadLikedPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default
            onOpenArtist={openArtistRef}
            onOpenAlbum={openAlbumRef}
            onBack={goBackFromPage}
          />
        {/await}
      {:else if view === 'settings' || settingsCategory(view)}
        {#await loadSettingsPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}<module.default {theme} {accentTheme} {onSetTheme} {onSetAccentTheme} category={settingsCategory(view)} onNavigate={router.handleNav} onBack={router.goSettingsHome} {onOpenLogin} />{/await}
      {:else if view === 'about'}
        {#await loadAboutPage()}<div class="desktop-page-loading" role="status" aria-label="正在加载页面"><div class="skeleton-block"></div><div class="skeleton-block"></div></div>{:then module}
          <module.default />
        {/await}
      {/if}
{/snippet}

<style>
  /* 缓存层留在 DOM 里但不可见：返回时直接复用，不重新挂载、不重新请求 */
  .page-enter.page-cache { display: none; }
</style>
