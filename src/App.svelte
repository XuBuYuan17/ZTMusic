<script lang="ts">
  import { flushSync, onDestroy, onMount, tick, untrack } from 'svelte'
  import { mobileDock } from './lib/stores/mobile-dock.svelte.ts'
  import { desktopFeedback, reducedMotion, rememberCardOrigin, dismissTopDialog } from './lib/app/desktop-motion.ts'
  import { configureBackNavigation, registerBackLayers, requestBack } from './lib/app/back-navigation.ts'
  import { initialAndroidTheme, syncAndroidTheme, useLightStatusIcons } from './lib/app/android-startup.ts'
  import { getStartupTrack } from './lib/app/startup-track.ts'
  import { loadCachedExploreData } from './lib/services/explore.ts'
  import { ncm } from './lib/api/client.ts'
  import { apiSession, API_SESSION_CHANGE } from './lib/api/session.ts'
  import { androidCommand } from './lib/player/android-engine.ts'
  import { subscribeAndroidBack } from './lib/app/android-back.ts'
  import { isAndroidRuntime } from './lib/utils/runtime.ts'
  import { canViewTransition, shouldAnimateLayoutFlip, startLayoutTransition } from './lib/app/layout-transition.ts'
  import type { SongId } from './lib/types/music.ts'
  import { player } from './lib/stores/player.svelte.ts'
  import { installNagiBridge } from './lib/player/nagi-bridge.ts'
  import { discoveryPlayback } from './lib/stores/discovery-playback.svelte.ts'
  import { playerMorph } from './lib/stores/player-morph.svelte.ts'
  import { searchPalette } from './lib/app/search-palette.svelte.ts'
  import { createPlayerSurfaceController } from './lib/player-motion/controller.ts'
  import { auth } from './lib/stores/auth.svelte.ts'
  import { router } from './lib/stores/router.svelte.ts'
  import { wallpaper } from './lib/stores/wallpaper.svelte.ts'
  import { getStorage, setStorage } from './lib/utils/storage.ts'
  import { REMOTE_SETTINGS_EVENT, notifySettingChanged } from './lib/utils/setting-events.ts'
  import { ztSync } from './lib/stores/zt-sync.svelte.ts'
  import { getSetting, migrateSettings, setSetting } from './lib/utils/settings.ts'
  import { SETTING_DEFINITIONS, settingValueForLayout } from './lib/settings/definitions.ts'
  import { countUnreadMessages, getInitialMessageReadState, loadMessageReadState } from './lib/services/message-read-state.ts'
  import { extractMessageList, loadPrivateMessageResponse } from './lib/services/message-data.ts'
  import { coverUrl } from './lib/utils/image.ts'
  import { installKeyboardShortcuts } from './lib/app/keyboard-shortcuts.ts'
  import { syncPlaybackActivity } from './lib/app/idle-hibernation.ts'
  import { playerPresentation } from './lib/stores/player-presentation.svelte.ts'
  import { createThemeTransition } from './lib/app/theme-transition.ts'
  import { lazyModule } from './lib/app/lazy-module.ts'
  import { openAlbumRef, openArtistRef, openPlaylistRef } from './lib/app/nav-refs.ts'
  import {
    applyAccentProperties,
    extractCoverAccent,
    getAccentProperties,
    normalizeAccentTheme,
  } from './lib/theme/accent.ts'
  import type { AccentThemeName } from './lib/theme/accent.ts'
  import Sidebar from './lib/components/Sidebar.svelte'
  import PlayerBar from './lib/components/PlayerBar.svelte'
  import MobileMiniPlayer from './lib/components/MobileMiniPlayer.svelte'
  import { mobileFeedback } from './lib/app/mobile-feedback.ts'
  import { mobileSheetTiming } from './lib/app/mobile-interaction.ts'
  import QueuePanel from './lib/components/QueuePanel.svelte'
  import FollowDialog from './lib/components/FollowDialog.svelte'
  import PlayerSurface from './lib/components/PlayerSurface.svelte'
  import LoginOverlay from './lib/components/LoginOverlay.svelte'
  import SearchOverlay from './lib/components/SearchOverlay.svelte'
  import WallpaperLayer from './lib/components/WallpaperLayer.svelte'
  import DesktopPageHost from './lib/components/layout/DesktopPageHost.svelte'
  import { isMobileDevice, isTouchDevice, responsive } from './lib/utils/responsive.ts'
  import { provideLayoutSurface } from './lib/app/layout-surface.ts'
  import Toast from './lib/components/ui/Toast.svelte'
  import PlayerHud from './lib/components/ui/PlayerHud.svelte'
  import WindowTitleBar from './lib/components/WindowTitleBar.svelte'
  import { isTauriDesktop } from './lib/utils/runtime.ts'

  type MessageTargetUser = { userId: SongId; nickname?: unknown; avatarUrl?: unknown }
  const isMobileRuntime = (): boolean => isMobileDevice()
  let { onReady }: { onReady?: () => void } = $props()
  const notifyShellReady = (_node?: HTMLElement) => { onReady?.() }
  onMount(() => { if (!isMobileRuntime()) notifyShellReady(); ztSync.init() })
  onMount(installNagiBridge)
  const isDesktopWindow = isTauriDesktop()
  // 浏览器开发预览也展示窗口药丸，方便直接调 UI；生产浏览器与移动端均不渲染
  const previewWindowControls = import.meta.env.DEV && !isMobileRuntime()
  // 同步打标（不能等 $effect），供全局安全区变量与窗口药丸避让在首帧生效
  if (isDesktopWindow || previewWindowControls) document.documentElement.classList.add('is-desktop')
  const loadMobileApp = lazyModule(() => import('../apps/mobile/src/components/MobileApp.svelte'))
  if (isMobileRuntime()) void loadMobileApp()
  // ── UI 状态 ──
  // PC 外壳窄于这个宽度时，260px 展开侧栏会把内容挤成一条，先收成图标栏
  // 与 design-system.css 的桌面档位对齐：<1120 自动收为图标栏，给内容让出空间
  const NARROW_SHELL_WIDTH = 1120
  const isNarrowShell = (width: number): boolean => width > 0 && width < NARROW_SHELL_WIDTH
  let sidebarCollapsed = $state(isMobileRuntime() || isNarrowShell(window.innerWidth))
  let showSheet = $state(false)
  let pendingOverlayArtist: number | null = null
  let artistNavigationTimer: ReturnType<typeof setTimeout> | undefined
  const mobileSurface = createPlayerSurfaceController()
  const unsubscribeSurface = mobileSurface.subscribe(({ phase }) => {
    showSheet = phase !== 'closed'
    if (phase === 'closed' && pendingOverlayArtist !== null) {
      const id = pendingOverlayArtist
      pendingOverlayArtist = null
      void tick().then(() => { if (!showSheet) router.goArtist(id) })
    }
  })
  onDestroy(() => { if (artistNavigationTimer) clearTimeout(artistNavigationTimer); unsubscribeSurface(); mobileSurface.destroy() })
  let showLogin = $state(false)
  let showFollowDialog = $state(false)
  let showQueuePanel = $state(false)
  let showMobileDrawer = $state(false)
  let mobileMenuTrigger: HTMLButtonElement | null = null
  let messageTargetUser = $state<MessageTargetUser | null>(null)
  let notificationUnread = $state(0)
  let isMobile = $state(isMobileRuntime())
  provideLayoutSurface(() => (isMobile ? 'mobile' : 'desktop'))
  let mobileDialogOpen = $state(false)
  $effect(() => {
    if (!isMobile) return
    const root = document.documentElement
    const sync = () => { mobileDialogOpen = root.classList.contains('mobile-panel-open') }
    const observer = new MutationObserver(sync)
    observer.observe(root, { attributes: true, attributeFilter: ['class'] })
    sync()
    return () => observer.disconnect()
  })
  // 原生返回键属于平台能力，与布局无关：Android 横屏走 PC 外壳时同样要能返回
  $effect(() => {
    if (!isAndroidRuntime()) return
    // 没有任何可返回的目标时不订阅，把返回键交还给系统（退出应用）。
    // 「根视图」按导航语义判断（home / explore 是两端各自的起点），不看窗口宽度。
    const atRoot = router.activeView === 'explore' || router.activeView === 'library'
    const hasBackTarget = mobileDialogOpen || showMobileDrawer || showSheet || playerMorph.active || showQueuePanel
      || router.routeStack.length > 0 || !atRoot
    if (!hasBackTarget) return
    return subscribeAndroidBack(() => { requestBack() })
  })
  // 「还有地方可返回吗」：弹层、浮层、页面历史或不在根视图
  function hasBackTargetNow(): boolean {
    if (mobileDialogOpen || showMobileDrawer || showSheet || playerMorph.active || showQueuePanel) return true
    if (router.routeStack.length > 0) return true
    return router.activeView !== 'explore' && router.activeView !== 'library'
  }

  // 四个返回入口（页面按钮 / 外壳 / Escape / Android）共用同一份顺序
  configureBackNavigation({ dismissDialog: dismissTopDialog, popPage: () => router.goBack() })
  registerBackLayers({
    drawer: () => {
      if (!showMobileDrawer) return false
      closeMobileDrawer()
      return true
    },
    sheet: () => showSheet ? (closeSheet(), true) : playerMorph.active ? (playerMorph.close(), true) : false,
    queue: () => (showQueuePanel ? (closeQueue(), true) : false),
  })

  // Escape：弹层自己在捕获阶段处理并停止冒泡，这里只兜底「没有弹层时的返回」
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
    if (!isMobile) return
    const feedback = mobileFeedback(document.body)
    document.body.addEventListener('click', rememberCardOrigin, true)
    return () => {
      feedback.destroy()
      document.body.removeEventListener('click', rememberCardOrigin, true)
    }
  })

  // ── 主题 ──
  migrateSettings()
  function normalizeTheme(value: string): 'light' | 'dark' { return value === 'light' || value === 'dark' ? value : 'dark' }
  let theme = $state<string>(normalizeTheme(getStorage('zheting-theme', initialAndroidTheme())))
  let accentTheme = $state<AccentThemeName>(normalizeAccentTheme(getSetting('accent_theme', 'red')))
  let accentRequestId = 0
  let accentTransitionTimer: ReturnType<typeof setTimeout> | undefined
  let lastCoverAccent: Awaited<ReturnType<typeof extractCoverAccent>> = null
  $effect(() => {
    if (typeof window === 'undefined') return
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
    if (isMobileRuntime()) document.body.style.backgroundColor = dark ? '#111113' : '#ffffff'
    document.documentElement.setAttribute('data-theme', nextTheme)
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light'
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', isMobileRuntime() ? (dark ? '#111113' : '#ffffff') : (dark ? '#0a0a0a' : '#e8e8ed'))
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
    untrack(() => {
      void loadCachedExploreData(ncm, owner).catch(() => {})
    })
  })
  // 不再主动启动初始化，改为首次使用缓存时按需懒加载
  // initDB()

  $effect(() => { syncPlaybackActivity(player.playing, player.loading) })

  // 注入 auth provider 到 player（解耦依赖）
  player.setAuthProvider({
    isLoggedIn: () => auth.isLoggedIn,
    getVipInfo: () => auth.vipInfo,
    isVip: () => auth.isVip,
    checkLoginStatus: () => auth.checkLoginStatus(),
  })

  // 播放状态恢复与首屏渲染并行，不再等待任何开屏/reveal 事件。
  $effect(() => { untrack(() => player.restore()) })

  $effect(() => {
    // 原生下一首的状态回传也经过这里，补歌不依赖发现页是否仍在显示。
    auth.user; auth.isLoggedIn; auth.cookieOk
    player.queueRevision; player.queueIndex; player.id; player.mode
    untrack(() => { discoveryPlayback.update(); router.syncRecommendationAccount() })
  })

  // 页面进入后台或窗口关闭前同步落盘，补上定时保存之间的最后一段进度与队列变化。
  $effect(() => {
    const savePlaybackState = () => player.save()
    const saveWhenHidden = () => {
      if (document.visibilityState === 'hidden') savePlaybackState()
    }
    window.addEventListener('pagehide', savePlaybackState)
    document.addEventListener('visibilitychange', saveWhenHidden)
    return () => {
      window.removeEventListener('pagehide', savePlaybackState)
      document.removeEventListener('visibilitychange', saveWhenHidden)
    }
  })


  // 上一次布局尺寸，用来判断「朝向真的翻转了」。
  // 初值给 0：启动到订阅之间的尺寸变化不算翻转，避免开场误播一次过渡。
  let layoutBox = { width: 0, height: 0 }

  function applyLayout(next: { isMobile: boolean; width: number }): void {
    // The outgoing surface loses its geometry when the layout changes.
    if (next.isMobile) playerMorph.reset(); else mobileSurface.reset()
    isMobile = next.isMobile
    // 切换到移动布局默认收起侧栏；PC 且窗口够宽时展开，窄窗口保持图标栏
    sidebarCollapsed = next.isMobile || isNarrowShell(next.width)
    // 同步更新 CSS 依赖的根元素 class（控制 Sidebar/PC 元素显示隐藏）
    document.documentElement.classList.toggle('mobile-runtime', next.isMobile)
  }

  $effect(() => {
    const u = responsive.subscribe(r => {
      const prev = layoutBox
      layoutBox = { width: r.width, height: r.height }
      // untrack：这个 effect 只负责订阅，不该因 isMobile 变化重跑
      const wasMobile = untrack(() => isMobile)
      if (r.isMobile === wasMobile) {
        // 布局没变但窗口宽度跨过窄屏阈值：PC 外壳自动收起 / 展开侧栏
        if (!r.isMobile && isNarrowShell(r.width) !== isNarrowShell(prev.width)) {
          sidebarCollapsed = isNarrowShell(r.width)
        }
        return
      }
      const animate = shouldAnimateLayoutFlip({
        wasMobile, isMobile: r.isMobile,
        prevWidth: prev.width, prevHeight: prev.height,
        width: r.width, height: r.height,
        touch: isTouchDevice(),
      })
      // 旋转是整壳销毁重建：class 切换与 Svelte 渲染必须一起落在回调内，
      // 否则旧快照会拍到「class 已换、内容未换」的错位帧
      if (animate && !reducedMotion() && canViewTransition()) {
        startLayoutTransition(() => flushSync(() => applyLayout(r)))
      } else {
        applyLayout(r)
      }
    })
    return () => u()
  })

  // 初始化时设置根元素 class（同步执行，消除 FOUC 窗口）
  {
    // 在脚本执行阶段同步设置，不等待 $effect 微任务
    if (isMobileRuntime()) {
      document.documentElement.classList.add('mobile-runtime')
    } else {
      document.documentElement.classList.remove('mobile-runtime')
    }
  }

  // 只在 cookieOk 从 true 变 false 的边沿触发弹窗，避免用户手动关闭后被 auth 抖动重新弹起
  let _prevCookieOk = $state(true)
  $effect(() => {
    if (_prevCookieOk && !auth.cookieOk && auth.isLoggedIn) showLogin = true
    _prevCookieOk = auth.cookieOk
  })

  // 键盘快捷键是输入方式，不随布局开关；输入框聚焦时由模块自身忽略
  $effect(() => installKeyboardShortcuts({ player, onSearch: () => searchPalette.show(), onToggleTranslation: () => { playerPresentation.showTranslation = !playerPresentation.showTranslation } }))

  // 拖拽发起 morph 时先收队列，避免两个 overlay 叠在一起；open 态 tools 开队列不受影响
  $effect(() => { if (playerMorph.phase === 'dragging' && showQueuePanel) showQueuePanel = false })

  $effect(() => { document.documentElement.style.backgroundColor = isMobile ? (normalizeTheme(theme) === 'dark' ? '#111113' : '#ffffff') : router.heroColor })
  $effect(() => { const nextTheme = normalizeTheme(theme); if (nextTheme !== theme) theme = nextTheme; syncSystemTheme(nextTheme); setStorage('zheting-theme', nextTheme) })
  $effect(() => {
    const nextTheme = normalizeTheme(theme)
    syncAndroidTheme(nextTheme, useLightStatusIcons(nextTheme, isMobile, showSheet))
  })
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

  // ── UI 函数 ──
  function openSheet(_originEl?: Element | null): void {
    if (!isMobile) { playerMorph.open(); return }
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
    if (!isMobile || !showMobileDrawer) return
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') closeMobileDrawer()
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  })

  $effect(() => {
    if (!isMobile) showMobileDrawer = false
  })
  function setTheme(value: string): void { toggleTheme(undefined, normalizeTheme(value)) }
  function setAccentTheme(value: string): void { accentTheme = normalizeAccentTheme(value) }

  function openMessageWithUser(user: MessageTargetUser): void {
    if (!auth.isLoggedIn) { showLogin = true; return }
    showFollowDialog = false; messageTargetUser = user; router.handleNav('messages', undefined, isMobile)
  }

  const toggleTheme = createThemeTransition({ getTheme: () => theme, setTheme: (value) => { theme = value; setStorage('zheting-theme', normalizeTheme(value)); notifySettingChanged('theme') }, tick })

  const defaultPage = settingValueForLayout(SETTING_DEFINITIONS.default_page, getSetting('default_page'), isMobileRuntime())
  router.handleNav(defaultPage)
