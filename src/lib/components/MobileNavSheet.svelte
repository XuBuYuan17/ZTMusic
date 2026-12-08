<script lang="ts">
  import { onDestroy } from 'svelte'
  import { auth } from '../stores/auth.svelte.ts'
  import { mobileDock } from '../stores/mobile-dock.svelte.ts'
  import { buildExpandedDockItems } from '../settings/mobile-dock.ts'
  import { mobileNavSheet } from '../app/mobile-nav-sheet.svelte.ts'
  import { dialogFocus } from '../app/desktop-motion.ts'
  import { playerSurfaceGesture } from '../player-motion/gesture.ts'
  import { renderNavMorph } from '../player-motion/nav-renderer.ts'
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

  const controller = mobileNavSheet.controller
  let phase = $state(controller.phase)
  let contentFits = $state(false)
  let pending: (() => void) | undefined
  const unsubscribe = controller.subscribe(state => {
    phase = state.phase
    if (phase === 'closed' && pending) { const run = pending; pending = undefined; queueMicrotask(run) }
  })
  onDestroy(() => { pending = undefined; unsubscribe() })
  const entries = $derived([...buildExpandedDockItems(mobileDock.config), { id: 'messages', label: '通知', icon: 'messages' }])
  function close() { mobileNavSheet.close() }
  function navigate(view: string) { pending = () => onNavigate?.(view); close() }
  function account() {
    if (auth.isLoggedIn) navigate('settings')
    else { pending = () => onOpenLogin?.(); close() }
  }
  function mount(node: HTMLElement) { return renderNavMorph(node, controller) }
  function observeBody(node: HTMLElement) {
    const update = () => { contentFits = node.scrollHeight <= node.clientHeight + 1 }
    const observer = new ResizeObserver(update)
    observer.observe(node)
    node.querySelectorAll('.nav-grid, .nav-utilities').forEach(child => observer.observe(child))
    update()
    return { destroy() { observer.disconnect() } }
  }
</script>

