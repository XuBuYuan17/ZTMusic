<script module lang="ts">
  import type { SongId } from '../types/music.ts'
  import type { CompactTrackInput } from '../player/queue.ts'
  import { musicService } from '../music/service.ts'
  import { player } from '../stores/player.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'

  export function playlistPortal(node: HTMLElement) { document.body.append(node); return { destroy() { node.remove() } } }

  export interface PlaylistAction { label: string; icon: string; onSelect: () => void; danger?: boolean; disabled?: boolean; group?: string }

  function validId(id: unknown): id is SongId { return (typeof id === 'string' && id.trim().length > 0) || (typeof id === 'number' && Number.isFinite(id)) }

  export async function queuePlaylist(id: unknown, action: 'play' | 'append' | 'next', supplied?: CompactTrackInput[]): Promise<void> {
    if (!validId(id)) { toast.error('无法识别歌单'); return }
    try {
      const tracks = supplied ?? ((await musicService.getPlaylist(id))?.tracks as CompactTrackInput[] | undefined)
      if (!tracks?.length) { toast.info('歌单暂无可播放歌曲'); return }
      if (action === 'play') player.playQueue(tracks, 0)
      else {
        if (action === 'next') player.playNext(tracks)
        else player.addToQueue(tracks)
        toast.success(action === 'next' ? `已插播 ${tracks.length} 首歌曲` : `已加入队列 · ${tracks.length} 首歌曲`)
      }
    } catch (error) { toast.error(error instanceof Error ? error.message : '读取歌单失败') }
  }

  export async function sharePlaylist(id: unknown, title: string, type = '歌单'): Promise<void> {
    if (!validId(id)) { toast.error('无法识别歌单'); return }
    const url = `https://music.163.com/${type === '专辑' ? 'album' : 'playlist'}?id=${encodeURIComponent(String(id))}`
    try {
      if (typeof navigator.share === 'function') await navigator.share({ title, url })
      else if (navigator.clipboard?.writeText) { await navigator.clipboard.writeText(url); toast.success('链接已复制') }
      else toast.error('当前环境无法分享链接')
    } catch (error) { if ((error as { name?: string })?.name !== 'AbortError') toast.error('分享失败，请重试') }
  }
</script>

<script lang="ts">
  import type { Snippet } from 'svelte'
  import Icon from './ui/Icon.svelte'
  import MobileSheet from './ui/MobileSheet.svelte'
  import ActionRow from './ui/ActionRow.svelte'
  import { coverUrl } from '../utils/image.ts'
  import { menuPosition } from '../app/lyric-menu.ts'

  let { title, subtitle = '', cover = '', coverIsBundled = false, actions, onPlay, onClose, onDismiss, onClosed, show = true, label = '歌单管理', bottomOnDesktop = false, nested }: {
    show?: boolean; title: string; subtitle?: string; cover?: string; coverIsBundled?: boolean; actions: PlaylistAction[]; onPlay?: () => void; onClose: () => void; onDismiss?: () => void; onClosed?: () => void; label?: string; bottomOnDesktop?: boolean; nested?: Snippet
  } = $props()
  let coverFailed = $state(false)
  let presented = $state(false)
  let triggerEl: HTMLElement | null = null
  $effect(() => { cover; coverFailed = false })
  $effect(() => {
    if (!show) return
    const active = document.activeElement
    triggerEl = active instanceof HTMLElement && active !== document.body ? active : null
  })
  $effect(() => {
    if (!show) { presented = false; return }
    let active = true
    queueMicrotask(() => { if (active) presented = true })
    return () => { active = false }
  })
  function groupedActions(items: PlaylistAction[]): PlaylistAction[][] {
    const groups: PlaylistAction[][] = []
    let lastKey = ''
    for (const action of items) {
      const key = action.group ?? (action.danger ? 'danger' : 'default')
      const current = groups[groups.length - 1]
      if (!current || key !== lastKey) { groups.push([action]); lastKey = key }
      else current.push(action)
    }
    return groups
  }
  const actionGroups = $derived(groupedActions(actions))
  function positionPanel(node: HTMLElement) {
    if (!bottomOnDesktop || document.documentElement.classList.contains('mobile-runtime')) return
    const close = () => (onDismiss ?? onClose)()
    if (triggerEl?.isConnected) {
      return menuPosition(node, { kind: 'anchor', anchor: triggerEl, width: 320, maxHeight: 560, close })
    }
    return menuPosition(node, { kind: 'point', x: Math.max(12, (window.innerWidth - 320) / 2), y: 120, width: 320, maxHeight: 560, close })
  }
  let closed = false
  $effect(() => { if (show) closed = false })
  function finishClose(event: Event) {
    if (closed) return
    closed = true
    const node = event.currentTarget as HTMLElement
    // 整个退场组移除后，焦点隔离才会解除。
    const afterRemoval = () => {
      if (show) return
      if (node.isConnected) requestAnimationFrame(afterRemoval)
      else onClosed?.()
    }
    requestAnimationFrame(afterRemoval)
  }
