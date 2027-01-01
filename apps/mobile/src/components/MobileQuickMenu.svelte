<script lang="ts">
  import { fade, scale } from 'svelte/transition'
  import { auth } from '../../../../src/lib/stores/auth.svelte.ts'
  import { mobileDock } from '../../../../src/lib/stores/mobile-dock.svelte.ts'
  import { buildExpandedDockItems } from '../../../../src/lib/settings/mobile-dock.ts'
  import { dialogFocus } from '../../../../src/lib/app/desktop-motion.ts'
  import { coverUrl } from '../../../../src/lib/utils/image.ts'
  import Icon from '../../../../src/lib/components/ui/Icon.svelte'

  let {
    open = false,
    activeView = '',
    theme = 'dark',
    unread = 0,
    onClose,
    onNavigate,
    onOpenLogin,
    onToggleTheme,
  }: {
    open?: boolean
    activeView?: string
    theme?: string
    unread?: number
    onClose?: () => void
    onNavigate?: (view: string) => void
    onOpenLogin?: () => void
    onToggleTheme?: () => void
  } = $props()

  interface QuickEntry {
    id: string
    label: string
    icon: string
  }

  const pinned = $derived(new Set<string>(mobileDock.config.tabs))
  const entries = $derived<QuickEntry[]>([
    ...buildExpandedDockItems(mobileDock.config).filter(item => !pinned.has(item.id)),
    { id: 'messages', label: '通知', icon: 'messages' },
    { id: 'cloud', label: '云盘', icon: 'cloud' },
    { id: 'liked', label: '喜欢', icon: 'liked' },
    { id: 'dailyHistory', label: '日推', icon: 'clock' },
    { id: 'listeningStats', label: '统计', icon: 'library-music' },
    { id: 'about', label: '关于', icon: 'about' },
  ])

  function navigate(view: string): void {
    onNavigate?.(view)
    onClose?.()
  }

  function account(): void {
    if (auth.isLoggedIn) { navigate('settings'); return }
    onClose?.()
    onOpenLogin?.()
  }
</script>

