<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { tick } from 'svelte'
  import ConfirmDialog from './ConfirmDialog.svelte'
  import Icon from './ui/Icon.svelte'
  import appIcon from '../../../src-tauri/icons/icon.png'

  let {
    activeView = 'home',
    collapsed = $bindable(false),
    theme = 'dark',
    notificationUnread = 0,
    refreshKey = 0,
    inDrawer = false,
    open = true,
    onNavigate,
    onToggleTheme,
    onOpenLogin,
    onRequestClose,
  }: {
    activeView?: string
    collapsed?: boolean
    theme?: string
    notificationUnread?: number
    refreshKey?: number
    inDrawer?: boolean
    open?: boolean
    onNavigate?: (id: string) => void
    onToggleTheme?: (event?: MouseEvent) => void
    onOpenLogin?: () => void
    onRequestClose?: () => void
  } = $props()

  let showLogoutConfirm = $state(false)
  // 高亮块跟着选中项走：用布局偏移而非视觉矩形，避开按钮按压缩放导致的尺寸误差
  let navEl = $state<HTMLElement | null>(null)
  let pill = $state({ top: 0, scale: 1, ready: false })
  const PILL_BASE_HEIGHT = 44

  function syncPill(): void {
    const el = navEl?.querySelector<HTMLElement>('.nav-item.active')
    if (!navEl || !el) {
      if (pill.ready) pill = { ...pill, ready: false }
      return
    }
    const top = el.offsetTop
    const scale = el.offsetHeight / PILL_BASE_HEIGHT
    if (pill.ready && pill.top === top && pill.scale === scale) return
    pill = { top, scale, ready: true }
  }

  $effect(() => {
    activeView
    collapsed
    inDrawer
    // tick 后 DOM 已带上新的 active 类，立即落位让高亮块与选中项同一帧起步
    void tick().then(syncPill)
    const node = navEl
    if (!node || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(() => { void tick().then(syncPill) })
    observer.observe(node)
    return () => observer.disconnect()
  })

  function nav(id: string): void {
    onNavigate?.(id)
    if (inDrawer) onRequestClose?.()
  }

  function toggleCollapsed(): void {
    collapsed = !collapsed
  }
</script>

<aside class="sidebar" class:collapsed={collapsed && !inDrawer} class:in-drawer={inDrawer} class:open={inDrawer && open} aria-hidden={inDrawer && !open} inert={inDrawer && !open}>
  <!-- 顶部品牌块（点击伸缩侧栏） -->
  {#if !inDrawer}
  <button class="sidebar-avatar-btn sidebar-avatar-btn--brand" type="button" onclick={toggleCollapsed} aria-label={collapsed ? '展开侧栏' : '收起侧栏'} title={collapsed ? '展开侧栏' : '收起侧栏'}>
    {#if auth.isLoggedIn && auth.user?.avatarUrl}
      <img class="sidebar-brand-mark sidebar-brand-mark--avatar" src={`${coverUrl(auth.user.avatarUrl, 96)}&_=${refreshKey}`} alt="" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <img class="sidebar-brand-mark" src={appIcon} alt="" decoding="async" />
    {/if}
    {#if !collapsed}
      <span class="sidebar-avatar-name">哲听</span>
    {/if}
  </button>
  {:else}
  <!-- 抽屉模式下：头像+昵称+登录按钮 -->
  <div class="sidebar-avatar-btn">
    {#if auth.isLoggedIn && auth.user?.avatarUrl}
      <img class="sidebar-avatar" src={`${coverUrl(auth.user.avatarUrl, 96)}&_=${refreshKey}`} alt="" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <div class="sidebar-avatar sidebar-avatar--placeholder">
        <Icon name="user" size={28} strokeWidth={1.6} />
      </div>
    {/if}
    <div class="sidebar-avatar-meta">
      <span class="sidebar-avatar-name">{auth.isLoggedIn ? auth.user?.nickname : '未登录'}</span>
      {#if !auth.isLoggedIn}
        <button class="sidebar-login-link" onclick={() => { onRequestClose?.(); onOpenLogin?.() }}>点击登录</button>
      {/if}
    </div>
  </div>
  {/if}

  <nav class="sidebar-nav" bind:this={navEl}>
    <span class="nav-pill" class:ready={pill.ready} aria-hidden="true" style="--nav-pill-top:{pill.top}px; --nav-pill-scale:{pill.scale}"></span>
    <div class="nav-group-label">资料库</div>

    <button class="nav-item" class:active={activeView === 'library'} aria-current={activeView === 'library' ? 'page' : undefined} title="资料库" onclick={() => nav('library')}>
      <span class="nav-icon">
        <Icon name="home" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">
        <span class="nav-title">资料库</span>
      </span>
    </button>

    <button class="nav-item" class:active={activeView === 'explore'} aria-current={activeView === 'explore' ? 'page' : undefined} title="发现" onclick={() => nav('explore')}>
      <span class="nav-icon">
        <Icon name="compass" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">发现</span>
    </button>

    <button class="nav-item" class:active={activeView === 'search'} aria-current={activeView === 'search' ? 'page' : undefined} title="搜索" onclick={() => nav('search')}>
      <span class="nav-icon">
        <Icon name="search" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">搜索</span>
    </button>

    <button class="nav-item" class:active={activeView === 'recent'} aria-current={activeView === 'recent' ? 'page' : undefined} title="最近播放" onclick={() => nav('recent')}>
      <span class="nav-icon">
        <Icon name="history" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">最近播放</span>
    </button>

    <button class="nav-item" class:active={activeView === 'localMusic'} aria-current={activeView === 'localMusic' ? 'page' : undefined} title="本地音乐" onclick={() => nav('localMusic')}>
      <span class="nav-icon">
        <Icon name="music" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">本地音乐</span>
    </button>

    <button class="nav-item" class:active={activeView === 'messages'} aria-current={activeView === 'messages' ? 'page' : undefined} title="通知" onclick={() => nav('messages')}>
      <span class="nav-icon">
        <Icon name="messages" size={22} strokeWidth={1.9}/>
        {#if notificationUnread > 0}<span class="nav-badge" aria-label={`${notificationUnread} 条未读通知`}>{notificationUnread > 99 ? '99+' : notificationUnread}</span>{/if}
      </span>
      <span class="nav-label">
        <span class="nav-title">通知</span>
        <span class="nav-subtitle">新歌与音乐分享</span>
      </span>
    </button>

    <div class="nav-group-label">设置</div>

    <button class="nav-item" onclick={(event) => onToggleTheme?.(event)} title="切换主题">
      <span class="nav-icon">
        <Icon name={theme === 'dark' ? 'moon' : 'sun'} size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">切换主题</span>
    </button>

    <button class="nav-item" class:active={activeView === 'settings' || activeView.startsWith('settings-')} onclick={() => nav('settings')} title="设置">
      <span class="nav-icon">
        <Icon name="settings" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">设置</span>
    </button>

    <button class="nav-item" class:active={activeView === 'about'} onclick={() => nav('about')} title="关于">
      <span class="nav-icon">
        <Icon name="about" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">关于</span>
    </button>

    {#if auth.isLoggedIn}
    <button class="nav-item" onclick={() => showLogoutConfirm = true} title="退出登录">
      <span class="nav-icon" style="color:var(--accent);">
        <Icon name="logout" size={22} strokeWidth={1.9}/>
      </span>
      <span class="nav-label">退出登录</span>
    </button>
    {/if}

  </nav>
</aside>

<ConfirmDialog
  show={showLogoutConfirm}
  title="退出登录"
  message="确定要退出当前账号吗？"
  confirmText="退出"
  cancelText="取消"
  danger
  onConfirm={() => { showLogoutConfirm = false; auth.logout() }}
  onCancel={() => showLogoutConfirm = false}
/>