{#if phase !== 'closed'}
  <div class="nav-morph" class:nav-content-fits={contentFits} role="dialog" aria-modal="true" aria-label="快捷导航" tabindex="-1" use:mount use:dialogFocus={close}>
    <button class="nav-card-backdrop" type="button" tabindex="-1" aria-label="关闭导航" onclick={close}></button>
    <div class="nav-morph-surface">
      <section class="nav-card">
        <button class="nav-handle" type="button" aria-label="收起导航" onclick={close} use:playerSurfaceGesture={{ controller, opening: false }}><span></span></button>
        <div class="nav-card__body" inert={phase !== 'open' && !(phase === 'dragging' && controller.target === 1)} use:observeBody>
          <header class="nav-header" use:playerSurfaceGesture={{ controller, blocked: () => phase !== 'open' }}><h2>导航</h2><button class="nav-dismiss" type="button" aria-label="关闭导航" onclick={close}><Icon name="chevron-down" size={22} /></button></header>
          <button class="nav-account" type="button" onclick={account} use:playerSurfaceGesture={{ controller, blocked: () => phase !== 'open' }}>
            <span class="nav-account__avatar">
              {#if auth.user?.avatarUrl}<img src={coverUrl(auth.user.avatarUrl, 96)} alt="" referrerpolicy="no-referrer" />{:else}<Icon name="user" size={22} />{/if}
            </span>
            <span class="nav-account__text">
              <strong>{auth.user?.nickname ?? '未登录'}</strong>
              <small>{auth.isLoggedIn ? '网易云 · 已连接' : '点此登录网易云'}</small>
            </span>
            <Icon name="chevron-right" size={18} />
          </button>
          <div class="nav-section">
            <h3>音乐与导航</h3>
            <div class="nav-grid">
              {#each entries as entry (entry.id)}
                <button class="nav-entry" class:active={activeView === entry.id} data-nav-view={entry.id} aria-current={activeView === entry.id ? 'page' : undefined} type="button" onclick={() => navigate(entry.id)} use:playerSurfaceGesture={{ controller, blocked: () => phase !== 'open' || !contentFits }}>
                  <span class="nav-entry__icon"><Icon name={entry.icon} size={24} strokeWidth={1.8} /></span>
                  <span class="nav-entry__label">{entry.label}</span>
                  {#if entry.id === 'messages' && unread > 0}<span class="nav-unread" aria-label={`${unread} 条未读通知`}>{unread > 99 ? '99+' : unread}</span>{/if}
                </button>
              {/each}
            </div>
          </div>
          <div class="nav-section nav-utilities">
            <button class="nav-row" type="button" onclick={(event) => onToggleTheme?.(event)} use:playerSurfaceGesture={{ controller, blocked: () => phase !== 'open' || !contentFits }}>
              <Icon name={theme === 'dark' ? 'moon' : 'sun'} size={21} strokeWidth={1.7} /><span>外观</span><small>{theme === 'dark' ? '深色' : '浅色'}</small>
            </button>
            <button class="nav-row" type="button" onclick={() => navigate('about')} use:playerSurfaceGesture={{ controller, blocked: () => phase !== 'open' || !contentFits }}>
              <Icon name="about" size={21} strokeWidth={1.7} /><span>关于哲听</span><Icon name="chevron-right" size={16} />
            </button>
          </div>
        </div>
      </section>
      <div class="nav-flights" aria-hidden="true"></div>
    </div>
  </div>
{/if}

<style>
  .nav-morph { position: fixed; inset: 0; z-index: 401; pointer-events: none; visibility: hidden; }
  .nav-morph:global(.nav-ready) { visibility: visible; }
  .nav-card-backdrop { position: absolute; inset: 0; border: 0; padding: 0; background: rgb(0 0 0 / .36); opacity: 0; pointer-events: auto; }
  .nav-morph-surface { position: absolute; inset: 0; background: var(--bg); pointer-events: none; }
  .nav-morph:global(.surface-floating) .nav-morph-surface { background: var(--bg-surface); }
  .nav-card {
    position: absolute; inset: max(12dvh, calc(env(safe-area-inset-top) + 12px)) max(0px, calc((100vw - 560px) / 2)) 0;
    display: flex; flex-direction: column; border-radius: var(--radius-xl) var(--radius-xl) 0 0; pointer-events: none;
  }
  .nav-morph:global(.surface-floating) .nav-card { inset: max(12dvh, calc(env(safe-area-inset-top) + 12px)) max(10px, calc((100vw - 560px) / 2), env(safe-area-inset-right)) max(8px, env(safe-area-inset-bottom)) max(10px, calc((100vw - 560px) / 2), env(safe-area-inset-left)); border-radius: var(--radius-xl); }
  .nav-card__body:not([inert]) { pointer-events: auto; }
  .nav-handle { display: grid; place-items: center; height: 36px; flex: none; border: 0; background: transparent; pointer-events: auto; opacity: var(--nav-body-opacity, 0); }
  .nav-handle span { width: 42px; height: 4px; border-radius: 999px; background: var(--text-secondary); opacity: .48; }
  .nav-card__body { flex: 1; min-height: 0; overflow-y: auto; overscroll-behavior: contain; padding: 0 max(20px, env(safe-area-inset-right)) max(24px, env(safe-area-inset-bottom)) max(20px, env(safe-area-inset-left)); opacity: var(--nav-body-opacity, 0); }
  .nav-header { display: flex; align-items: center; justify-content: space-between; margin-bottom: 14px; }
  .nav-header h2 { font-size: 25px; line-height: 1.2; font-weight: 700; margin: 0; letter-spacing: -.03em; }
  .nav-dismiss { width: 44px; height: 44px; display: grid; place-items: center; border: 0; border-radius: 50%; background: var(--bg-elevated); color: var(--text-secondary); }
  .nav-account, .nav-entry, .nav-row { border: 0; background: transparent; color: var(--text); text-align: start; min-height: 44px; }
  .nav-account { display: flex; align-items: center; gap: 12px; width: 100%; padding: 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated); }
  .nav-account__avatar { display: grid; place-items: center; flex: none; width: 46px; height: 46px; border-radius: 50%; overflow: hidden; background: var(--bg-elevated); color: var(--accent); }
  .nav-account__avatar img { width: 100%; height: 100%; object-fit: cover; }
  .nav-account__text { display: grid; gap: 4px; min-width: 0; flex: 1; }
  .nav-account__text strong { font-size: 15px; font-weight: 700; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .nav-account__text small, .nav-row small { font-size: 12px; color: var(--text-secondary); }
  .nav-section { padding: 22px 0 0; }
  .nav-section h3 { color: var(--text-secondary); font-size: 12px; font-weight: 700; margin: 0 0 10px; }
  .nav-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
  .nav-entry { display: flex; align-items: center; gap: 10px; padding: 9px 12px; min-width: 0; min-height: 58px; border: 1px solid var(--border); border-radius: var(--radius-md); background: color-mix(in srgb, var(--bg-elevated) 60%, transparent); font-size: 14px; font-weight: 500; }
  .nav-entry.active { color: var(--accent); border-color: color-mix(in srgb, var(--accent) 34%, var(--border)); background: color-mix(in srgb, var(--accent) 9%, var(--bg-elevated)); }
  .nav-entry__icon { display: grid; place-items: center; width: 28px; height: 28px; flex: none; }
  .nav-entry__label { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .nav-unread { margin-left: auto; font-size: 10px; color: var(--accent); font-weight: 700; }
  .nav-utilities { display: grid; gap: 2px; padding-top: 18px; }
  .nav-row { display: flex; gap: 12px; align-items: center; width: 100%; min-height: 48px; padding: 10px 12px; border-radius: var(--radius-sm); font-size: 14px; }
  .nav-row span { flex: 1; }
  :is(.nav-entry, .nav-row, .nav-dismiss):is(:active, :focus-visible) { background: var(--bg-hover); }
  :global(html.mobile-runtime) .nav-morph :is(.nav-handle, .nav-header, .nav-account) { touch-action: none; }
  :global(html.mobile-runtime) .nav-morph.nav-content-fits :is(.nav-entry, .nav-row) { touch-action: none; }
  .nav-flights { position: absolute; inset: 0; pointer-events: none; }
  @media (max-height: 560px) { .nav-card__body { padding-inline: 16px; } .nav-section { padding-block: 10px; } .nav-account { padding-block: 6px 12px; } }
</style>