{#if open}
  <div class="qmenu" role="presentation" use:dialogFocus={() => onClose?.()}>
    <button class="qmenu-backdrop" type="button" aria-label="关闭快捷菜单" tabindex="-1" onclick={() => onClose?.()} in:fade={{ duration: 140 }} out:fade={{ duration: 120 }}></button>
    <div class="qmenu-panel" role="dialog" aria-modal="true" aria-label="快捷菜单" in:scale={{ duration: 190, start: .96 }} out:fade={{ duration: 120 }}>
      <header class="qmenu-head">
        <span class="qmenu-title">快捷菜单</span>
        <button class="qmenu-close" type="button" aria-label="关闭快捷菜单" onclick={() => onClose?.()}><Icon name="close" size={16} /></button>
      </header>

      <button class="qmenu-account" type="button" onclick={account}>
        <span class="qmenu-avatar">
          {#if auth.user?.avatarUrl}<img src={coverUrl(auth.user.avatarUrl, 96)} alt="" referrerpolicy="no-referrer" decoding="async" />{:else}<Icon name="user" size={22} />{/if}
        </span>
        <span class="qmenu-account__copy">
          <strong>{auth.user?.nickname ?? '未登录'}</strong>
          <small>{auth.isLoggedIn ? '网易云 · 已连接' : '点此登录网易云'}</small>
        </span>
      </button>

      <div class="qmenu-actions">
        <button class="qmenu-action" type="button" onclick={() => onToggleTheme?.()}>
          <span class="qmenu-action__icon"><Icon name={theme === 'dark' ? 'sun' : 'moon'} size={19} /></span>
          <span class="qmenu-action__copy"><strong>明暗切换</strong><small>{theme === 'dark' ? '当前：深色' : '当前：浅色'}</small></span>
        </button>
        <button class="qmenu-action" type="button" onclick={() => navigate('settings')}>
          <span class="qmenu-action__icon"><Icon name="settings" size={19} /></span>
          <span class="qmenu-action__copy"><strong>设置</strong><small>播放与界面</small></span>
        </button>
      </div>

      <h2 class="qmenu-section-title">更多页面</h2>
      <div class="qmenu-grid">
        {#each entries as entry (entry.id)}
          <button class="qmenu-entry" class:active={activeView === entry.id} type="button" aria-current={activeView === entry.id ? 'page' : undefined} onclick={() => navigate(entry.id)}>
            <span class="qmenu-entry__icon"><Icon name={entry.icon} size={20} strokeWidth={1.8} /></span>
            <span class="qmenu-entry__label">{entry.label}</span>
            {#if entry.id === 'messages' && unread > 0}<span class="qmenu-badge" aria-label={`${unread} 条未读通知`}>{unread > 99 ? '99+' : unread}</span>{/if}
          </button>
        {/each}
      </div>
    </div>
  </div>
{/if}

<style>
  .qmenu { position: fixed; inset: 0; z-index: 420; }
  .qmenu-backdrop { position: absolute; inset: 0; border: 0; padding: 0; background: rgb(0 0 0 / .3); }
  .qmenu-panel {
    position: absolute; top: calc(env(safe-area-inset-top) + 64px); left: 0; right: 0;
    width: min(calc(100vw - 24px), 420px); max-height: calc(var(--mobile-viewport-height, 100vh) - 96px); margin-inline: auto;
    overflow-y: auto; overscroll-behavior: contain; padding: 14px;
    border: 1px solid var(--border); border-radius: var(--radius-xl);
    background: var(--bg-surface);
    box-shadow: 0 18px 50px rgb(0 0 0 / .22);
  }
  .qmenu-head { display: flex; align-items: center; justify-content: space-between; padding: 0 2px 10px; }
  .qmenu-title { font-size: 17px; font-weight: 700; letter-spacing: -.01em; }
  .qmenu-close { position: relative; display: grid; place-items: center; width: 34px; height: 34px; border: 0; border-radius: 999px; background: var(--bg-elevated); color: var(--text-secondary); }
  .qmenu-close::before { content: ''; position: absolute; inset: -5px; }
  .qmenu-account { display: flex; align-items: center; gap: 12px; width: 100%; padding: 12px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated); color: var(--text); text-align: start; }
  .qmenu-avatar { display: grid; place-items: center; flex: none; width: 44px; height: 44px; overflow: hidden; border-radius: 50%; background: var(--bg-hover); color: var(--accent); }
  .qmenu-avatar img { width: 100%; height: 100%; object-fit: cover; }
  .qmenu-account__copy { display: grid; gap: 3px; min-width: 0; flex: 1; }
  .qmenu-account__copy strong { overflow: hidden; font-size: 15px; font-weight: 700; white-space: nowrap; text-overflow: ellipsis; }
  .qmenu-account__copy small { font-size: 12px; color: var(--text-secondary); }
  .qmenu-actions { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; margin-top: 10px; }
  .qmenu-action { display: flex; align-items: center; gap: 10px; min-width: 0; padding: 10px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-elevated); color: var(--text); text-align: start; }
  .qmenu-action__icon { display: grid; place-items: center; flex: none; width: 34px; height: 34px; border-radius: var(--radius-sm); background: var(--accent-bg); color: var(--accent); }
  .qmenu-action__copy { display: grid; gap: 2px; min-width: 0; }
  .qmenu-action__copy strong { font-size: 13px; font-weight: 700; }
  .qmenu-action__copy small { overflow: hidden; font-size: 11px; color: var(--text-secondary); white-space: nowrap; text-overflow: ellipsis; }
  .qmenu-section-title { margin: 14px 2px 8px; color: var(--text-secondary); font-size: 12px; font-weight: 700; }
  .qmenu-grid { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 4px; }
  .qmenu-entry { position: relative; display: grid; justify-items: center; gap: 5px; min-width: 0; padding: 8px 2px; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text); }
  .qmenu-entry.active { color: var(--accent); }
  .qmenu-entry__icon { display: grid; place-items: center; width: 38px; height: 38px; border-radius: var(--radius-md); background: var(--bg-elevated); color: inherit; }
  .qmenu-entry__label { max-width: 100%; overflow: hidden; font-size: 11.5px; font-weight: 500; line-height: 1.2; white-space: nowrap; text-overflow: ellipsis; }
  .qmenu-badge { position: absolute; top: 4px; left: calc(50% + 10px); min-width: 17px; height: 17px; padding: 0 4px; display: grid; place-items: center; border-radius: 999px; background: var(--accent); color: #fff; font-size: 10px; font-weight: 700; line-height: 1; }
  .qmenu-close:active, .qmenu-account:active, .qmenu-action:active, .qmenu-entry:active { transform: scale(.97); }
  @media (prefers-reduced-motion: reduce) { .qmenu-close, .qmenu-account, .qmenu-action, .qmenu-entry { transform: none !important; } }
</style>
