<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { sourceStatus } from '../stores/source-status.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { onMount, tick } from 'svelte'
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
  // 高亮块跟着选中项走：位置和高度都是量出来的，展开/收起/切页都会重算
  let navEl = $state<HTMLElement | null>(null)
  let pill = $state({ top: 0, height: 0, ready: false })

  function syncPill(): void {
    const el = navEl?.querySelector<HTMLElement>('.nav-item.active')
    if (!navEl || !el) { pill = { ...pill, ready: false }; return }
    const navRect = navEl.getBoundingClientRect()
    const rect = el.getBoundingClientRect()
    pill = { top: rect.top - navRect.top + navEl.scrollTop, height: rect.height, ready: true }
  }

  $effect(() => {
    activeView; collapsed; inDrawer
    void tick().then(syncPill)
    if (!navEl || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(syncPill)
    observer.observe(navEl)
    return () => observer.disconnect()
  })

  function nav(id: string): void {
    onNavigate?.(id)
    if (inDrawer) onRequestClose?.()
  }

  function toggleCollapsed(): void {
    collapsed = !collapsed
  }

  async function disconnectBili(): Promise<void> {
    const ok = await sourceStatus.disconnectBili()
    toast.show(ok ? '已断开 B 站账号' : '断开 B 站账号失败')
  }

  onMount(() => {
    void sourceStatus.refresh()
  })
</script>

<aside class="sidebar" class:collapsed={collapsed && !inDrawer} class:in-drawer={inDrawer} class:open={inDrawer && open} aria-hidden={inDrawer && !open} inert={inDrawer && !open}>
  <!-- 顶部品牌块（点击伸缩侧栏） -->
  {#if !inDrawer}
  <button class="sidebar-avatar-btn sidebar-avatar-btn--brand" type="button" onclick={toggleCollapsed} aria-label={collapsed ? '展开侧栏' : '收起侧栏'} title={collapsed ? '展开侧栏' : '收起侧栏'}>
    <img class="sidebar-brand-mark" src={appIcon} alt="" />
    {#if !collapsed}
      <span class="sidebar-avatar-name">哲听</span>
    {/if}
  </button>
  {:else}
  <!-- 抽屉模式下：头像+昵称+登录按钮 -->
  <div class="sidebar-avatar-btn">
    {#if auth.isLoggedIn && auth.user?.avatarUrl}
      <img class="sidebar-avatar" src={`${coverUrl(auth.user.avatarUrl, 96)}&_=${refreshKey}`} alt="" referrerpolicy="no-referrer" />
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
    <span class="nav-pill" class:ready={pill.ready} aria-hidden="true" style="--nav-pill-top:{pill.top}px; --nav-pill-height:{pill.height}px"></span>
    <div class="nav-group-label">资料库</div>

    <button class="nav-item" class:active={activeView === 'library'} aria-current={activeView === 'library' ? 'page' : undefined} title="资料库" onclick={() => nav('library')}>
      <span class="nav-icon">
        <Icon name="home" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">
        <span class="nav-title">资料库</span>
      </span>
    </button>

    <button class="nav-item" class:active={activeView === 'explore'} aria-current={activeView === 'explore' ? 'page' : undefined} title="发现" onclick={() => nav('explore')}>
      <span class="nav-icon">
        <Icon name="compass" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">发现</span>
    </button>

    <button class="nav-item" class:active={activeView === 'search'} aria-current={activeView === 'search' ? 'page' : undefined} title="搜索" onclick={() => nav('search')}>
      <span class="nav-icon">
        <Icon name="search" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">搜索</span>
    </button>

    <button class="nav-item" class:active={activeView === 'recent'} aria-current={activeView === 'recent' ? 'page' : undefined} title="最近播放" onclick={() => nav('recent')}>
      <span class="nav-icon">
        <Icon name="history" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">最近播放</span>
    </button>

    <button class="nav-item" class:active={activeView === 'localMusic'} aria-current={activeView === 'localMusic' ? 'page' : undefined} title="本地音乐" onclick={() => nav('localMusic')}>
      <span class="nav-icon">
        <Icon name="music" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">本地音乐</span>
    </button>

    <button class="nav-item" class:active={activeView === 'messages'} aria-current={activeView === 'messages' ? 'page' : undefined} title="通知" onclick={() => nav('messages')}>
      <span class="nav-icon">
        <Icon name="messages" size={22} strokeWidth={1.7}/>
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
        <Icon name={theme === 'dark' ? 'moon' : 'sun'} size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">切换主题</span>
    </button>

    <button class="nav-item" class:active={activeView === 'settings' || activeView.startsWith('settings-')} onclick={() => nav('settings')} title="设置">
      <span class="nav-icon">
        <Icon name="settings" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">设置</span>
    </button>

    <button class="nav-item" class:active={activeView === 'about'} onclick={() => nav('about')} title="关于">
      <span class="nav-icon">
        <Icon name="about" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">关于</span>
    </button>

    {#if auth.isLoggedIn}
    <button class="nav-item" onclick={() => showLogoutConfirm = true} title="退出登录">
      <span class="nav-icon" style="color:var(--accent);">
        <Icon name="logout" size={22} strokeWidth={1.7}/>
      </span>
      <span class="nav-label">退出登录</span>
    </button>
    {/if}

  </nav>

  <section class="sidebar-health" class:is-collapsed={collapsed && !inDrawer} aria-label="音源状态">
    <header class="sidebar-health__head">
      <span class="sidebar-health__title">音源状态</span>
      <small>{sourceStatus.lastSyncLabel}</small>
    </header>
    <div class="sidebar-health__rows">
      <div class="sidebar-health__row" title={`网易云 API${sourceStatus.neteaseLatency ? ` · ${sourceStatus.neteaseLatency}ms` : ''}`}>
        <span class="sidebar-health__dot" class:ok={sourceStatus.neteaseState === 'ok'} class:error={sourceStatus.neteaseState === 'error'} aria-hidden="true"></span>
        <span class="sidebar-health__name">网易云</span>
        <span class="sidebar-health__value">{sourceStatus.neteaseState === 'checking' ? '检测中…' : sourceStatus.neteaseState === 'ok' && sourceStatus.neteaseLatency != null ? `${sourceStatus.neteaseLatency}ms` : sourceStatus.neteaseState === 'error' ? '离线' : '—'}</span>
      </div>
      <div class="sidebar-health__row" title={sourceStatus.biliConnected ? 'B站音源 · 已连接' : 'B站音源 · 未连接'}>
        <span class="sidebar-health__dot" class:bili={sourceStatus.biliConnected} aria-hidden="true"></span>
        <span class="sidebar-health__name">B 站</span>
        {#if sourceStatus.biliConnected}
          <span class="sidebar-health__state is-connected">已连接</span>
          <button type="button" class="sidebar-health__action is-disconnect" disabled={sourceStatus.biliChecking} onclick={() => void disconnectBili()}>断开</button>
        {:else}
          <span class="sidebar-health__state">未连接</span>
          <button type="button" class="sidebar-health__action is-connect" onclick={() => onNavigate?.('settings-sources')}>连接</button>
        {/if}
      </div>
    </div>
  </section>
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

<style>
  .sidebar-health {
    flex: none;
    display: grid;
    gap: 8px;
    margin: 0 12px 12px;
    padding: 11px 12px 10px;
    border: 1px solid var(--border);
    border-radius: var(--radius-lg);
    background:
      linear-gradient(180deg, color-mix(in srgb, var(--text) 3%, transparent), transparent),
      color-mix(in srgb, var(--bg-surface) 42%, transparent);
    box-shadow: var(--card-highlight);
    color: var(--text-secondary);
    font-size: 11px;
  }
  .sidebar-health__head { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
  .sidebar-health__title { color: var(--text-secondary); font-size: 11px; font-weight: 500; letter-spacing: 0.04em; }
  .sidebar-health__head small { color: var(--text-tertiary); font-size: 10px; line-height: 1.2; white-space: nowrap; }
  .sidebar-health__rows { display: grid; gap: 2px; }
  .sidebar-health__row { display: flex; align-items: center; gap: 7px; min-width: 0; min-height: 28px; }
  .sidebar-health__dot {
    flex: none;
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--text-tertiary);
    box-shadow: 0 0 0 3px color-mix(in srgb, var(--text-tertiary) 14%, transparent);
  }
  .sidebar-health__dot.ok { --status-color: #34c98a; background: var(--status-color); box-shadow: 0 0 0 3px color-mix(in srgb, var(--status-color) 16%, transparent); }
  .sidebar-health__dot.error { --status-color: var(--danger); background: var(--status-color); box-shadow: 0 0 0 3px color-mix(in srgb, var(--status-color) 16%, transparent); }
  .sidebar-health__dot.bili { --status-color: #38a9f0; background: var(--status-color); box-shadow: 0 0 0 3px color-mix(in srgb, var(--status-color) 16%, transparent); }
  .sidebar-health__name { flex: 1; min-width: 0; overflow: hidden; color: var(--text); font-size: 12px; font-weight: 500; white-space: nowrap; text-overflow: ellipsis; }
  .sidebar-health__value { flex: none; color: var(--text-secondary); font-family: var(--font-mono); font-size: 10px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .sidebar-health__state { flex: none; color: var(--text-tertiary); font-size: 10px; white-space: nowrap; }
  .sidebar-health__state.is-connected { color: color-mix(in srgb, #38a9f0 72%, var(--text-secondary)); }
  .sidebar-health__action {
    flex: none;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-height: 24px;
    padding: 0 9px;
    border: 1px solid transparent;
    border-radius: 999px;
    background: transparent;
    color: var(--text-secondary);
    font: inherit;
    font-size: 10px;
    font-weight: 500;
    line-height: 1;
    white-space: nowrap;
    cursor: pointer;
    transition: background-color 140ms ease, border-color 140ms ease, color 140ms ease, scale 140ms ease;
  }
  .sidebar-health__action.is-connect { background: var(--accent-bg); color: var(--accent); }
  .sidebar-health__action.is-connect:hover { background: var(--accent-bg-hover); }
  .sidebar-health__action.is-disconnect { border-color: var(--border); }
  .sidebar-health__action.is-disconnect:hover { background: var(--bg-hover); color: var(--text); }
  .sidebar-health__action:active { scale: 0.96; }
  .sidebar-health__action:disabled { opacity: 0.55; cursor: default; }
  .sidebar-health__action:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .sidebar-health.is-collapsed { justify-items: center; gap: 0; margin: 0 10px 12px; padding: 10px 0; }
  .sidebar-health.is-collapsed .sidebar-health__head,
  .sidebar-health.is-collapsed .sidebar-health__name,
  .sidebar-health.is-collapsed .sidebar-health__value,
  .sidebar-health.is-collapsed .sidebar-health__state,
  .sidebar-health.is-collapsed .sidebar-health__action { display: none; }
  .sidebar-health.is-collapsed .sidebar-health__rows { gap: 12px; justify-items: center; }
  .sidebar-health.is-collapsed .sidebar-health__row { justify-content: center; min-height: 0; }
  .sidebar-health.is-collapsed .sidebar-health__dot { width: 8px; height: 8px; }
  @media (prefers-reduced-motion: reduce) {
    .sidebar-health__action { transition: none; }
  }
</style>
