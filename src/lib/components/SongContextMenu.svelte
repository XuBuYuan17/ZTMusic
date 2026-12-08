<script lang="ts">
  import { mobileDrag, mobileSheet, mobileSheetTiming } from '../app/mobile-interaction.ts'
  import { fade } from 'svelte/transition'
  import { responsive } from '../utils/responsive.ts'
  import { dialogFocus, desktopFeedback, desktopPanel, reducedMotion } from '../app/desktop-motion.ts'
  import type { SongId } from '../types/music.ts'
  import { player } from '../stores/player.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import type { CompactTrackInput } from '../player/queue.ts'
  import { auth } from '../stores/auth.svelte.ts'
  import { ncm } from '../api/client.ts'
  import { coverUrl, normalizeImageUrl } from '../utils/image.ts'
  import { parseLikeCheck } from '../utils/like-check.ts'
  import { debugLog } from '../utils/error.ts'
  import { notifyLikeChange } from '../services/likes.ts'
  import { dealBiliVideo } from '../player/bilibili-library.ts'
  import BiliFavoritePicker from './BiliFavoritePicker.svelte'
  import Icon from './ui/Icon.svelte'
  import SongPlaylistPanel from './SongPlaylistPanel.svelte'
  import NestedActionSheet from './NestedActionSheet.svelte'

  interface MenuArtist { id?: SongId; name?: unknown }
  interface MenuAlbum { id?: SongId; name?: unknown; picUrl?: unknown }
  interface MenuTrack {
    id?: SongId
    name?: unknown
    picUrl?: unknown
    artists?: MenuArtist[]
    ar?: MenuArtist[]
    album?: MenuAlbum
    al?: MenuAlbum
  }
  type PlaylistMode = 'menu' | 'add' | 'remove'
  type SafeTimer = ReturnType<typeof setTimeout>

  /** B 站收藏夹里的曲目：菜单换成收藏夹操作，不再谈喜欢/歌单 */
  interface BiliMenu {
    folder: number
    onChanged?: () => void
  }

  let {
    show = false,
    track = null,
    x = 0,
    y = 0,
    bili = null,
    onClose,
    onOpenArtist,
    onOpenAlbum,
    onToast,
  }: {
    show?: boolean
    track?: unknown
    x?: number
    y?: number
    bili?: BiliMenu | null
    onClose?: () => void
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onToast?: (message: unknown) => void
  } = $props()

  let playlistMode = $state<PlaylistMode>('menu')
  let biliTarget = $state<{ bvid: string; title: string; fromFolder?: number; onChanged?: () => void } | null>(null)
  let biliBusy = $state(false)
  let liked = $state(false)
  let likeLoading = $state(false)
  let toastText = $state('')
  let lastTrackId = $state<SongId | null>(null)
  let likeCheckRequestId = 0

  function rec(v: unknown): Record<string, unknown> | null {
    return typeof v === 'object' && v !== null && !Array.isArray(v) ? v as Record<string, unknown> : null
  }

  function asMenuTrack(t: unknown): MenuTrack | null {
    return rec(t) as MenuTrack | null
  }

  const mt = $derived(asMenuTrack(track))
  // B 站封面是绝对地址，别再拼网易云的 ?param
  const isBili = $derived(!!bili || /^BV[0-9A-Za-z]{10}$/.test(String(mt?.id)))
  const headerCover = $derived(isBili ? normalizeImageUrl(albumOf(mt)?.picUrl || mt?.picUrl) : coverUrl(albumOf(mt)?.picUrl || mt?.picUrl, 96))

  function activeUid(): SongId | null {
    const uid: unknown = auth.user?.userId || auth.user?.id
    return typeof uid === 'number' || typeof uid === 'string' ? uid : null
  }

  // 定时器管理器
  const timers = new Set<SafeTimer>()
  function safeTimeout(fn: () => void, ms: number): SafeTimer {
    const id = setTimeout(() => {
      timers.delete(id)
      fn()
    }, ms)
    timers.add(id)
    return id
  }

  const MENU_WIDTH = 278
  const MENU_MARGIN = 12
  const MENU_HEIGHT = $derived(playlistMode === 'menu' ? 408 : 448)

  let menuLeft = $derived(Math.max(MENU_MARGIN, Math.min(x || MENU_MARGIN, (typeof window !== 'undefined' ? window.innerWidth : 1200) - MENU_WIDTH - MENU_MARGIN)))
  // 桌面自定义标题栏时菜单不得进入顶部 38px 区域（标题栏 z-index 更高会盖住）
  let menuMinTop = $derived(typeof document !== 'undefined' && document.documentElement.classList.contains('desktop-titlebar') ? 50 : MENU_MARGIN)
  let menuTop = $derived(Math.max(menuMinTop, Math.min(y || menuMinTop, (typeof window !== 'undefined' ? window.innerHeight : 800) - MENU_HEIGHT - MENU_MARGIN)))

  function portal(node: HTMLElement) {
    document.body.appendChild(node)
    return {
      destroy() {
        node.remove()
      },
    }
  }

  $effect(() => {
    if (!show || !mt?.id) return
    playlistMode = 'menu'
    toastText = ''
    if (lastTrackId !== mt.id) {
      lastTrackId = mt.id
      liked = false
      likeLoading = false
      if (!isBili) checkLiked()
    }
  })

  $effect(() => {
    if (!auth.isLoggedIn) {
      liked = false
      likeLoading = false
      playlistMode = 'menu'
    }
  })

  // 组件销毁时清理所有定时器
  $effect(() => () => timers.forEach(id => clearTimeout(id)))

  function artistsOf(t: unknown): MenuArtist[] {
    const m = asMenuTrack(t)
    const list = m?.artists || m?.ar || []
    return Array.isArray(list) ? list : []
  }

  function artistText(t: unknown): string {
    return artistsOf(t).map(artist => artist.name).filter(Boolean).join(' / ')
  }

  function albumOf(t: unknown): MenuAlbum {
    const m = asMenuTrack(t)
    return m?.album || m?.al || {}
  }

  function albumName(t: unknown): unknown {
    return albumOf(t)?.name || ''
  }

  function firstArtist(t: unknown): MenuArtist | undefined {
    return artistsOf(t).find(artist => artist?.id)
  }

  async function checkLiked(): Promise<void> {
    const t = mt
    if (!auth.isLoggedIn || !t?.id) return
    const requestId = ++likeCheckRequestId
    const trackId = t.id
    try {
      const res = await ncm.songLikeCheck(trackId)
      if (requestId === likeCheckRequestId && mt?.id === trackId) liked = parseLikeCheck(res, trackId)
    } catch (err) {
      debugLog('SongContextMenu', 'like-check-fallback', { error: (err as { message?: unknown } | null | undefined)?.message || String(err) })
      const uid = activeUid()
      if (!uid) return
      try {
        const res = await ncm.likelist(uid)
        const r = rec(res)
        const rawIds = r?.ids || r?.data || []
        const ids: unknown[] = Array.isArray(rawIds) ? rawIds : []
        if (requestId === likeCheckRequestId && mt?.id === trackId) liked = ids.map(Number).includes(Number(trackId))
      } catch (err2) { debugLog('SongContextMenu', 'likelist-error', { error: (err2 as { message?: unknown } | null | undefined)?.message || String(err2) }) }
    }
  }

  function showToast(text: string): void {
    toastText = text
    onToast?.(text)
    safeTimeout(() => { if (toastText === text) toastText = '' }, 1600)
  }

  async function toggleLike(): Promise<void> {
    const t = mt
    if (!auth.isLoggedIn || !t?.id || likeLoading) {
      if (!auth.isLoggedIn) showToast('请先登录')
      return
    }
    const uid = activeUid()
    if (!uid) {
      showToast('登录状态异常')
      return
    }
    likeLoading = true
    const nextLiked = !liked
    const trackId = t.id
    try {
      await ncm.like(trackId, nextLiked, uid)
      if (mt?.id !== trackId) return
      liked = nextLiked
      // 让喜欢页等列表据此刷新；请求失败时不会走到这里，行也不会丢
      notifyLikeChange(trackId as SongId)
      showToast(nextLiked ? '已添加到我喜欢' : '已取消喜欢')
    } catch {
      showToast('操作失败')
    } finally {
      if (mt?.id === trackId) likeLoading = false
    }
  }

  function queueSong(next: boolean): void {
    if (!mt?.id) return
    const item = { ...(track as CompactTrackInput), ...(isBili ? { source: 'bilibili' as const } : {}) }
    if (!player.queue.length) {
      player.playQueue([item], 0)
      toast.info('开始播放')
    } else if (next) {
      player.playNext(item)
      toast.success('已设为下一首播放')
    } else {
      const count = player.appendQueue([item])
      if (count) toast.success('已加入播放队列')
      else toast.info('歌曲已在队列中或队列已满')
    }
    dismissMenu()
  }

  function openPlaylistPanel(mode: PlaylistMode): void {
    if (!auth.isLoggedIn) {
      showToast('请先登录')
      return
    }
    if (!activeUid()) {
      showToast('登录状态异常')
      return
    }
    playlistMode = mode
  }

  function returnToMenu(): void {
    playlistMode = 'menu'
  }

  function dismissMenu(): void {
    if ($responsive.isMobile && playlistMode !== 'menu') returnToMenu()
    else onClose?.()
  }

  function openArtist(): void {
    const artist = firstArtist(mt)
    if (artist?.id) {
      onOpenArtist?.(artist.id)
      onClose?.()
    } else {
      showToast('没有歌手信息')
    }
  }

  function openAlbum(): void {
    const album = albumOf(mt)
    if (album?.id) {
      onOpenAlbum?.(album.id)
      onClose?.()
    } else {
      showToast('没有专辑信息')
    }
  }

  function copyLink(): void {
    const id = mt?.id
    if (!id) return
    navigator.clipboard?.writeText(`https://music.163.com/#/song?id=${id}`).catch(() => {})
    showToast('已复制歌曲链接')
  }

  // ── B 站收藏夹操作：加入 / 移出 / 移动都是同一次 deal 请求 ──
  async function biliDeal(add: number[], del: number[]): Promise<boolean> {
    const id = mt?.id
    const menu = bili
    if (!id || !menu || biliBusy) return false
    biliBusy = true
    const result = await dealBiliVideo(String(id), add, del)
    biliBusy = false
    if (!result.ok) { showToast(result.message); return false }
    menu.onChanged?.()
    return true
  }

  function openBiliPicker(move = false): void {
    if (!mt?.id) return
    biliTarget = { bvid: String(mt.id), title: String(mt.name || ''), fromFolder: move ? bili?.folder : undefined, onChanged: bili?.onChanged }
    onClose?.()
  }

  async function biliRemove(): Promise<void> {
    if (!bili) return
    if (await biliDeal([], [bili.folder])) { showToast('已取消收藏'); onClose?.() }
  }

  function biliCopyLink(): void {
    const id = mt?.id
    if (!id) return
    navigator.clipboard?.writeText(`https://www.bilibili.com/video/${id}`).catch(() => {})
    showToast('已复制视频链接')
  }

  function handleContextmenu(event: MouseEvent): void {
    event.preventDefault()
  }
  function menuTransition(node: HTMLElement, options: { duration?: number } = {}, context: { direction?: 'in' | 'out' | 'both' } = {}) {
    return document.documentElement.classList.contains('mobile-runtime') ? mobileSheet(node, options, context) : desktopPanel(node, options, context)
  }