</script>

{#if presented}
  <MobileSheet
    title={label}
    closeLabel={`关闭${label}`}
    panelClass={`mobile-choice-sheet library-options-sheet playlist-action-sheet${bottomOnDesktop ? ' sheet-bottom-desktop' : ''}`}
    backdropClass="mobile-choice-backdrop playlist-action-backdrop"
    onClose={onClose}
    onDismiss={onDismiss}
    onOutroEnd={finishClose}
    panelAction={positionPanel}>
    {#snippet header()}
      <header class="library-options-header">
        <button class="library-options-cover" type="button" aria-label={`播放歌单 ${title}`} onclick={onPlay} disabled={!onPlay}>
          {#if cover && !coverFailed}<img src={coverIsBundled ? cover : coverUrl(cover, 240)} alt="" referrerpolicy="no-referrer" onerror={() => coverFailed = true} decoding="async" />{:else}<Icon name="music" size={28} />{/if}
          {#if onPlay}<span class="playlist-sheet-play"><Icon name="play" size={28} /></span>{/if}
        </button>
        <div class="library-options-meta">
          <h2>{title}</h2>
          {#if subtitle}<p class="library-options-subtitle">{subtitle}</p>{/if}
        </div>
        <button class="mobile-choice-done" type="button" aria-label={`关闭${label}`} onclick={onClose}><Icon name="close" size={20} /></button>
      </header>
    {/snippet}
    <div class="mobile-choice-body">
      {#each actionGroups as group, index (index)}
        <div class="playlist-action-group">
          {#each group as action}
            <ActionRow class={`mobile-choice-option library-option ${action.danger ? 'library-option--danger' : ''}`}
              label={action.label} icon={action.icon} danger={action.danger} disabled={action.disabled} onclick={action.onSelect} iconSize={22}>
              {#snippet leading()}
                {#if action.icon === 'edit'}<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M12 20h9M16.5 3.5a2.12 2.12 0 0 1 3 3L7 19l-4 1 1-4z" /></svg>{:else}<Icon name={action.icon} size={22} />{/if}
              {/snippet}
            </ActionRow>
          {/each}
        </div>
      {/each}
    </div>
    {@render nested?.()}
  </MobileSheet>
{/if}

<style>
  @keyframes desktopMenuEnter { from { opacity: 0; transform: translate3d(0, 4px, 0) scale(.985); } to { opacity: 1; transform: translate3d(0, 0, 0) scale(1); } }
  :global(html:not(.mobile-runtime) .mobile-choice-backdrop.playlist-action-backdrop) { position: fixed; inset: 0; z-index: 340; width: 100%; border: 0; background: transparent; backdrop-filter: none; -webkit-backdrop-filter: none; animation: none; }
  :global(html:not(.mobile-runtime) .playlist-action-sheet) { position: fixed; z-index: 350; width: min(320px, calc(100vw - 24px)); max-height: min(560px, calc(100vh - 24px)); overflow-x: hidden; overflow-y: auto; overscroll-behavior: contain; padding: 6px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated); color: var(--text); box-shadow: var(--shadow-lg); animation: desktopMenuEnter 180ms cubic-bezier(.22, 1, .36, 1) both; }
  @media (prefers-reduced-motion: reduce) { :global(html:not(.mobile-runtime) .playlist-action-sheet) { animation: none; } }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .m-sheet-handle) { display: none; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .library-options-header) { grid-template-columns: 44px minmax(0, 1fr); gap: 10px; min-height: 0; padding: 6px 8px 10px; border-bottom: 1px solid var(--border); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .library-options-cover) { width: 44px; height: 44px; border-radius: var(--radius-xs); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .library-options-cover img) { border-radius: var(--radius-xs); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .playlist-sheet-play) { display: none; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-done) { display: none; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop h2) { margin: 0; overflow: hidden; font-size: 15px; font-weight: 700; line-height: 20px; text-overflow: ellipsis; white-space: nowrap; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body) { display: block; padding: 0; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option) { display: grid; grid-template-columns: 24px minmax(0, 1fr); align-items: center; gap: 10px; width: 100%; min-height: 42px; padding: 0 10px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text); font: inherit; font-size: 14px; font-weight: 500; text-align: left; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option:hover:not(:disabled)) { background: var(--bg-hover); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option:active:not(:disabled)) { background: var(--accent-bg); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option:disabled) { opacity: .42; cursor: default; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option:focus-visible) { outline: 2px solid var(--accent); outline-offset: -2px; }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option > svg) { width: 22px; height: 22px; padding: 0; border-radius: 0; background: transparent; color: var(--text-secondary); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option--danger) { color: var(--danger); }
  :global(html:not(.mobile-runtime) .sheet-bottom-desktop .mobile-choice-body .library-option--danger > svg) { background: transparent; color: var(--danger); }
  .library-options-header { display: grid; grid-template-columns: 64px minmax(0, 1fr) 40px; align-items: center; gap: 14px; padding-bottom: 14px; border-bottom: 1px solid var(--border); }
  .library-options-cover { position: relative; width: 64px; height: 64px; overflow: hidden; padding: 0; border: 0; border-radius: var(--radius-sm); background: var(--bg-surface); color: var(--text-secondary); }
  .library-options-cover img { width: 100%; height: 100%; object-fit: cover; }
  .library-options-meta { min-width: 0; display: grid; gap: 2px; }
  .library-options-subtitle { margin: 0; overflow: hidden; color: var(--text-tertiary); font-size: 12px; line-height: 16px; text-overflow: ellipsis; white-space: nowrap; }
  h2 { margin: 0; font-size: 18px; line-height: 24px; overflow-wrap: anywhere; }
  .mobile-choice-done { display: grid; place-items: center; width: 40px; height: 40px; padding: 0; color: var(--text-secondary); background: transparent; }
  .mobile-choice-body { display: grid; gap: 4px; padding-top: 8px; }
  .playlist-action-group { display: grid; gap: 1px; padding: 5px 0; }
  .playlist-action-group:first-child { padding-top: 4px; }
  .playlist-action-group:last-child { padding-bottom: 4px; }
  .playlist-action-group + .playlist-action-group { border-top: 1px solid var(--border); }
  .mobile-choice-body :global(.library-option) { display: flex; align-items: center; gap: 14px; width: 100%; min-height: 48px; padding: 12px; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text); font: inherit; text-align: left; }
  .mobile-choice-body :global(.library-option:hover) { background: var(--bg-hover); }
  .mobile-choice-body :global(.library-option--danger) { color: var(--danger); }
  .playlist-sheet-play { position: absolute; left: calc(50% - 20px); top: calc(50% - 20px); width: 40px; height: 40px; display: grid; place-items: center; border-radius: 999px; color: #fff; background: rgba(0, 0, 0, .45); }
  :global(html.mobile-runtime .playlist-action-sheet) { padding: 0 0 max(12px, env(safe-area-inset-bottom)); max-height: calc(var(--mobile-viewport-height, 100vh) - max(24px, env(safe-area-inset-top))); border-radius: var(--radius-xl) var(--radius-xl) 0 0; background: var(--bg); box-shadow: 0 -12px 40px rgba(0, 0, 0, .14); }
  :global(html.mobile-runtime .playlist-action-sheet .library-options-header) { display: grid; grid-template-columns: 64px minmax(0, 1fr) 48px; align-items: center; gap: 14px; min-height: 84px; padding: 4px 12px 14px 20px; border-bottom: 1px solid var(--border); }
  :global(html.mobile-runtime .playlist-action-sheet .library-options-cover) { position: relative; width: 64px; height: 64px; padding: 0; border: 0; border-radius: var(--radius-sm); overflow: hidden; background: var(--bg-surface); color: var(--text-secondary); }
  :global(html.mobile-runtime .playlist-action-sheet h2) { margin: 0; font-size: 18px; line-height: 24px; font-weight: 700; overflow-wrap: anywhere; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; line-clamp: 2; overflow: hidden; }
  :global(html.mobile-runtime .playlist-action-sheet .library-options-subtitle) { font-size: 12px; line-height: 16px; }
  :global(html.mobile-runtime .playlist-action-sheet .mobile-choice-done) { width: 48px; min-width: 48px; height: 48px; padding: 0; color: var(--text-secondary); }
  :global(html.mobile-runtime .playlist-action-sheet .mobile-choice-body) { padding: 8px 12px; gap: 4px; }
  :global(html.mobile-runtime .playlist-action-sheet .playlist-action-group) { gap: 4px; padding: 0; }
  :global(html.mobile-runtime .playlist-action-sheet .playlist-action-group + .playlist-action-group) { border-top: 1px solid var(--border); padding-top: 4px; }
  :global(html.mobile-runtime .playlist-action-sheet .library-option) { min-height: 56px; padding: 12px 14px; gap: 14px; border-radius: var(--radius-md); background: transparent; color: var(--text); font-size: 16px; font-weight: 500; }
  .mobile-choice-body :global(.library-option svg) { flex: none; color: var(--md-primary); }
  .mobile-choice-body :global(.library-option--danger svg) { color: var(--danger); }
  .mobile-choice-body :global(.library-option:active) { background: var(--bg-hover); }
</style>
