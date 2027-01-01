<script lang="ts">
  import { onDestroy, onMount, tick, untrack } from 'svelte'
  import { mobileDock } from '../../../src/lib/stores/mobile-dock.svelte.ts'
  import { reducedMotion, rememberCardOrigin, dismissTopDialog } from '../../../src/lib/app/desktop-motion.ts'
  import { configureBackNavigation, registerBackLayers, requestBack } from '../../../src/lib/app/back-navigation.ts'
  import { initialAndroidTheme, syncAndroidTheme, useLightStatusIcons } from '../../../src/lib/app/android-startup.ts'
  import { getStartupTrack } from '../../../src/lib/app/startup-track.ts'
  import { loadCachedExploreData } from '../../../src/lib/services/explore.ts'
  import { ncm } from '../../../src/lib/api/client.ts'
  import { apiSession, API_SESSION_CHANGE } from '../../../src/lib/api/session.ts'
  import { androidCommand } from '../../../src/lib/player/android-engine.ts'
  import { subscribeAndroidBack } from '../../../src/lib/app/android-back.ts'
  import { isAndroidRuntime } from '../../../src/lib/utils/runtime.ts'
  import type { SongId } from '../../../src/lib/types/music.ts'
  import { player } from '../../../src/lib/stores/player.svelte.ts'
  import { installNagiBridge } from '../../../src/lib/player/nagi-bridge.ts'
  import { discoveryPlayback } from '../../../src/lib/stores/discovery-playback.svelte.ts'
  import { searchPalette } from '../../../src/lib/app/search-palette.svelte.ts'
  import { createPlayerSurfaceController } from '../../../src/lib/player-motion/controller.ts'
  import { auth } from '../../../src/lib/stores/auth.svelte.ts'
  import { router } from '../../../src/lib/stores/router.svelte.ts'
  import { wallpaper } from '../../../src/lib/stores/wallpaper.svelte.ts'
  import { getStorage, setStorage } from '../../../src/lib/utils/storage.ts'
  import { REMOTE_SETTINGS_EVENT, notifySettingChanged } from '../../../src/lib/utils/setting-events.ts'
  import { ztSync } from '../../../src/lib/stores/zt-sync.svelte.ts'
  import { getSetting, migrateSettings, setSetting } from '../../../src/lib/utils/settings.ts'
  import { SETTING_DEFINITIONS, settingValueForLayout } from '../../../src/lib/settings/definitions.ts'
  import { countUnreadMessages, getInitialMessageReadState, loadMessageReadState } from '../../../src/lib/services/message-read-state.ts'
  import { extractMessageList, loadPrivateMessageResponse } from '../../../src/lib/services/message-data.ts'
  import { coverUrl } from '../../../src/lib/utils/image.ts'
  import { syncPlaybackActivity } from '../../../src/lib/app/idle-hibernation.ts'
  import { createThemeTransition } from '../../../src/lib/app/theme-transition.ts'
  import { openAlbumRef, openArtistRef, openPlaylistRef } from '../../../src/lib/app/nav-refs.ts'
  import { applyAccentProperties, extractCoverAccent, getAccentProperties, normalizeAccentTheme } from '../../../src/lib/theme/accent.ts'
  import type { AccentThemeName } from '../../../src/lib/theme/accent.ts'
  import Sidebar from '../../../src/lib/components/Sidebar.svelte'
  import MobileApp from './components/MobileApp.svelte'
  import { provideLayoutSurface } from '../../../src/lib/app/layout-surface.ts'
  import MobileMiniPlayer from '../../../src/lib/components/MobileMiniPlayer.svelte'
  import QueuePanel from '../../../src/lib/components/QueuePanel.svelte'
  import FollowDialog from '../../../src/lib/components/FollowDialog.svelte'
  import PlayerSurface from '../../../src/lib/components/PlayerSurface.svelte'
  import LoginOverlay from '../../../src/lib/components/LoginOverlay.svelte'
  import SearchOverlay from '../../../src/lib/components/SearchOverlay.svelte'
  import WallpaperLayer from '../../../src/lib/components/WallpaperLayer.svelte'
  import Toast from '../../../src/lib/components/ui/Toast.svelte'
  import PlayerHud from '../../../src/lib/components/ui/PlayerHud.svelte'
  import { mobileFeedback } from '../../../src/lib/app/mobile-feedback.ts'
  import { mobileSheetTiming } from '../../../src/lib/app/mobile-interaction.ts'

  type MessageTargetUser = { userId: SongId; nickname?: unknown; avatarUrl?: unknown }
  let { onReady }: { onReady?: () => void } = $props()
  const notifyShellReady = () => onReady?.()
  provideLayoutSurface('mobile')

  // 独立移动端外壳：始终走手持端布局，不再由窗口尺寸/桌面分支切换。
  const isMobile = true
  const isMobileRuntime = (): boolean => true

  onMount(() => { ztSync.init(); return installNagiBridge() })

  const mobileSurface = createPlayerSurfaceController()
  let showSheet = $state(false)
  let pendingOverlayArtist: number | null = null
  let artistNavigationTimer: ReturnType<typeof setTimeout> | undefined
  const unsubscribeSurface = mobileSurface.subscribe(({ phase }) => {
    showSheet = phase !== 'closed'
    if (phase === 'closed' && pendingOverlayArtist !== null) {
      const id = pendingOverlayArtist
      pendingOverlayArtist = null
      void tick().then(() => { if (!showSheet) router.goArtist(id) })
    }
  })
  onDestroy(() => {
    if (artistNavigationTimer) clearTimeout(artistNavigationTimer)
    unsubscribeSurface()
    mobileSurface.destroy()
  })

  let showLogin = $state(false)
  let showFollowDialog = $state(false)
  let showQueuePanel = $state(false)
  let showMobileDrawer = $state(false)
  let mobileMenuTrigger: HTMLButtonElement | null = null
  let messageTargetUser = $state<MessageTargetUser | null>(null)
  let notificationUnread = $state(0)
  let mobileDialogOpen = $state(false)

  $effect(() => {
    const root = document.documentElement
    const sync = () => { mobileDialogOpen = root.classList.contains('mobile-panel-open') }
    const observer = new MutationObserver(sync)
    observer.observe(root, { attributes: true, attributeFilter: ['class'] })
    sync()
    return () => observer.disconnect()
  })

  $effect(() => {
    if (!isAndroidRuntime()) return
    const atRoot = router.activeView === 'explore' || router.activeView === 'library'
    const hasBackTarget = mobileDialogOpen || showMobileDrawer || showSheet || showQueuePanel || router.routeStack.length > 0 || !atRoot
    if (!hasBackTarget) return
    return subscribeAndroidBack(() => { requestBack() })
  })

  function hasBackTargetNow(): boolean {
    if (mobileDialogOpen || showMobileDrawer || showSheet || showQueuePanel) return true
    if (router.routeStack.length > 0) return true
    return router.activeView !== 'explore' && router.activeView !== 'library'
  }
  configureBackNavigation({ dismissDialog: dismissTopDialog, popPage: () => router.goBack() })
  registerBackLayers({
    drawer: () => { if (!showMobileDrawer) return false; closeMobileDrawer(); return true },
    sheet: () => showSheet ? (closeSheet(), true) : false,
    queue: () => showQueuePanel ? (closeQueue(), true) : false,
  })

  $effect(() => {
    const onKeydown = (event: KeyboardEvent) => {
      if (event.key !== 'Escape' || event.defaultPrevented) return
      const target = event.target
      if (target instanceof HTMLElement && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)) return
      if (!hasBackTargetNow()) return
      event.preventDefault()
      requestBack()
    }
    window.addEventListener('keydown', onKeydown)
    return () => window.removeEventListener('keydown', onKeydown)
  })

  $effect(() => {
    const feedback = mobileFeedback(document.body)
    document.body.addEventListener('click', rememberCardOrigin, true)
    return () => {
      feedback.destroy()
      document.body.removeEventListener('click', rememberCardOrigin, true)
    }
  })

  // ── 主题与强调色 ──
  migrateSettings()
  function normalizeTheme(value: string): 'light' | 'dark' { return value === 'light' || value === 'dark' ? value : 'dark' }
  let theme = $state<string>(normalizeTheme(getStorage('zheting-theme', initialAndroidTheme())))
  let accentTheme = $state<AccentThemeName>(normalizeAccentTheme(getSetting('accent_theme', 'red')))
  let accentRequestId = 0
  let accentTransitionTimer: ReturnType<typeof setTimeout> | undefined
  let lastCoverAccent: Awaited<ReturnType<typeof extractCoverAccent>> = null

  $effect(() => {
    const apply = (event: Event) => {
      const prefs = (event as CustomEvent<{ theme?: unknown; accentTheme?: unknown }>).detail
      if (prefs?.theme === 'light' || prefs?.theme === 'dark') theme = prefs.theme
      if (typeof prefs?.accentTheme === 'string') accentTheme = normalizeAccentTheme(prefs.accentTheme)
    }
    window.addEventListener(REMOTE_SETTINGS_EVENT, apply)
    return () => window.removeEventListener(REMOTE_SETTINGS_EVENT, apply)
  })

  function syncSystemTheme(value: string): void {
    const nextTheme = normalizeTheme(value)
    const dark = nextTheme === 'dark'
    document.body.style.backgroundColor = dark ? '#111113' : '#ffffff'
    document.documentElement.setAttribute('data-theme', nextTheme)
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light'
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', dark ? '#111113' : '#ffffff')
    document.querySelector('meta[name="color-scheme"]')?.setAttribute('content', dark ? 'dark light' : 'light dark')
  }

  function commitAccent(properties: Record<string, string>): void {
    const root = document.documentElement
    root.classList.add('accent-color-transitioning')
    applyAccentProperties(root, properties)
    const shell = document.querySelector('.app-shell')
    if (shell) applyAccentProperties(shell as HTMLElement, properties)
    clearTimeout(accentTransitionTimer)
    accentTransitionTimer = setTimeout(() => root.classList.remove('accent-color-transitioning'), 480)
  }

  auth.init()
  $effect(() => {
    if (!isAndroidRuntime()) return
    const sync = () => {
      const cookie = auth.isLoggedIn && auth.cookieOk ? apiSession.getCookie() : ''
      void androidCommand('listeningAccount', { base: apiSession.getBase(), cookie })
        .catch(() => console.warn('[Listening] Android account sync unavailable'))
    }
    sync()
    window.addEventListener(API_SESSION_CHANGE, sync)
    return () => window.removeEventListener(API_SESSION_CHANGE, sync)
  })
  $effect(() => {
    const owner = auth.isLoggedIn && auth.cookieOk ? auth.user : null
    untrack(() => { void loadCachedExploreData(ncm, owner).catch(() => {}) })
  })
  $effect(() => { syncPlaybackActivity(player.playing, player.loading) })

  player.setAuthProvider({
    isLoggedIn: () => auth.isLoggedIn,
    getVipInfo: () => auth.vipInfo,
    isVip: () => auth.isVip,
    checkLoginStatus: () => auth.checkLoginStatus(),
  })
  $effect(() => { untrack(() => player.restore()) })
  $effect(() => {
    auth.user; auth.isLoggedIn; auth.cookieOk
    player.queueRevision; player.queueIndex; player.id; player.mode
    untrack(() => { discoveryPlayback.update(); router.syncRecommendationAccount() })
  })
  $effect(() => {
    const savePlaybackState = () => player.save()
    const saveWhenHidden = () => { if (document.visibilityState === 'hidden') savePlaybackState() }
    window.addEventListener('pagehide', savePlaybackState)
    document.addEventListener('visibilitychange', saveWhenHidden)
    return () => {
      window.removeEventListener('pagehide', savePlaybackState)
      document.removeEventListener('visibilitychange', saveWhenHidden)
    }
  })

  let _prevCookieOk = $state(true)
  $effect(() => {
    if (_prevCookieOk && !auth.cookieOk && auth.isLoggedIn) showLogin = true
    _prevCookieOk = auth.cookieOk
  })

  $effect(() => { document.documentElement.style.backgroundColor = normalizeTheme(theme) === 'dark' ? '#111113' : '#ffffff' })
  $effect(() => { const nextTheme = normalizeTheme(theme); if (nextTheme !== theme) theme = nextTheme; syncSystemTheme(nextTheme); setStorage('zheting-theme', nextTheme) })
  $effect(() => { const nextTheme = normalizeTheme(theme); syncAndroidTheme(nextTheme, useLightStatusIcons(nextTheme, isMobile, showSheet)) })
  $effect(() => {
    document.documentElement.classList.toggle('custom-wallpaper', wallpaper.active)
    return () => document.documentElement.classList.remove('custom-wallpaper')
  })
  $effect(() => {
    const selected = normalizeAccentTheme(accentTheme)
    const colorMode = normalizeTheme(theme)
    const currentCover = player.cover
    const requestId = ++accentRequestId
    setSetting('accent_theme', selected)
    commitAccent(getAccentProperties(selected, colorMode, lastCoverAccent))
    if (selected !== 'cover' || !currentCover) return
    extractCoverAccent(coverUrl(currentCover, 96)).then((color) => {
      if (requestId !== accentRequestId || !color) return
      lastCoverAccent = color
      commitAccent(getAccentProperties(selected, colorMode, color))
    })
  })
  $effect(() => {
    if (!auth.isLoggedIn) { notificationUnread = 0; return }
    let cancelled = false
    Promise.all([loadPrivateMessageResponse(), loadMessageReadState()])
      .then(([res, readState]) => {
        if (cancelled) return
        const messages = extractMessageList(res)
        notificationUnread = countUnreadMessages(messages, readState ?? getInitialMessageReadState())
      })
      .catch(() => { if (!cancelled) notificationUnread = 0 })
    return () => { cancelled = true }
  })

  // ── UI 操作 ──
  function openSheet(): void {
    pendingOverlayArtist = null
    if (artistNavigationTimer) clearTimeout(artistNavigationTimer)
    mobileSurface.open()
  }
  function closeSheet(): void { mobileSurface.close() }
  function openArtistFromMobileOverlay(id: number | null): void {
    if (!id) return
    if (artistNavigationTimer) clearTimeout(artistNavigationTimer)
    if (showQueuePanel) showQueuePanel = false
    if (showSheet) {
      pendingOverlayArtist = id
      closeSheet()
    } else {
      artistNavigationTimer = setTimeout(() => {
        artistNavigationTimer = undefined
        if (!showSheet && !showQueuePanel) router.goArtist(id)
      }, reducedMotion() ? 0 : mobileSheetTiming.exit)
    }
  }
  function toggleQueue(): void { showQueuePanel = !showQueuePanel }
  function closeQueue(): void { showQueuePanel = false }
  function openMobileDrawer(trigger: HTMLButtonElement): void {
    mobileMenuTrigger = trigger
    showMobileDrawer = true
  }
  function closeMobileDrawer(restoreFocus = true): void {
    if (!showMobileDrawer) return
    showMobileDrawer = false
    if (restoreFocus) tick().then(() => mobileMenuTrigger?.focus())
  }
  $effect(() => {
    if (!showMobileDrawer) return
    const onKeyDown = (event: KeyboardEvent) => { if (event.key === 'Escape') closeMobileDrawer() }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  })
  function setTheme(value: string): void { toggleTheme(undefined, normalizeTheme(value)) }
  function setAccentTheme(value: string): void { accentTheme = normalizeAccentTheme(value) }
  function openMessageWithUser(user: MessageTargetUser): void {
    if (!auth.isLoggedIn) { showLogin = true; return }
    showFollowDialog = false; messageTargetUser = user; router.handleNav('messages', undefined, true)
  }
  const toggleTheme = createThemeTransition({ getTheme: () => theme, setTheme: (value) => { theme = value; setStorage('zheting-theme', normalizeTheme(value)); notifySettingChanged('theme') }, tick })
  const defaultPage = settingValueForLayout(SETTING_DEFINITIONS.default_page, getSetting('default_page'), isMobileRuntime())
  router.handleNav(defaultPage)
