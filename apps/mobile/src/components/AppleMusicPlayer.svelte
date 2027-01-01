<script lang="ts">
  import { onDestroy, tick, untrack } from 'svelte';
  import { focusVisibleMenuItem } from '../../../../src/lib/app/menu-focus.ts';
  import { createMobilePlayerMotion } from '../../../../src/lib/app/mobile-player-motion.ts';
  import { responsive } from '../../../../src/lib/utils/responsive.ts';
  import type { PlayerSurfaceController } from '../../../../src/lib/player-motion/controller.ts';
  import Icon from '../../../../src/lib/components/ui/Icon.svelte';
  import type { SongId } from '../../../../src/lib/types/music.ts';
  import { player } from '../../../../src/lib/stores/player.svelte.ts';
  import { discoveryPlayback } from '../../../../src/lib/stores/discovery-playback.svelte.ts';
  import { auth } from '../../../../src/lib/stores/auth.svelte.ts';
  import { coverUrl } from '../../../../src/lib/utils/image.ts';
  import PlayerBackground from '../../../../src/lib/player-background/PlayerBackground.svelte';
  import { useLike } from '../../../../src/lib/composables/useLike.svelte.ts';
  import { useSurfaceLyrics } from '../../../../src/lib/composables/surface-lyrics.svelte.ts';
  import { useSurfaceShare } from '../../../../src/lib/composables/useSurfaceShare.svelte.ts';
  import { useSurfaceMenuMessage } from '../../../../src/lib/composables/useSurfaceMenuMessage.svelte.ts';
  import { useSurfacePanelState } from '../../../../src/lib/composables/useSurfacePanelState.svelte.ts';
  import { buildSurfaceMenu, canEditOnlinePlaylist, surfaceTrackInfo } from '../../../../src/lib/player/player-surface-model.ts';
  import { playerPresentation, type PlayerTheme } from '../../../../src/lib/stores/player-presentation.svelte.ts';
  import QueuePanel from '../../../../src/lib/components/QueuePanel.svelte';
  import PlayerMoreMenu from '../../../../src/lib/components/PlayerMoreMenu.svelte';
  import PlayerCore from '../../../../src/lib/components/PlayerCore.svelte';
  import PlayerLikeButton from '../../../../src/lib/components/PlayerLikeButton.svelte';
  import BiliFavoritePicker from '../../../../src/lib/components/BiliFavoritePicker.svelte';
  import SongPlaylistPanel from '../../../../src/lib/components/SongPlaylistPanel.svelte';
  import NestedActionSheet from '../../../../src/lib/components/NestedActionSheet.svelte';
  import PlayerSecondarySheet, { type Panel } from '../../../../src/lib/components/PlayerSecondarySheet.svelte';
  import { getStartupTrack } from '../../../../src/lib/app/startup-track.ts';
  import { openArtistRef } from '../../../../src/lib/app/nav-refs.ts';;

  type SafeTimer = ReturnType<typeof setTimeout>;

  let {
    surfaceController,
    initialLyrics = false,
    onClose,
    onOpenArtist = openArtistRef,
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
  let playerRoot: HTMLElement;
  const modeMotion = createMobilePlayerMotion();
  onDestroy(() => { modeMotion.destroy(); lyricsPressEnd(); });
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
  const menuFeedback = useSurfaceMenuMessage();
  const showMenuMessage = menuFeedback.show;
  const sharing = useSurfaceShare(showMenuMessage);
  const panelState = useSurfacePanelState();
  const lyricState = useSurfaceLyrics();
  let entered = $state(false);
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
    layout: 'mobile', nested: $responsive.isMobile, hasTrack: !!player.id, liked: like.liked, likeBusy: like.busy, biliFavorite: like.bili,
    shareBusy: sharing.busy, canEditPlaylist: canAddToPlaylist,
    hasAlbum: !!album?.id, hasArtist: !!firstArtist?.id,
    hasTranslation: lyricState.lyrics.some(line => line.translation), showTranslation: playerPresentation.showTranslation,
    disliked: discoveryPlayback.disliked,
    actions: {
      dislike: discoveryPlayback.canDislike ? () => { void discoveryPlayback.toggleDislike() } : undefined,
      like: like.toggle, queue: handleToggleLocalQueue, share: shareTrack,
      add: () => { void openPlaylistPicker('add') }, remove: () => { void openPlaylistPicker('remove') },
      album: openAlbum, artist: openArtist, quality: () => openSecondaryPanel('quality'),
      translation: () => { playerPresentation.showTranslation = !playerPresentation.showTranslation },
      comments: () => openSecondaryPanel('comments'),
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

  function toggleLyricsMode(): void {
    if ($responsive.isMobile && surfaceController && surfaceController.phase !== 'open') return;
    if ($responsive.isMobile) void modeMotion.change(playerRoot, () => { lyricsMode = !lyricsMode; });
    else lyricsMode = !lyricsMode;
  }

  function handlePlayerPointerDown(event: PointerEvent): void {
    if ($responsive.isMobile || panelState.panel || showMoreMenu || showLocalQueue) return;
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
    playlistTrack = null;
    closeSecondaryPanel();
  }

  function dismissMoreMenu(): void {
    if (playlistTrack) closePlaylistPicker();
    else if (panelState.panel) closeSecondaryPanel();
    else closeMoreMenu();
  }

  async function openPlaylistPicker(mode: 'add' | 'remove'): Promise<void> {
    if (!auth.isLoggedIn || !auth.cookieOk) { showMenuMessage('请先登录'); return; }
    const id = player.id;
    if (!id || !canAddToPlaylist) return;
    playlistTrack = { id, title: displayTitle, cover: displayCover, artist: player.artist || '', mode };
    if ($responsive.isMobile) return;
    await tick();
    // This is a re-used shell. Do not focus a stale picker after it was dismissed.
    if (!showMoreMenu || playlistTrack?.id !== id || playlistTrack.mode !== mode) return;
    moreMenuElement?.querySelector<HTMLElement>('.song-menu__panel-head button')?.focus({ preventScroll: true });
  }

  function closePlaylistPicker(): void {
    const label = playlistTrack?.mode === 'remove' ? '从歌单移除' : '添加到歌单';
    playlistTrack = null;
    // Android's nested dialogFocus restores the trigger after the sheet exits.
    // The non-mobile popover uses the same visible-action helper as PCPlayer.
    if (!$responsive.isMobile) void tick().then(() => {
      if (showMoreMenu && !playlistTrack) focusVisibleMenuItem(moreMenuElement, label);
    });
  }

  function openSecondaryPanel(panel: Panel): void {
    if (!$responsive.isMobile) showMoreMenu = false;
    panelState.open(panel);
  }

  function closeSecondaryPanel(): void {
    panelState.close();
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

  // MobilePlayerSurface 传入的导航函数收 number|null，ArtistNames/SongContextStrip 收 SongId；
  // 组件内统一在这一层 cast（QueuePanel 同款接缝）。
  function handleOpenArtist(id: SongId): void {
    closeAndNavigate(onOpenArtist, id);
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

<div class="apple-music-player" bind:this={playerRoot} class:empty-player={!displayCover} class:lyrics-mode={lyricsMode} class:entered={entered} class:vinyl-theme={playerPresentation.theme === 'vinyl'} class:playing={player.playing} role="region" aria-label="播放器" onpointerdown={handlePlayerPointerDown} onpointerup={handlePlayerPointerUp} onpointercancel={() => { swipeActive = false; swipeStartX = 0; swipeStartY = 0; }}>
  <div class="am-bg"><PlayerBackground cover={displayCover} paused={!entered} /></div>

  <PlayerMoreMenu
    open={showMoreMenu}
    onToggle={toggleMoreMenu}
    onClose={dismissMoreMenu}
    onDismiss={$responsive.isMobile ? closeMoreMenu : dismissMoreMenu}
    bind:menuElement={moreMenuElement}
    items={moreMenuItems}
    showItems={$responsive.isMobile || !playlistTrack}
    panelHeader={Boolean(playlistTrack) && !$responsive.isMobile}
    message={menuFeedback.value}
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
      changeTrack: (direction) => { playerRoot.style.removeProperty('--cover-drag-x'); if (player.id) { if (direction > 0) player.next(); else player.prev(false); } },
      horizontal: (x) => { playerRoot.style.setProperty('--cover-drag-x', `${Math.max(-48, Math.min(48, x * .4))}px`); },
      blocked: () => !!(panelState.panel || showMoreMenu || showLocalQueue) } : undefined}
    onOpenArtist={handleOpenArtist} onQueue={handleToggleLocalQueue} showQueue={showLocalQueue} />

  {#if !$responsive.isMobile}{@render playerSecondary(false)}{/if}

  {#snippet playerSecondary(nested: boolean)}
  <PlayerSecondarySheet
    panel={panelState.panel}
    {nested}
    onClose={closeSecondaryPanel}
    playerTheme={playerPresentation.theme}
    onSetPlayerTheme={setPlayerTheme}
    onToggleTheme={toggleTheme}
    onSetQuality={setQuality}
    contextPanel={panelState.context}
    lyricState={lyricState}
    onToast={menuFeedback.setPersistent}
    onOpenArtist={handleOpenArtist}
  />
  {/snippet}

  {#if $responsive.isMobile}
    <PlayerLikeButton mobile liked={like.liked} busy={like.busy} mutating={like.mutating}
      bili={like.bili} label={like.label} disabled={!player.id} onToggle={like.toggle} />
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

{#if like.biliTarget}<BiliFavoritePicker {...like.biliTarget} onClose={like.closeBili} />{/if}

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

  .am-bg {
    position: absolute;
    inset: 0;
    z-index: 0;
    overflow: hidden;
    pointer-events: none;
  }
</style>
