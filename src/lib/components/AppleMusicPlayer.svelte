<script lang="ts">
  import { onDestroy, tick, untrack } from 'svelte';
  import { createMobilePlayerMotion } from '../app/mobile-player-motion.ts';
  import { responsive } from '../utils/responsive.ts';
  import { playerSurfaceGesture } from '../player-motion/gesture.ts';
  import type { PlayerSurfaceController } from '../player-motion/controller.ts';
  import Icon from './ui/Icon.svelte';
  import type { SongId } from '../types/music.ts';
  import type { CompactTrack, CompactAlbum } from '../player/queue.ts';
  import { player } from '../stores/player.svelte.ts';
  import { auth } from '../stores/auth.svelte.ts';
  import { ncm } from '../api/client.ts';
  import { coverUrl } from '../utils/image.ts';
  import PlayerArtwork from './PlayerArtwork.svelte';
  import { extractColor } from '../player/colors.ts';
  import { QUALITY_ORDER } from '../utils/constants.ts';
  import { QUALITY_LABELS } from '../player/quality.ts';
  import { shareSong } from '../share/song-share.ts';
  import { useLike } from '../composables/useLike.svelte.ts';
  import { useLyrics } from '../composables/useLyrics.svelte.ts';
  import { playerPresentation, type PlayerTheme } from '../stores/player-presentation.svelte.ts';
  import PlaybackControls from './PlaybackControls.svelte';
  import ProgressBar from './ProgressBar.svelte';
  import ArtistNames from './ArtistNames.svelte';
  import QueuePanel from './QueuePanel.svelte';
  import PlayerMoreMenu from './PlayerMoreMenu.svelte';
  import SongPlaylistPanel from './SongPlaylistPanel.svelte';
  import NestedActionSheet from './NestedActionSheet.svelte';
  import PlayerSecondarySheet, { type Panel, type StripPanel } from './PlayerSecondarySheet.svelte';
  import PlayerLyrics from './PlayerLyrics.svelte';
  import StartupArtwork from './StartupArtwork.svelte';
  import { getStartupTrack } from '../app/startup-track.ts';

  interface MenuItem {
    label: string;
    icon: string;
    action?: () => void;
    disabled?: boolean;
    keepOpen?: boolean;
    checked?: boolean;
    group?: string;
  }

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
  let displayDuration = $derived(player.duration || (initialTrack?.dt || 0) / 1000);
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
  let actionBusy = $state('');
  let contextPanelRequest = $state<StripPanel | null>(null);
  let secondaryPanel = $state<Panel | null>(null);
  const lyricState = useLyrics();
  let entered = $state(false);
  let closing = $state(false);
  let swipeStartX = 0;
  let swipeStartY = 0;
  let swipeActive = false;
  let suppressCoverClick = false;

  const like = useLike(showMenuMessage);

  let currentArtists = $derived(displayTrack?.ar || []);
  let album = $derived(
    displayTrack?.al
      || (displayTrack as (CompactTrack & { album?: CompactAlbum }) | null)?.album
      || null,
  );
  let firstArtist = $derived(currentArtists.find(artist => artist?.id));
  const qualityLabels = QUALITY_LABELS;
  const canAddToPlaylist = $derived(Boolean(player.currentTrack && (!player.currentTrack.source || player.currentTrack.source === 'online') && /^[1-9]\d*$/.test(String(player.id))));
  let moreMenuItems = $derived<MenuItem[]>([
    { label: like.liked ? '取消收藏' : '收藏', icon: like.liked ? 'heart-filled' : 'heart', action: like.toggle, disabled: !player.id || like.busy, group: '播放与收藏' },
    { label: '添加到歌单', icon: 'add', action: () => openPlaylistPicker('add'), disabled: !canAddToPlaylist, keepOpen: true },
    { label: '从歌单移除', icon: 'trash', action: () => openPlaylistPicker('remove'), disabled: !canAddToPlaylist, keepOpen: true },
    { label: '播放队列', icon: 'queue-music', action: handleToggleLocalQueue, disabled: !player.id },
    { label: '分享', icon: 'share', action: shareTrack, disabled: !player.id || actionBusy === 'share' },
    { label: '专辑', icon: 'disc', action: openAlbum, disabled: !album?.id, group: '歌曲内容' },
    { label: '歌手', icon: 'user', action: openArtist, disabled: !firstArtist?.id },
    { label: '热评', icon: 'messages', action: () => openSecondaryPanel('comments'), disabled: !player.id, keepOpen: $responsive.isMobile },
    { label: '相似歌曲', icon: 'music', action: () => openSecondaryPanel('songs'), disabled: !player.id, keepOpen: $responsive.isMobile },
    { label: '相似歌单', icon: 'library-music', action: () => openSecondaryPanel('playlists'), disabled: !player.id, keepOpen: $responsive.isMobile },
    { label: '音源与词源', icon: 'audio-quality', action: () => openSecondaryPanel('quality'), disabled: !player.id, group: '播放与外观', keepOpen: $responsive.isMobile },
    ...(lyricState.lyrics.some(line => line.translation) ? [{ label: '显示译文', icon: 'lyrics', action: () => { playerPresentation.showTranslation = !playerPresentation.showTranslation }, keepOpen: true, checked: playerPresentation.showTranslation }] : []),
    { label: '播放器主题', icon: 'palette', action: () => openSecondaryPanel('theme'), keepOpen: $responsive.isMobile },
    { label: '切换应用外观', icon: 'moon', action: toggleTheme },
  ]);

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

  function rec(value: unknown): Record<string, unknown> | null {
    return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null;
  }

  async function shareTrack(): Promise<void> {
    if (!player.id || actionBusy === 'share') return;
    actionBusy = 'share';
    showMoreMenu = false;
    try {
      const result = await shareSong({
        id: player.id,
        title: player.title || '折听歌曲',
        artist: player.artist || '',
        album: album?.name || '',
        cover: player.cover || '',
      });
      showMenuMessage(result === 'clipboard' ? '链接已复制' : '已打开分享');
    } catch (error) {
      const name = (error as { name?: unknown } | null | undefined)?.name;
      if (name !== 'AbortError') showMenuMessage('分享失败');
    } finally {
      actionBusy = '';
    }
  }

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

  function cycleQuality(): void {
    const index = QUALITY_ORDER.indexOf(player.preferredLevel);
    const next = QUALITY_ORDER[(index + 1) % QUALITY_ORDER.length] || 'standard';
    setQuality(next);
  }

  function setQuality(level: string): void {
    player.setPreferredLevel(level);
  }

  async function openSimilarPlaylist(): Promise<void> {
    if (!player.id || actionBusy === 'similar') return;
    actionBusy = 'similar';
    try {
      const res = await ncm.simiPlaylist(player.id);
      const list = rec(res)?.playlists;
      const playlist = rec(Array.isArray(list) ? list[0] : null);
      if (!playlist?.id) {
        showMenuMessage('暂无相似歌单');
        return;
      }
      closeAndNavigate(onOpenPlaylist, playlist.id as SongId, playlist);
    } catch {
      showMenuMessage('加载失败');
    } finally {
      actionBusy = '';
    }
  }

  function openHotComments(): void {
    if (!player.id) return;
    openSecondaryPanel('comments');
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

  {#snippet coverArtwork()}
    {#if !displayCover}<StartupArtwork />{/if}
    {#if displayCover}
      {#if $responsive.isMobile && playerPresentation.theme === 'vinyl'}
        {#key displayTrack?.id ?? displayCover}
          <div class="am-record-change" aria-hidden="true"><div class="am-record"><img src={coverUrl(displayCover, 300)} alt="" draggable="false" referrerpolicy="no-referrer" /></div></div>
        {/key}
      {/if}
      <img draggable="false" class="am-vinyl-label" src={coverUrl(displayCover, 300)} alt="" referrerpolicy="no-referrer" onerror={(event) => event.currentTarget.setAttribute('hidden', '')} onload={(event) => event.currentTarget.removeAttribute('hidden')} />
      <PlayerArtwork class="am-flying-cover-img" source={displayCover} size={400} />
    {/if}
  {/snippet}
  {#if $responsive.isMobile}
    <div class="am-flying-cover" role="button" tabindex="0" aria-label="切换封面与歌词，左右滑动切歌" onclick={handleCoverClick}
      onkeydown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); toggleLyricsMode(); } }}
      use:playerSurfaceGesture={{ controller: surfaceController,
        changeTrack: (direction) => { playerRoot.style.removeProperty('--cover-drag-x'); if (player.id) { if (direction > 0) player.next(); else player.prev(); } },
        horizontal: (x) => { playerRoot.style.setProperty('--cover-drag-x', `${Math.max(-48, Math.min(48, x * .4))}px`); },
        blocked: () => !!(secondaryPanel || showMoreMenu || showLocalQueue) }}>
      {@render coverArtwork()}
    </div>
  {:else}
    <div class="am-flying-cover" role="button" tabindex="0" aria-label="切换封面与歌词" onclick={handleCoverClick}
      onkeydown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); toggleLyricsMode(); } }}>
      {@render coverArtwork()}
    </div>
  {/if}

  <!-- Track info (controls mode, left-aligned with cover) -->
  <div class="am-track-info" inert={lyricsMode} aria-hidden={lyricsMode}>
    <div class="am-track-title">{displayTitle}</div>
    <div class="am-track-artist">
      <ArtistNames artists={currentArtists} onOpenArtist={handleOpenArtist} fallback={player.artist || ''} />
    </div>
  </div>

  <!-- Corner info (lyrics mode only, top-left) -->
  <div class="am-corner-info" inert={!lyricsMode} aria-hidden={!lyricsMode}>
    <div class="am-corner-title">{displayTitle}</div>
    <div class="am-corner-artist">
      <ArtistNames artists={currentArtists} onOpenArtist={handleOpenArtist} fallback={player.artist || ''} />
    </div>
  </div>

  <!-- Bottom controls (no background) -->
  <div class="am-bottom-controls" inert={lyricsMode} aria-hidden={lyricsMode}>
    <div class="am-bottom-progress">
      <ProgressBar variant="mobile" currentTime={initialTrack ? 0 : player.currentTime} duration={displayDuration} remaining={$responsive.isMobile} disabled={!player.id} onseek={(t) => { player.seek(t) }} />
    </div>
    <PlaybackControls variant="mobile" mode={player.mode} playing={player.playing} disabled={!player.id} playDisabled={(!player.id && !initialTrack) || player.loading} onmodechange={(mode) => player.setMode(mode)} onprev={() => player.prev()} onnext={() => player.next()} onplaypause={() => { if (player.id) player.togglePlay(); else if (initialTrack) player.playTrack(initialTrack, 0); }} onqueue={handleToggleLocalQueue} showQueue={showLocalQueue} />
  </div>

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

  <PlayerLyrics active={lyricsMode} {lyricState} />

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
  .am-flying-cover :global(img[hidden]) { display: none !important; }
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

  /* ---- Flying Cover ---- */
  .am-flying-cover {
    position: absolute;
    z-index: 10;
    border-radius: var(--radius-lg);
    overflow: hidden;
    box-shadow: 0 8px 30px rgba(0,0,0,0.6);
    cursor: pointer;
    transition: transform 0.45s cubic-bezier(0.25, 0.1, 0.25, 1), opacity 0.45s ease, top 0.45s cubic-bezier(0.25, 0.1, 0.25, 1), left 0.45s cubic-bezier(0.25, 0.1, 0.25, 1), width 0.45s cubic-bezier(0.25, 0.1, 0.25, 1), height 0.45s cubic-bezier(0.25, 0.1, 0.25, 1), border-radius 0.45s ease;
    -webkit-tap-highlight-color: transparent;
    top: calc(50% - var(--am-cover-half) - var(--am-cover-lift));
    left: calc(50% - var(--am-cover-half));
    width: var(--am-cover-size);
    height: var(--am-cover-size);
  }

  .vinyl-theme .am-flying-cover {
    top: calc(50% - var(--am-cover-half) - var(--am-cover-lift));
    left: calc(50% - var(--am-cover-half));
    width: var(--am-cover-size);
    height: var(--am-cover-size);
    overflow: visible;
    border-radius: var(--radius-lg);
    box-shadow: 0 16px 42px rgba(0,0,0,0.44);
  }

  .vinyl-theme .am-flying-cover::before {
    content: '';
    position: absolute;
    top: 12px;
    right: -76px;
    width: 272px;
    height: 272px;
    border-radius: 50%;
    background:
      radial-gradient(circle at center, rgba(255,255,255,0.12) 0 2%, #0a0a0b 2.4% 4%, transparent 4.4% 21%, rgba(255,255,255,0.08) 21.3% 21.9%, transparent 22.2% 100%),
      conic-gradient(from 18deg, rgba(255,255,255,0.18), transparent 8%, transparent 35%, rgba(255,255,255,0.08) 43%, transparent 52%, transparent 78%, rgba(255,255,255,0.12), transparent),
      repeating-radial-gradient(circle at center, #202124 0 1px, #111214 2px 4px, #070708 5px 6px),
      radial-gradient(circle at 35% 28%, rgba(255,255,255,0.18), transparent 22%),
      radial-gradient(circle at center, #1a1b1d 0, #070708 70%);
    box-shadow: 0 18px 42px rgba(0,0,0,0.46), inset 0 0 0 1px rgba(255,255,255,0.08), inset 0 0 46px rgba(0,0,0,0.76);
    animation: vinyl-spin 14s linear infinite;
  }

  .vinyl-theme .am-flying-cover::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: 3;
    border-radius: var(--radius-lg);
    box-shadow: inset 0 1px 0 rgba(255,255,255,0.22), inset 0 -28px 44px rgba(0,0,0,0.16);
    pointer-events: none;
  }

  .vinyl-theme .am-flying-cover::before,
  .vinyl-theme .am-vinyl-label {
    animation-play-state: paused;
  }

  .vinyl-theme.playing .am-flying-cover::before,
  .vinyl-theme.playing .am-vinyl-label {
    animation-play-state: running;
  }

  @keyframes vinyl-spin {
    to { transform: rotate(360deg); }
  }

  :global(html:not(.mobile-runtime)) .am-flying-cover:active {
    transform: scale(0.96) !important;
  }
  .lyrics-mode .am-flying-cover {
    top: calc(38px + env(safe-area-inset-top));
    left: 18px;
    width: 62px;
    height: 62px;
    border-radius: var(--radius-md);
  }

  .lyrics-mode.vinyl-theme .am-flying-cover {
    overflow: hidden;
    border-radius: var(--radius-md);
    box-shadow: 0 8px 24px rgba(0,0,0,0.36);
  }

  .lyrics-mode.vinyl-theme .am-flying-cover::before,
  .lyrics-mode.vinyl-theme .am-flying-cover::after {
    display: none;
  }
  .am-flying-cover {
    opacity: 0;
    transform: scale(0.85);
  }
  .entered .am-flying-cover {
    opacity: 1;
    transform: scale(1);
  }
  .closing .am-flying-cover {
    opacity: 0 !important;
    transform: scale(0.7) translateY(40px) !important;
    transition: transform 0.18s ease, opacity 0.18s ease !important;
  }
  .am-flying-cover :global(.am-flying-cover-img) {
    position: relative;
    z-index: 2;
    width: 100%;
    height: 100%;
    object-fit: cover;
    display: block;
  }

  .vinyl-theme :global(.am-flying-cover-img) {
    position: relative;
    inset: auto;
    z-index: 1;
    width: 100%;
    height: 100%;
    border-radius: var(--radius-lg);
    box-shadow: none;
    animation: none;
  }

  .am-vinyl-label {
    display: none;
  }

  .vinyl-theme .am-vinyl-label {
    position: absolute;
    top: 92px;
    right: -16px;
    z-index: 1;
    display: block;
    width: 112px;
    height: 112px;
    object-fit: cover;
    border-radius: 50%;
    box-shadow: 0 0 0 8px rgba(255,255,255,0.04), 0 0 0 1px rgba(0,0,0,0.52);
    animation: vinyl-spin 14s linear infinite;
  }

  .lyrics-mode.vinyl-theme :global(.am-flying-cover-img) {
    position: static;
    width: 100%;
    height: 100%;
    border-radius: 0;
    box-shadow: none;
  }

  /* ---- Track Info ---- */
  .am-track-info {
    position: absolute;
    z-index: 10;
    top: calc(50% + var(--am-cover-half) - var(--am-cover-lift) + var(--am-info-gap));
    left: calc(50% - var(--am-cover-half));
    width: var(--am-cover-size);
    text-align: left;
    opacity: 0;
    transform: translateY(20px);
    transition: opacity 0.35s ease 0.12s, transform 0.35s var(--ease-spring) 0.12s;
  }
  .entered .am-track-info {
    opacity: 1;
    transform: translateY(0);
  }
  .lyrics-mode .am-track-info {
    opacity: 0;
    pointer-events: none;
  }
  .am-track-title {
    font-size: 24px;
    font-weight: 700;
    color: #fff;
    margin-bottom: 4px;
    line-height: 1.2;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .am-track-artist {
    font-size: 16px;
    font-weight: 500;
    color: #b3b3b7;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .am-track-artist :global(.artist-links),
  .am-corner-artist :global(.artist-links) {
    display: inline;
  }
  .am-track-artist :global(.artist-sep),
  .am-corner-artist :global(.artist-sep) {
    margin-inline: 4px;
  }

  /* ---- Corner Info ---- */
  .am-corner-info {
    position: absolute;
    top: calc(64px + env(safe-area-inset-top));
    left: 92px;
    right: 56px;
    z-index: 11;
    text-align: left;
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.3s ease;
  }
  .lyrics-mode .am-corner-info {
    opacity: 1;
    pointer-events: auto;
  }
  .am-corner-title {
    font-size: 18px;
    font-weight: 700;
    color: #fff;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .am-corner-artist {
    font-size: 14px;
    color: #b3b3b7;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    margin-top: 2px;
  }

  /* ---- Bottom Controls ---- */
  .am-bottom-controls {
    position: absolute;
    z-index: 10;
    top: calc(50% + var(--am-cover-half) - var(--am-cover-lift) + var(--am-info-gap) + 80px);
    left: 14px;
    right: 14px;
    background: transparent;
    backdrop-filter: none;
    border: none;
    opacity: 0;
    transform: translateY(20px);
    transition: opacity 0.35s ease 0.22s, transform 0.35s var(--ease-spring) 0.22s;
  }
  .entered .am-bottom-controls {
    opacity: 1;
    transform: translateY(0);
  }
  .lyrics-mode .am-bottom-controls {
    opacity: 0;
    transform: translateY(15px);
    pointer-events: none;
  }
  .am-bottom-progress {
    width: 100%;
  }

  @media (prefers-reduced-motion: reduce) {
    .am-flying-cover {
      transition-duration: 0.01ms;
    }

    .vinyl-theme .am-flying-cover::before,
    .vinyl-theme .am-vinyl-label {
      animation: none;
    }
  }

</style>