</script>

<WallpaperLayer />

<main class="app-shell" inert={showSheet || showQueuePanel || showLogin || showFollowDialog} class:has-wallpaper={wallpaper.active} data-theme={theme}>
  <a href="#main-content" class="skip-link">跳到主要内容</a>
  <Sidebar
    activeView={router.activeView}
    {theme}
    inDrawer={true}
    open={showMobileDrawer}
    notificationUnread={notificationUnread}
    refreshKey={router.refreshKey}
    onNavigate={(view: string, extra?: number | null) => { router.handleNav(view, extra, true) }}
    onToggleTheme={toggleTheme}
    onOpenLogin={() => { showLogin = true }}
    onRequestClose={() => closeMobileDrawer()}
  />

  {#if showMobileDrawer}
    <button class="mobile-sidebar-backdrop" type="button" aria-label="关闭导航菜单" onclick={() => closeMobileDrawer()}></button>
  {/if}

  <div class="main-area" inert={showMobileDrawer}>
    <MobileApp
      activeView={router.activeView}
      onReady={notifyShellReady}
      {theme}
      onNavigate={router.handleNav}
      onOpenPlaylist={openPlaylistRef}
      onOpenAlbum={openAlbumRef}
      onOpenArtist={openArtistRef}
      onOpenLogin={() => { showLogin = true }}
      onSetTheme={setTheme}
      {accentTheme}
      onSetAccentTheme={setAccentTheme}
      onBack={() => { requestBack() }}
      onOpenMenu={openMobileDrawer}
      targetUser={messageTargetUser}
      unread={notificationUnread}
      onUnreadChange={(count: unknown) => { notificationUnread = count as number }}
    />
  </div>

  {#if player.id || getStartupTrack(player)}
    <div class="player-bar-wrap" class:floating-dock={mobileDock.config.layout === 'floating'} class:queue-open={showQueuePanel}>
      <MobileMiniPlayer controller={mobileSurface} onOpenSheet={openSheet} onToggleQueue={toggleQueue} {showQueuePanel} />
    </div>
  {/if}
</main>

<PlayerSurface mobile={true} show={showSheet} controller={mobileSurface} onClose={closeSheet}
  onOpenMobileArtist={openArtistFromMobileOverlay} onOpenArtist={router.goArtist}
  onOpenAlbum={router.goAlbum} onOpenPlaylist={router.goPlaylist} onToggleTheme={toggleTheme}
  showLocalQueue={showQueuePanel} toggleLocalQueue={toggleQueue} />
<LoginOverlay showLogin={showLogin} onClose={() => { showLogin = false }} />
<SearchOverlay show={searchPalette.open} onClose={() => searchPalette.close()}
  onOpenArtist={openArtistRef} onOpenAlbum={openAlbumRef} onOpenPlaylist={openPlaylistRef} />
<FollowDialog show={showFollowDialog} user={auth.user} onClose={() => { showFollowDialog = false }} onOpenMessage={openMessageWithUser} />
<QueuePanel show={showQueuePanel} onClose={closeQueue} onOpenArtist={openArtistFromMobileOverlay} mobileVisible={true} />
<Toast />
<PlayerHud />