</script>

{#if show && mt}
  <div class="song-menu-portal" use:portal>
    <button class="song-menu-scrim" transition:fade={{ duration: document.documentElement.classList.contains('mobile-runtime') && !reducedMotion() ? mobileSheetTiming.backdrop : 0 }} type="button" aria-label="关闭歌曲菜单" onclick={dismissMenu} oncontextmenu={handleContextmenu}></button>
    <div
      class="song-menu"
      in:menuTransition out:menuTransition
      use:dialogFocus={() => onClose?.()} use:desktopFeedback
      class:panel={!$responsive.isMobile && playlistMode !== 'menu'}
      style="left:{menuLeft}px;top:{menuTop}px"
      role={$responsive.isMobile ? 'dialog' : 'menu'}
      aria-modal={$responsive.isMobile ? true : undefined}
      tabindex="-1"
      aria-label="歌曲操作菜单"
      oncontextmenu={handleContextmenu}
    >
    <button class="m-sheet-handle" aria-label="关闭面板" onclick={() => onClose?.()} use:mobileDrag={{ close: () => onClose?.(), panel: true }}></button>
    <header class="song-menu__header">
      <div class="song-menu__cover">
        {#if headerCover}
          <img src={headerCover} alt="" loading="lazy" referrerpolicy="no-referrer" />
        {:else}
          <span>♫</span>
        {/if}
      </div>
      <div class="song-menu__title">
        <strong>{mt.name || '未知歌曲'}</strong>
        <span>{artistText(mt) || '未知歌手'}</span>
      </div>
    </header>
    <div class="song-menu__body">
    {#if playlistMode === 'menu'}
      <div class="song-menu__group">
        <button class="song-menu__item" type="button" onclick={() => queueSong(true)}>
          <span class="song-menu__icon"><Icon name="queue" size={16} /></span><span>下一首播放</span>
        </button>
        <button class="song-menu__item" type="button" onclick={() => queueSong(false)}>
          <span class="song-menu__icon"><Icon name="add" size={16} /></span><span>加入播放队列</span>
        </button>
      </div>
    {/if}
    {#if isBili}
      <div class="song-menu__group">
        <button class="song-menu__item" onclick={() => openBiliPicker()}>
          <span class="song-menu__icon"><Icon name="add" size={16} /></span>
          <span>管理 B 站收藏</span>
        </button>
        {#if bili}<button class="song-menu__item" disabled={biliBusy} onclick={() => openBiliPicker(true)}>
          <span class="song-menu__icon"><Icon name="folder" size={16} /></span>
          <span>移动到收藏夹</span>
        </button>{/if}
        <button class="song-menu__item" onclick={biliCopyLink}>
          <span class="song-menu__icon"><Icon name="link" size={16} /></span>
          <span>复制链接</span>
        </button>
      </div>
      {#if bili}<div class="song-menu__group compact">
        <button class="song-menu__item song-menu__item--danger" disabled={biliBusy} onclick={() => void biliRemove()}>
          <span class="song-menu__icon"><Icon name="trash" size={16} /></span>
          <span>从当前收藏夹移除</span>
        </button>
      </div>{/if}
    {:else if $responsive.isMobile || playlistMode === 'menu'}
      <div class="song-menu__group">
        <button class="song-menu__item" class:primary={liked} onclick={toggleLike} disabled={likeLoading}>
          <span class="song-menu__icon"><Icon name={liked ? 'heart-filled' : 'heart'} size={16} /></span>
          <span>{liked ? '取消喜欢' : '喜欢'}</span>
          {#if likeLoading}<em>处理中</em>{/if}
        </button>
        <button class="song-menu__item" data-playlist-action="add" onclick={() => openPlaylistPanel('add')}>
          <span class="song-menu__icon"><Icon name="add" size={16} /></span>
          <span>添加到歌单</span>
        </button>
      </div>

      <div class="song-menu__group">
        <button class="song-menu__item" onclick={openArtist} disabled={!firstArtist(mt)?.id}>
          <span class="song-menu__icon"><Icon name="user" size={16} /></span>
          <span>查看歌手</span>
          {#if firstArtist(mt)?.name}<em>{firstArtist(mt)?.name}</em>{/if}
        </button>
        <button class="song-menu__item" onclick={openAlbum} disabled={!albumOf(mt)?.id}>
          <span class="song-menu__icon"><Icon name="music" size={16} /></span>
          <span>查看专辑</span>
          {#if albumName(mt)}<em>{albumName(mt)}</em>{/if}
        </button>
      </div>

      <div class="song-menu__group compact">
        <button class="song-menu__item" onclick={copyLink}>
          <span class="song-menu__icon"><Icon name="link" size={16} /></span>
          <span>复制链接</span>
        </button>
      </div>

      <div class="song-menu__group compact">
        <button class="song-menu__item song-menu__item--danger" data-playlist-action="remove" onclick={() => openPlaylistPanel('remove')}>
          <span class="song-menu__icon"><Icon name="trash" size={16} /></span>
          <span>从歌单移除</span>
        </button>
      </div>
    {/if}
    {#if !$responsive.isMobile}<div class="song-menu__playlist-page" hidden={playlistMode === 'menu'}>
      <SongPlaylistPanel
        active={playlistMode !== 'menu'}
        mode={playlistMode === 'remove' ? 'remove' : 'add'}
        trackId={mt.id ?? null}
        trackName={mt.name}
        onBack={returnToMenu}
        onToast={showToast}
      />
    </div>{/if}
    </div>
    {#if $responsive.isMobile && playlistMode !== 'menu'}
      <NestedActionSheet title={playlistMode === 'remove' ? '从歌单移除' : '添加到歌单'} onBack={returnToMenu} fill>
        <SongPlaylistPanel active mode={playlistMode} showHeader={false} trackId={mt.id ?? null} onBack={returnToMenu} onToast={showToast} />
      </NestedActionSheet>
    {/if}
    </div>

    {#if toastText}
      <div class="song-menu-toast">{toastText}</div>
    {/if}
  </div>
{/if}

{#if biliTarget}<BiliFavoritePicker {...biliTarget} onClose={() => biliTarget = null} />{/if}

<style>
  .song-menu-portal {
    display: contents;
  }

  .song-menu-scrim {
    position: fixed;
    inset: 0;
    z-index: 340;
    border: none;
    padding: 0;
    background: transparent;
    cursor: default;
  }

  .song-menu {
    position: fixed;
    z-index: 350;
    width: 278px;
    max-width: calc(100vw - 24px);
    max-height: min(620px, calc(100vh - 24px));
    overflow: hidden;
    padding: 6px;
    color: var(--text);
    border: 1px solid var(--border);
    border-radius: var(--radius-sm);
    background: var(--bg-elevated);
    box-shadow: var(--shadow-xl);
  }

  /* 移动端由 mobileSheet 接管位移。 */
  :global(html.mobile-runtime) .song-menu {
    animation: none;
  }

  .song-menu.panel {
    width: 310px;
  }

  .song-menu__header,
  .song-menu__group {
    position: relative;
    z-index: 1;
  }

  .song-menu__header {
    display: grid;
    grid-template-columns: 42px minmax(0, 1fr);
    gap: 10px;
    align-items: center;
    padding: 6px 6px 10px;
  }

  .song-menu__cover,
  .song-menu__cover img,
  .song-menu__cover span {
    width: 42px;
    height: 42px;
    border-radius: var(--radius-xs);
  }

  .song-menu__cover img {
    object-fit: cover;
    border: 1px solid var(--border);
  }

  .song-menu__cover span {
    display: grid;
    place-items: center;
    background: var(--bg-surface);
    color: var(--text-tertiary);
  }

  .song-menu__title {
    min-width: 0;
    display: grid;
    gap: 2px;
  }

  .song-menu__title strong,
  .song-menu__title span {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .song-menu__title strong {
    font-size: 14px;
    font-weight: 500;
  }

  .song-menu__title span {
    color: var(--text-tertiary);
    font-size: 12px;
  }

  .song-menu__group {
    display: grid;
    gap: 1px;
    padding: 5px 0;
    border-top: 1px solid var(--border);
  }

  .song-menu__group.compact {
    padding-bottom: 0;
  }

  .song-menu__item {
    display: grid;
    grid-template-columns: 26px minmax(0, 1fr) auto;
    align-items: center;
    gap: 9px;
    width: 100%;
    min-height: var(--control-menu-desktop);
    padding: 0 var(--space-2);
    border: none;
    border-radius: var(--radius-xs);
    background: transparent;
    color: var(--text);
    font: inherit;
    font-size: 13px;
    font-weight: 500;
    text-align: left;
    cursor: pointer;
    transition: background var(--motion-feedback), color var(--motion-feedback);
  }

  .song-menu__item:hover:not(:disabled) {
    background: var(--bg-hover);
    color: var(--text);
  }

  .song-menu__item.primary {
    color: color-mix(in srgb, var(--accent) 88%, white);
  }

  .song-menu__item:disabled {
    cursor: default;
    opacity: 0.42;
  }

  .song-menu__icon {
    display: grid;
    place-items: center;
    width: 24px;
    height: 24px;
    color: inherit;
  }

  .song-menu__item em {
    min-width: 0;
    max-width: 96px;
    color: var(--text-tertiary);
    font-size: 11px;
    font-style: normal;
    font-weight: 500;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .song-menu-toast {
    position: fixed;
    left: 50%;
    bottom: 82px;
    z-index: 360;
    transform: translateX(-50%);
    padding: 10px 16px;
    border: 1px solid var(--border);
    border-radius: 999px;
    background: var(--bg-elevated);
    color: var(--text);
    box-shadow: var(--shadow-lg);
    font-size: 13px;
    font-weight: 500;
    animation: songToastIn 180ms ease both;
  }

  @keyframes songMenuIn {
    from { opacity: 0; transform: translateY(-4px) scale(0.985); }
    to { opacity: 1; transform: translateY(0) scale(1); }
  }

  @keyframes songToastIn {
    from { opacity: 0; transform: translate(-50%, 8px); }
    to { opacity: 1; transform: translate(-50%, 0); }
  }

  @media (max-width: 560px) {
    .song-menu,
    .song-menu.panel {
      width: min(310px, calc(100vw - 24px));
      border-radius: var(--radius-sm);
    }
  }
</style>
