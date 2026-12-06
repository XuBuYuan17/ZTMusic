<script lang="ts">
  import { auth } from '../stores/auth.svelte.ts'
  import { mobileNavSheet } from '../app/mobile-nav-sheet.svelte.ts'
  import { playerSurfaceGesture } from '../player-motion/gesture.ts'
  import { coverUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let { activeView = '', unread = 0, theme = 'dark', onNavigate, onOpenLogin, onToggleTheme }: {
    activeView?: string
    unread?: number
    theme?: string
    onNavigate?: (view: string) => void
    onOpenLogin?: () => void
    onToggleTheme?: (event?: MouseEvent) => void
  } = $props()

  const ENTRIES = [
    { id: 'library', label: '资料库', icon: 'home' },
    { id: 'explore', label: '发现', icon: 'compass' },
    { id: 'search', label: '搜索', icon: 'search' },
    { id: 'recent', label: '最近播放', icon: 'history' },
    { id: 'localMusic', label: '本地音乐', icon: 'music' },
    { id: 'messages', label: '通知', icon: 'messages' },
  ]

  const controller = mobileNavSheet.controller
  let progress = $state(0)
  $effect(() => {
    progress = controller.sheetProgress.get()
    return controller.sheetProgress.on('change', () => { progress = controller.sheetProgress.get() })
  })
  const mounted = $derived(progress > 0.005)
  // 面板底边贴着底栏顶边出现，看起来是底栏整体往外长出来
  let dockTop = $state(0)
  let floatingDock = $state(false)
  $effect(() => {
    if (!mounted) return
    const dock = document.querySelector('.mobile-tab-bar')
    if (!dock) return
    dockTop = window.innerHeight - dock.getBoundingClientRect().top
    floatingDock = dock.classList.contains('floating')
    dock.classList.add('nav-open')
    return () => dock.classList.remove('nav-open')
  })

  function go(view: string): void {
    mobileNavSheet.close()
    onNavigate?.(view)
  }
</script>

{#if mounted}
  <button class="nav-card-backdrop" type="button" aria-label="关闭导航" style:opacity={progress} onclick={() => mobileNavSheet.close()}></button>
  <div class="nav-card-viewport" style:--nav-dock-top={`${dockTop}px`}>
    <div class="nav-card" class:surface-floating={floatingDock} style:--nav-p={progress} role="group" aria-label="快捷导航">
      <button class="m-sheet-handle" type="button" aria-label="收起导航" onclick={() => mobileNavSheet.close()} use:playerSurfaceGesture={{ controller, opening: false }}></button>
      <div class="nav-card__body">
        <button class="nav-account" type="button" onclick={() => (auth.isLoggedIn ? go('settings') : onOpenLogin?.())}>
          <span class="nav-account__avatar">
            {#if auth.user?.avatarUrl}
              <img src={coverUrl(auth.user.avatarUrl, 96)} alt="" referrerpolicy="no-referrer" />
            {:else}
              <Icon name="user" size={18} />
            {/if}
          </span>
          <span class="nav-account__text">
            <span class="nav-account__name">{auth.user?.nickname ?? '未登录'}</span>
            <span class="nav-account__meta">{auth.isLoggedIn ? '已连接网易云' : '点此登录网易云'}</span>
          </span>
          <Icon name="chevron-right" size={18} />
        </button>
        <div class="nav-card__grid">
          {#each ENTRIES as entry (entry.id)}
            <button class="nav-tile" class:active={activeView === entry.id} type="button" onclick={() => go(entry.id)}>
              <span class="nav-tile__icon">
                <Icon name={entry.icon} size={22} strokeWidth={1.7} />
                {#if entry.id === 'messages' && unread > 0}<span class="nav-tile__badge" aria-label={`${unread} 条未读通知`}>{unread > 99 ? '99+' : unread}</span>{/if}
              </span>
              <span class="nav-tile__label">{entry.label}</span>
            </button>
          {/each}
        </div>
        <div class="nav-card__rows">
          <button class="nav-row" type="button" onclick={(event) => onToggleTheme?.(event)}>
            <Icon name={theme === 'dark' ? 'moon' : 'sun'} size={20} strokeWidth={1.7} />
            <span class="nav-row__label">切换主题</span>
            <span class="nav-row__meta">{theme === 'dark' ? '深色' : '浅色'}</span>
          </button>
          <button class="nav-row" type="button" onclick={() => go('about')}>
            <Icon name="about" size={20} strokeWidth={1.7} />
            <span class="nav-row__label">关于</span>
            <Icon name="chevron-right" size={16} />
          </button>
        </div>
      </div>
    </div>
  </div>
{/if}

<style>
  .nav-card-backdrop {
    position: fixed;
    inset: 0;
    z-index: 400;
    padding: 0;
    border: 0;
    background: rgb(0 0 0 / .32);
  }

  /* 裁剪在底栏顶边之上：拖动时面板从底栏里长出来，而不是盖在底栏上 */
  .nav-card-viewport {
    position: fixed;
    inset: 0 0 var(--nav-dock-top, 0px);
    z-index: 401;
    overflow: hidden;
    pointer-events: none;
  }

  .nav-card {
    position: absolute;
    inset: auto 0 0;
    display: flex;
    flex-direction: column;
    max-height: 70dvh;
    padding-bottom: 8px;
    border-radius: var(--radius-xl) var(--radius-xl) 0 0;
    background: var(--bg);
    pointer-events: auto;
    transform: translateY(calc((1 - var(--nav-p)) * 100%));
  }

  .nav-card.surface-floating { background: var(--bg-surface); }

  /* 表面跟底栏保持一致（经典底栏 84% bg + 毛玻璃，悬浮底栏 94% surface），拉开时看起来是同一块 */
  @supports ((backdrop-filter: blur(18px)) or (-webkit-backdrop-filter: blur(18px))) {
    .nav-card {
      background: color-mix(in srgb, var(--bg) 84%, transparent);
      backdrop-filter: blur(18px);
      -webkit-backdrop-filter: blur(18px);
    }
    .nav-card.surface-floating { background: color-mix(in srgb, var(--bg-surface) 94%, transparent); }
  }

  .nav-card__body {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 0 max(16px, env(safe-area-inset-left)) 8px;
    overflow-y: auto;
  }

  .nav-account {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    padding: 10px 12px;
    border: 0;
    border-radius: var(--radius-lg);
    background: var(--bg-elevated);
    color: var(--text);
    text-align: start;
    transition: scale 150ms var(--ease-out);
  }

  .nav-account:active { scale: .985; }

  .nav-account__avatar {
    display: grid;
    place-items: center;
    flex: none;
    width: 40px;
    height: 40px;
    overflow: hidden;
    border-radius: 50%;
    background: var(--bg-surface);
    color: var(--accent);
  }

  .nav-account__avatar :global(img) { width: 100%; height: 100%; object-fit: cover; }

  .nav-account__text { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1; }
  .nav-account__name { overflow: hidden; font-size: 15px; font-weight: 500; white-space: nowrap; text-overflow: ellipsis; }
  .nav-account__meta { font-size: 12px; color: var(--text-secondary); }

  .nav-card__grid {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 8px;
  }

  .nav-tile {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    padding: 12px 4px;
    border: 0;
    border-radius: var(--radius-lg);
    background: var(--bg-elevated);
    color: var(--text-secondary);
    font-size: 12px;
    transition: scale 150ms var(--ease-out), color 150ms var(--ease-out);
  }

  .nav-tile:active { scale: .96; }
  .nav-tile.active { color: var(--md-primary); background: var(--md-primary-container); }
  .nav-tile__icon { position: relative; display: grid; place-items: center; }
  .nav-tile__badge {
    position: absolute;
    top: -4px;
    inset-inline-start: 100%;
    min-width: 16px;
    padding: 0 4px;
    border-radius: 999px;
    background: var(--accent);
    color: #fff;
    font-size: 10px;
    font-weight: 500;
    line-height: 16px;
    text-align: center;
  }
  .nav-tile__label { font-weight: 500; }

  .nav-card__rows { display: flex; flex-direction: column; gap: 2px; }
  .nav-row {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    padding: 10px 12px;
    border: 0;
    border-radius: var(--radius-md);
    background: transparent;
    color: var(--text);
    font-size: 14px;
    text-align: start;
    transition: background-color 150ms var(--ease-out);
  }

  .nav-row:active { background: var(--bg-elevated); }
  .nav-row__label { flex: 1; min-width: 0; font-weight: 500; }
  .nav-row__meta { font-size: 12px; color: var(--text-secondary); }

  @media (prefers-reduced-motion: reduce) { .nav-account, .nav-tile, .nav-row { transition: none; } }
</style>
