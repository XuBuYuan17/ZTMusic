<script lang="ts">
  import { onDestroy, tick, untrack } from 'svelte';
  import { createMobilePlayerMotion } from '../app/mobile-player-motion.ts';
  import { responsive } from '../utils/responsive.ts';
  import type { PlayerSurfaceController } from '../player-motion/controller.ts';
  import Icon from './ui/Icon.svelte';
  import type { SongId } from '../types/music.ts';
  import { player } from '../stores/player.svelte.ts';
  import { auth } from '../stores/auth.svelte.ts';
  import { coverUrl } from '../utils/image.ts';
  import { extractColor } from '../player/colors.ts';
  import { useLike } from '../composables/useLike.svelte.ts';
  import { useSurfaceLyrics } from '../composables/surface-lyrics.svelte.ts';
  import { useSurfaceShare } from '../composables/useSurfaceShare.svelte.ts';
  import { buildSurfaceMenu, canEditOnlinePlaylist, surfaceTrackInfo } from '../player/player-surface-model.ts';
  import { playerPresentation, type PlayerTheme } from '../stores/player-presentation.svelte.ts';
  import QueuePanel from './QueuePanel.svelte';
  import PlayerMoreMenu from './PlayerMoreMenu.svelte';
  import PlayerCore from './PlayerCore.svelte';
  import SongPlaylistPanel from './SongPlaylistPanel.svelte';
  import NestedActionSheet from './NestedActionSheet.svelte';
  import PlayerSecondarySheet, { type Panel, type StripPanel } from './PlayerSecondarySheet.svelte';
  import { getStartupTrack } from '../app/startup-track.ts';

  type SafeTimer = ReturnType<typeof setTimeout>;

  let {
    surfaceController,
    initialLyrics = false,
    onClose,
    onOpenArtist,
    onOpenAlbum,
    onOpenPlaylist,
    onToggleTheme,
    showLocalQueue = false,
    toggleLocalQueue,
  }: {
    surfaceController?: PlayerSurfaceController;
    initialLyrics?: boolean;
    onClose?: () => void;
    onOpenArtist?: (id: number | null) => void;
    onOpenAlbum?: (id: number | null) => void;
    onOpenPlaylist?: (id: number | null) => void;
    onToggleTheme?: (event?: MouseEvent) => void;
    showLocalQueue?: boolean;
    toggleLocalQueue?: () => void;
  } = $props();

  let initialTrack = $derived($responsive.isMobile ? getStartupTrack(player) : null);
  let displayTrack = $derived(player.currentTrack || initialTrack);
  let displayCover = $derived(player.cover || initialTrack?.picUrl || '');
  let displayTitle = $derived(player.title || initialTrack?.name || '未在播放');
  let lyricsMode = $state(untrack(() => initialLyrics));
  let surfaceColor = $state('#37505e');
  $effect(() => {
    if (!$responsive.isMobile) return;
    const url = coverUrl(displayCover, 100);
    let active = true;
    surfaceColor = '#37505e';
    if (url) void extractColor(url).then(color => { if (active && color) surfaceColor = color; });
    return () => { active = false; };
  });
  let playerRoot: HTMLElement;
  const modeMotion = createMobilePlayerMotion();
  onDestroy(modeMotion.destroy);
  $effect(() => {
    if (!playerRoot) return;
    const root = playerRoot;
    root.addEventListener('mobile-player-dismiss', modeMotion.destroy);
    root.addEventListener('mobile-player-suspend', modeMotion.suspend);
    root.addEventListener('mobile-player-resume', modeMotion.resume);
    return () => {
      root.removeEventListener('mobile-player-dismiss', modeMotion.destroy);
      root.removeEventListener('mobile-player-suspend', modeMotion.suspend);
      root.removeEventListener('mobile-player-resume', modeMotion.resume);
    };
  });
  let showMoreMenu = $state(false);
  let moreMenuElement = $state<HTMLDivElement | null>(null);
  let playlistTrack = $state<{ id: SongId; title: string; cover: string; artist: string; mode: 'add' | 'remove' } | null>(null);
  let menuMessage = $state('');
  const sharing = useSurfaceShare(showMenuMessage);
  let contextPanelRequest = $state<StripPanel | null>(null);
  let secondaryPanel = $state<Panel | null>(null);
  const lyricState = useSurfaceLyrics();
  let entered = $state(false);
  let closing = $state(false);
  let swipeStartX = 0;
  let swipeStartY = 0;
  let swipeActive = false;
  let suppressCoverClick = false;

  const like = useLike(showMenuMessage);

  let trackInfo = $derived(surfaceTrackInfo(displayTrack));
  let album = $derived(trackInfo.album);
  let firstArtist = $derived(trackInfo.firstArtist);
  const canAddToPlaylist = $derived(canEditOnlinePlaylist(player.currentTrack, player.id));
  let moreMenuItems = $derived(buildSurfaceMenu({
    layout: 'mobile', nested: $responsive.isMobile, hasTrack: !!player.id, liked: like.liked, likeBusy: like.busy,
    shareBusy: sharing.busy, canEditPlaylist: canAddToPlaylist,
    hasAlbum: !!album?.id, hasArtist: !!firstArtist?.id,
    hasTranslation: lyricState.lyrics.some(line => line.translation), showTranslation: playerPresentation.showTranslation,
    actions: {
      like: like.toggle, queue: handleToggleLocalQueue, share: shareTrack,
      add: () => { void openPlaylistPicker('add') }, remove: () => { void openPlaylistPicker('remove') },
      album: openAlbum, artist: openArtist, quality: () => openSecondaryPanel('quality'),
      translation: () => { playerPresentation.showTranslation = !playerPresentation.showTranslation },
      theme: () => openSecondaryPanel('theme'), comments: () => openSecondaryPanel('comments'),
      songs: () => openSecondaryPanel('songs'), playlists: () => openSecondaryPanel('playlists'), appearance: toggleTheme,
    },
  }));

  // ---- 定时器管理器 ----
  const timers = new Set<SafeTimer>();
  function safeTimeout(fn: () => void, ms: number): SafeTimer {
    const id = setTimeout(() => {
      timers.delete(id);
      fn();
    }, ms);
    timers.add(id);
    return id;
  }

  // ---- Enter animation on mount ----
  $effect(() => {
    safeTimeout(() => { entered = true; }, 30);
    return () => timers.forEach(id => clearTimeout(id));
  });

  function handleClose() {
    if ($responsive.isMobile) { onClose?.(); return; }
    closing = true;
    safeTimeout(() => { onClose?.(); }, 220);
  }

  function toggleLyricsMode(): void {
    if ($responsive.isMobile && surfaceController && surfaceController.phase !== 'open') return;
    if ($responsive.isMobile) void modeMotion.change(playerRoot, () => { lyricsMode = !lyricsMode; });
    else lyricsMode = !lyricsMode;
  }

  function handlePlayerPointerDown(event: PointerEvent): void {
    if ($responsive.isMobile || secondaryPanel || showMoreMenu || showLocalQueue) return;
    swipeStartX = event.clientX;
    swipeStartY = event.clientY;
    swipeActive = true;
  }

  function handlePlayerPointerUp(event: PointerEvent): void {
    if (!swipeActive) return;
    swipeActive = false;
    const dx = event.clientX - swipeStartX;
    const dy = event.clientY - swipeStartY;
    swipeStartX = 0;
    swipeStartY = 0;
    if (Math.abs(dx) < 64 || Math.abs(dx) < Math.abs(dy) * 1.35) return;
    suppressCoverClick = true;
    lyricsMode = dx < 0;
    safeTimeout(() => { suppressCoverClick = false; }, 80);
  }

  function handleCoverClick(): void {
    if (suppressCoverClick) {
      suppressCoverClick = false;
      return;
    }
    toggleLyricsMode();
  }

  function toggleMoreMenu(): void {
    if (showMoreMenu) closeMoreMenu();
    else {
      playlistTrack = null;
      showMoreMenu = true;
    }
  }

  function closeMoreMenu(): void {
    showMoreMenu = false;
    closeSecondaryPanel();
  }

  function dismissMoreMenu(): void {
    if (playlistTrack) closePlaylistPicker();
    else if (secondaryPanel) closeSecondaryPanel();
    else closeMoreMenu();
  }

  async function openPlaylistPicker(mode: 'add' | 'remove'): Promise<void> {
    if (!auth.isLoggedIn || !auth.cookieOk) { showMenuMessage('请先登录'); return; }
    const id = player.id;
    if (!id || !canAddToPlaylist) return;
    playlistTrack = { id, title: displayTitle, cover: displayCover, artist: player.artist || '', mode };
    if ($responsive.isMobile) return;
    await tick();
    moreMenuElement?.querySelector<HTMLElement>('.song-menu__panel-head button')?.focus({ preventScroll: true });
  }

  function closePlaylistPicker(): void {
    const label = playlistTrack?.mode === 'remove' ? '从歌单移除' : '添加到歌单';
    playlistTrack = null;
    if (!$responsive.isMobile) void tick().then(() => moreMenuElement?.querySelector<HTMLElement>('.am-more-item[aria-label="' + label + '"]')?.focus({ preventScroll: true }));
  }

  function openSecondaryPanel(panel: Panel): void {
    if (!$responsive.isMobile) showMoreMenu = false;
    secondaryPanel = panel;
    if (panel === 'comments' || panel === 'playlists' || panel === 'songs') contextPanelRequest = panel;
  }

  function closeSecondaryPanel(): void {
    secondaryPanel = null;
    contextPanelRequest = null;
  }

  // 「词」按钮：轻点切歌词页，长按开歌词设置（和 PC 那颗「词」胶囊同一个面板）
  let lyricsHoldTimer: ReturnType<typeof setTimeout> | undefined;
  let lyricsHeld = false;
  function lyricsPressStart(): void {
    lyricsHeld = false;
    clearTimeout(lyricsHoldTimer);
    lyricsHoldTimer = setTimeout(() => {
      lyricsHoldTimer = undefined;
      lyricsHeld = true;
      // 移动端的二级面板挂在「更多」菜单里，得先把菜单打开才能渲染
      showMoreMenu = true;
      openSecondaryPanel('lyrics');
    }, 450);
  }
  function lyricsPressEnd(): void {
    clearTimeout(lyricsHoldTimer);
    lyricsHoldTimer = undefined;
  }
  function lyricsPressCancel(): void {
    lyricsPressEnd();
    if (lyricsHeld) lyricsHeld = false;
  }
  function tapLyricsEntry(event: MouseEvent): void {
    if (lyricsHeld) { event.preventDefault(); lyricsHeld = false; return; }
    toggleLyricsMode();
    playerRoot.querySelector<HTMLElement>('.am-flying-cover')?.focus({ preventScroll: true });
  }

  function handleToggleLocalQueue(): void {
    showMoreMenu = false;
    toggleLocalQueue?.();
  }

  // LyricsPageV2 传入的导航函数收 number|null，ArtistNames/SongContextStrip 收 SongId；
  // 组件内统一在这一层 cast（QueuePanel 同款接缝）。
  function handleOpenArtist(id: SongId): void {
    onOpenArtist?.(id as number | null);
  }

  function showMenuMessage(text: string): void {
    menuMessage = text;
    safeTimeout(() => {
      if (menuMessage === text) menuMessage = '';
    }, 1600);
  }

  function shareTrack(): void { void sharing.share(true, () => { showMoreMenu = false }); }

  type NavigateFn = (id: number, push?: boolean, preview?: unknown) => void;

  function closeAndNavigate(fn: NavigateFn | undefined, id: SongId | null | undefined, preview?: unknown): void {
    if (!id) return;
    showMoreMenu = false;
    onClose?.();
    fn?.(id as number, true, preview);
  }

  function openAlbum(): void {
    closeAndNavigate(onOpenAlbum, album?.id);
  }

  function openArtist(): void {
    closeAndNavigate(onOpenArtist, firstArtist?.id);
  }

  function setQuality(level: string): void {
    player.setPreferredLevel(level);
  }

  function toggleTheme(): void {
    onToggleTheme?.();
  }

  function setPlayerTheme(theme: PlayerTheme): void {
    playerPresentation.theme = theme;
  }