</script>

<WallpaperLayer />

<WindowTitleBar preview={previewWindowControls} />

<main class="app-shell" inert={isMobile && (showSheet || showQueuePanel || showLogin || showFollowDialog)} use:desktopFeedback class:has-wallpaper={wallpaper.active} data-theme={theme}>
  <a href="#main-content" class="skip-link">跳到主要内容</a>
  <Sidebar
    activeView={router.activeView}
    bind:collapsed={sidebarCollapsed}
    {theme}
    inDrawer={isMobile}
    open={!isMobile || showMobileDrawer}
    notificationUnread={notificationUnread}
    refreshKey={router.refreshKey}
    onNavigate={(view: string, extra?: number | null) => { router.handleNav(view, extra, isMobile) }}
    onToggleTheme={toggleTheme}
    onOpenLogin={() => { showLogin = true }}
    onRequestClose={() => closeMobileDrawer()}
  />

  {#if isMobile && showMobileDrawer}
    <button class="mobile-sidebar-backdrop" type="button" aria-label="关闭导航菜单" onclick={() => closeMobileDrawer()}></button>
  {/if}

  <div class="main-area" inert={isMobile && showMobileDrawer}>
    {#if isMobile}
      {#await loadMobileApp() then module}
        <module.default
          activeView={router.activeView}
          onReady={notifyShellReady}
          {theme}
          onNavigate={router.handleNav}
          onOpenPlaylist={openPlaylistRef}
          onOpenAlbum={openAlbumRef}
          onOpenArtist={openArtistRef}
          onOpenLogin={() => showLogin = true}
          onSetTheme={setTheme}
          {accentTheme}
          onSetAccentTheme={setAccentTheme}
          onBack={() => { requestBack() }}
          onOpenMenu={openMobileDrawer}
          targetUser={messageTargetUser}
          unread={notificationUnread}
          onUnreadChange={(count: unknown) => { notificationUnread = count as number }}
        />
      {:catch}
        <div class="loading-state" role="alert" use:notifyShellReady>移动端界面加载失败，请重启应用</div>
      {/await}
    {:else}
      <DesktopPageHost
        {theme}
        {accentTheme}
        onOpenLogin={() => showLogin = true}
        onSetTheme={setTheme}
        onSetAccentTheme={setAccentTheme}
        targetUser={messageTargetUser}
        onUnreadChange={(count: number) => { notificationUnread = count }}
      />
    {/if}
  </div>

  {#if !isMobile || player.id || getStartupTrack(player)}
    <div class="player-bar-wrap" class:floating-dock={isMobile && mobileDock.config.layout === 'floating'} class:queue-open={showQueuePanel} class:sidebar-collapsed={sidebarCollapsed}>
      {#if isMobile}
        <MobileMiniPlayer controller={mobileSurface} onOpenSheet={openSheet} onToggleQueue={toggleQueue} {showQueuePanel} />
      {:else}
        <PlayerBar onOpenSheet={openSheet} onToggleQueue={toggleQueue} {showQueuePanel} />
      {/if}
    </div>
  {/if}
</main>

<PlayerSurface mobile={isMobile} show={showSheet} controller={mobileSurface} onClose={closeSheet}
  onOpenMobileArtist={openArtistFromMobileOverlay} onOpenArtist={router.goArtist}
  onOpenAlbum={router.goAlbum} onOpenPlaylist={router.goPlaylist} onToggleTheme={toggleTheme}
  showLocalQueue={showQueuePanel} toggleLocalQueue={toggleQueue} />
<LoginOverlay showLogin={showLogin} onClose={() => showLogin = false} />
<SearchOverlay show={searchPalette.open} onClose={() => searchPalette.close()}
  onOpenArtist={openArtistRef} onOpenAlbum={openAlbumRef} onOpenPlaylist={openPlaylistRef} />
<FollowDialog show={showFollowDialog} user={auth.user} onClose={() => showFollowDialog = false} onOpenMessage={openMessageWithUser} />
<QueuePanel show={showQueuePanel} onClose={closeQueue} onOpenArtist={isMobile ? openArtistFromMobileOverlay : router.goArtist} mobileVisible={isMobile} />
<Toast />
<PlayerHud />