</script>

<div class="apple-music-player" style:--player-surface={surfaceColor} bind:this={playerRoot} class:empty-player={!displayCover} class:lyrics-mode={lyricsMode} class:entered={entered} class:closing={closing} class:vinyl-theme={playerPresentation.theme === 'vinyl'} class:playing={player.playing} role="region" aria-label="播放器" onpointerdown={handlePlayerPointerDown} onpointerup={handlePlayerPointerUp} onpointercancel={() => { swipeActive = false; swipeStartX = 0; swipeStartY = 0; }}>

  <!-- Blurred background -->
  <div class="am-bg">
    <div class="am-bg-cover" style="background-image: url({coverUrl(displayCover, 600)})"></div>
    <div class="am-bg-overlay"></div>
  </div>

  <PlayerMoreMenu
    open={showMoreMenu}
    onToggle={toggleMoreMenu}
    onClose={dismissMoreMenu}
    onDismiss={$responsive.isMobile ? closeMoreMenu : dismissMoreMenu}
    bind:menuElement={moreMenuElement}
    items={moreMenuItems}
    showItems={$responsive.isMobile || !playlistTrack}
    message={menuMessage}
    cover={coverUrl(playlistTrack?.cover ?? displayCover, 96)}
    title={playlistTrack?.title ?? displayTitle}
    artist={playlistTrack?.artist ?? (player.artist || '')}
  >
    {#if playlistTrack && !$responsive.isMobile}
      <div class="song-menu__playlist-page">
        <SongPlaylistPanel active mode={playlistTrack.mode} trackId={playlistTrack.id} trackName={playlistTrack.title} onBack={closePlaylistPicker} onToast={showMenuMessage} />
      </div>
    {/if}
    {#snippet nested()}
      {#if $responsive.isMobile}
        {#if playlistTrack}
          <NestedActionSheet title={playlistTrack.mode === 'remove' ? '从歌单移除' : '添加到歌单'} onBack={closePlaylistPicker} fill>
            <SongPlaylistPanel active mode={playlistTrack.mode} showHeader={false} trackId={playlistTrack.id} onBack={closePlaylistPicker} onToast={showMenuMessage} />
          </NestedActionSheet>
        {:else}
          {@render playerSecondary(true)}
        {/if}
      {/if}
    {/snippet}
  </PlayerMoreMenu>

  <PlayerCore {lyricsMode} {initialTrack} {lyricState} onCoverClick={handleCoverClick}
    coverGesture={$responsive.isMobile ? { controller: surfaceController,
      changeTrack: (direction) => { playerRoot.style.removeProperty('--cover-drag-x'); if (player.id) { if (direction > 0) player.next(); else player.prev(); } },
      horizontal: (x) => { playerRoot.style.setProperty('--cover-drag-x', `${Math.max(-48, Math.min(48, x * .4))}px`); },
      blocked: () => !!(secondaryPanel || showMoreMenu || showLocalQueue) } : undefined}
    onOpenArtist={handleOpenArtist} onQueue={handleToggleLocalQueue} showQueue={showLocalQueue} />

  {#if !$responsive.isMobile}{@render playerSecondary(false)}{/if}

  {#snippet playerSecondary(nested: boolean)}
  <PlayerSecondarySheet
    panel={secondaryPanel}
    {nested}
    onClose={closeSecondaryPanel}
    playerTheme={playerPresentation.theme}
    onSetPlayerTheme={setPlayerTheme}
    onToggleTheme={toggleTheme}
    onSetQuality={setQuality}
    contextPanel={contextPanelRequest}
    lyricState={lyricState}
    onToast={(value) => { menuMessage = value }}
    onContextPanelChange={(value) => { contextPanelRequest = value }}
    onOpenArtist={handleOpenArtist}
  />
  {/snippet}

  {#if $responsive.isMobile}
    <button class="am-mobile-like" aria-label={like.liked ? '取消收藏' : '收藏'} aria-pressed={like.liked} disabled={!player.id || like.busy} onclick={like.toggle}>
      <Icon name={like.liked ? 'heart-filled' : 'heart'} size={22} fill={like.liked ? 'currentColor' : 'none'} />
    </button>
    <div class="am-mobile-footer" inert={lyricsMode} aria-hidden={lyricsMode}>
        <button class="am-lyrics-entry" aria-label="显示歌词，长按打开歌词设置" aria-haspopup="menu"
          onpointerdown={lyricsPressStart} onpointerup={lyricsPressEnd} onpointercancel={lyricsPressCancel}
          onpointerleave={lyricsPressEnd} oncontextmenu={(event) => event.preventDefault()}
          onclick={tapLyricsEntry}>词</button>
      <button aria-label={`播放模式：${player.mode === 'list' ? '顺序播放' : player.mode === 'repeat' ? '单曲循环' : '随机播放'}`} disabled={!player.id} onclick={() => player.setMode(player.mode === 'list' ? 'repeat' : player.mode === 'repeat' ? 'shuffle' : 'list')}><Icon name={player.mode === 'shuffle' ? 'shuffle-lg' : player.mode === 'repeat' ? 'repeat-1' : 'repeat'} size={25} /></button>
      <button aria-label="播放队列" aria-expanded={showLocalQueue} disabled={!player.id} onclick={handleToggleLocalQueue}><Icon name="list" size={25} /></button>
    </div>
  {/if}

  <!-- Queue Panel -->
  {#if showLocalQueue}
    <QueuePanel show={true} mobileVisible={true} onClose={handleToggleLocalQueue} onOpenArtist={onOpenArtist} />
  {/if}
</div>

<style>
  .apple-music-player {
    --am-cover-size: 296px;
    --am-cover-half: 148px;
    --am-cover-lift: 52px;
    --am-info-gap: 40px;
    position: absolute;
    inset: 0;
    z-index: 1000;
    display: block;
    overflow: hidden;
    color: #fff;
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
    opacity: 1;
    transition: opacity 0.25s cubic-bezier(0.32, 0.94, 0.6, 1), transform 0.25s cubic-bezier(0.32, 0.94, 0.6, 1);
    transform: scale(1);
  }
  .apple-music-player.closing {
    opacity: 0;
    transform: scale(0.96);
  }

  .am-bg {
    position: absolute;
    inset: 0;
    z-index: 0;
    overflow: hidden;
  }
  .empty-player .am-bg, :global(html.mobile-runtime) .empty-player .am-bg { background: radial-gradient(circle at 50% 25%, rgb(255 79 117 / .16), transparent 45%), linear-gradient(180deg, #23172d, #120d18 65%, #09080d); }
  .am-bg-cover {
    width: 100%;
    height: 100%;
    background-size: cover;
    background-position: center;
    filter: blur(40px) saturate(1.4);
    transform: scale(1.18);
    transition: background-image 0.6s ease;
  }
  .am-bg-overlay {
    position: absolute;
    inset: 0;
    background: linear-gradient(180deg, rgba(0,0,0,0.35) 0%, rgba(0,0,0,0.55) 40%, rgba(0,0,0,0.85) 100%);
  }


</style>
