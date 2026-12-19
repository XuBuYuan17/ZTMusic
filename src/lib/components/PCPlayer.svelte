<script lang="ts">
  import { tick } from 'svelte';
  import { focusVisibleMenuItem } from '../app/menu-focus.ts';
  import { desktopPanel } from '../app/desktop-motion.ts';
  import type { SongId } from '../types/music.ts';
  import { player } from '../stores/player.svelte.ts';
  import { discoveryPlayback } from '../stores/discovery-playback.svelte.ts';
  import { auth } from '../stores/auth.svelte.ts';
  import { toast } from '../stores/toast.svelte.ts';
  import { coverUrl } from '../utils/image.ts';
  import { useSurfaceLyrics } from '../composables/surface-lyrics.svelte.ts';
  import { useSurfaceShare } from '../composables/useSurfaceShare.svelte.ts';
  import { useSurfaceMenuMessage } from '../composables/useSurfaceMenuMessage.svelte.ts';
  import { useSurfacePanelState, type SurfaceContextPanel } from '../composables/useSurfacePanelState.svelte.ts';
  import { buildSurfaceMenu, canEditOnlinePlaylist, surfaceTrackInfo } from '../player/player-surface-model.ts';
  import { useLike } from '../composables/useLike.svelte.ts';
  import { playerPresentation, type PlayerTheme } from '../stores/player-presentation.svelte.ts';
  import PlayerMoreMenu from './PlayerMoreMenu.svelte';
  import PlayerCore from './PlayerCore.svelte';
  import PlayerSecondarySheet from './PlayerSecondarySheet.svelte';
  import PlayerLikeButton from './PlayerLikeButton.svelte';
  import LyricsDock from './LyricsDock.svelte';
  import LyricsVolumeControl from './LyricsVolumeControl.svelte';;
  import BiliFavoritePicker from './BiliFavoritePicker.svelte';
  import SongPlaylistPanel from './SongPlaylistPanel.svelte';
  import MoreButton from './ui/MoreButton.svelte';
  import { playerMorph } from '../stores/player-morph.svelte.ts';
  import { createHoverReveal } from '../utils/hover-reveal.ts';
  import { openArtistRef } from '../app/nav-refs.ts';

  type MenuView = 'main' | 'add' | 'remove';
  const menuOriginLabel: Partial<Record<MenuView, string>> = {
    add: '添加到歌单', remove: '从歌单移除',
  };

  let { onClose, onOpenArtist = openArtistRef, onOpenAlbum, onOpenPlaylist, showLocalQueue = false, toggleLocalQueue }: {
    onClose?: () => void
    onOpenArtist?: (id: number | null) => void
    onOpenAlbum?: (id: number | null) => void
    onOpenPlaylist?: (id: number | null, push?: boolean, preview?: unknown) => void
    showLocalQueue?: boolean
    toggleLocalQueue?: () => void
  } = $props();

  const lyricState = useSurfaceLyrics();
  const like = useLike((text) => toast.show(text));

  let trackInfo = $derived(surfaceTrackInfo(player.currentTrack));
  let album = $derived(trackInfo.album);
  let firstArtist = $derived(trackInfo.firstArtist);
  const panelState = useSurfacePanelState();
  let volumeRailEl = $state<HTMLElement | null>(null);
  let volumeVisible = $state(false);
  let volumeOpen = $state(false);
  let volumeHovered = false;
  let volumeHideTimer: ReturnType<typeof setTimeout> | null = null;
  const volumeReveal = createHoverReveal();

  function clearVolumeHide(): void {
    if (!volumeHideTimer) return;
    clearTimeout(volumeHideTimer);
    volumeHideTimer = null;
  }
  function scheduleVolumeHide(): void {
    clearVolumeHide();
    if (!volumeVisible) return;
    volumeHideTimer = setTimeout(() => {
      volumeHideTimer = null;
      const focused = document.activeElement;
      if (!volumeHovered && !volumeOpen && !(focused instanceof Node && volumeRailEl?.contains(focused))) {
        volumeVisible = false;
        volumeReveal.reset();
      }
    }, 2600);
  }
  function wakeVolume(): void {
    volumeVisible = true;
    scheduleVolumeHide();
  }
  function handleVolumeOpen(next: boolean): void {
    volumeOpen = next;
    if (next) wakeVolume();
    else scheduleVolumeHide();
  }
  function volumeInZone(event: PointerEvent): boolean {
    const rect = volumeRailEl?.getBoundingClientRect();
    if (!rect || rect.width <= 0) return false;
    return event.clientX >= rect.left - 72 && event.clientX <= rect.right + 48 &&
      event.clientY >= rect.top - 64 && event.clientY <= rect.bottom + 48;
  }
  $effect(() => {
    volumeVisible = false;
    volumeReveal.reset();
    const onMove = (event: PointerEvent) => {
      const inside = volumeInZone(event);
      if (!inside) { volumeReveal.reset(); return; }
      if (volumeVisible) return;
      if (volumeReveal.move(true, event.clientX, event.clientY)) wakeVolume();
    };
    window.addEventListener('pointermove', onMove, { passive: true });
    return () => {
      window.removeEventListener('pointermove', onMove);
      clearVolumeHide();
    };
  });

  let showLyricTools = $state(false);
  let menuView = $state<MenuView>('main');
  let fitScale = $state(1);

  // 流式重排 + 小窗口等比收敛：窗口变化时只调一个缩放因子，保持双栏比例不变形
  $effect(() => {
    const update = () => {
      fitScale = Math.round(Math.max(0.62, Math.min(1.35, Math.min(window.innerWidth / 1180, window.innerHeight / 760))) * 1000) / 1000;
    };
    update();
    window.addEventListener('resize', update);
    return () => window.removeEventListener('resize', update);
  });

  function toggleQueuePanel(): void {
    closeLyricTools();
    panelState.close();
    toggleLocalQueue?.();
  }
  let menuReturnLabel = $state<string | null>(null);
  let menuWidth = $derived(menuView === 'main' ? 240 : 300);
  const menuFeedback = useSurfaceMenuMessage();
  const showMenuMessage = menuFeedback.show;
  const sharing = useSurfaceShare(showMenuMessage);
  let menuAnchor = $state<HTMLButtonElement | null>(null);
  let menuEl = $state<HTMLDivElement | null>(null);

  $effect(() => {
    void player.id;
    void playerMorph.phase;
    closeLyricTools();
  });

  // The menu subtree changes across views. Wait for the commit, then restore focus
  // to the action that opened the subview (or the first visible enabled control).
  // A stale tick must never steal focus after closing or switching views again.
  $effect(() => {
    const view = menuView;
    if (!showLyricTools) return;
    void tick().then(() => {
      if (!showLyricTools || menuView !== view) return;
      focusVisibleMenuItem(menuEl, view === 'main' ? menuReturnLabel : null);
    });
  });

  function closeLyricTools(): void {
    showLyricTools = false;
    menuView = 'main';
    menuReturnLabel = null;
  }

  // 只有 Escape 走这条：子面板打开时先退回主菜单，再按一次才关掉整个菜单
  function dismissMenu(): void {
    if (menuView !== 'main') { menuView = 'main'; return }
    closeLyricTools();
  }

  function openMenuView(view: MenuView): void {
    // 歌单面板要账号态。不在这里挡的话 SongPlaylistPanel 会先弹「请先登录」再显示
    // 「没有可用歌单」，两句互相打架
    if ((view === 'add' || view === 'remove') && !auth.isLoggedIn) { showMenuMessage('请先登录'); return }
    if ((view === 'add' || view === 'remove') && !canEditOnlinePlaylist(player.currentTrack, player.id)) return;
    menuReturnLabel = menuOriginLabel[view] ?? null;
    menuView = view;
  }

  function openContextPanel(type: SurfaceContextPanel): void {
    closeLyricTools();
    panelState.open(type);
  }

  function openSecondaryPanel(panel: 'quality' | 'theme' | 'lyrics'): void {
    closeLyricTools();
    panelState.open(panel);
  }

  function toggleLyricTools(anchor?: HTMLElement | null): void {
    if (anchor instanceof HTMLButtonElement) menuAnchor = anchor;
    menuAnchor?.focus({ preventScroll: true });
    menuFeedback.clear();
    menuReturnLabel = null;
    menuView = 'main';
    if (!showLyricTools) panelState.close();
    showLyricTools = !showLyricTools;
  }

  /** 「词」胶囊：直接打开歌词设置（匹配 / 来源 / 时间轴校准 / 导入） */
  function openLyricSettings(): void {
    if (panelState.panel === 'lyrics') { panelState.close(); return; }
    closeLyricTools();
    panelState.open('lyrics');
  }

  function setPlayerTheme(theme: PlayerTheme): void {
    playerPresentation.theme = theme;
  }

  function shareTrack(): void { void sharing.share(false); }

  function closeAndNavigate(
    fn: ((id: number | null, push?: boolean, preview?: unknown) => void) | undefined,
    id: SongId | null | undefined,
    preview: unknown,
  ): void {
    if (!id) return;
    closeLyricTools();
    panelState.close();
    onClose?.();
    fn?.(id as number, true, preview);
  }

  function openAlbum(): void {
    closeAndNavigate(onOpenAlbum, album?.id, album);
  }

  function openArtist(): void {
    closeAndNavigate(onOpenArtist, firstArtist?.id, firstArtist);
  }

  // 接缝：下游 ArtistNames/PlayerSecondarySheet 收 SongId，上游 LyricsPageV2 透传的 router 回调收 number|null（在线 id 恒为 number）
  function handleOpenArtist(id: SongId): void {
    closeAndNavigate(onOpenArtist, id, undefined);
  }


  let moreMenuItems = $derived(buildSurfaceMenu({
    layout: 'desktop', nested: false, hasTrack: !!player.id, liked: like.liked, likeBusy: like.busy, biliFavorite: like.bili,
    shareBusy: sharing.busy, canEditPlaylist: canEditOnlinePlaylist(player.currentTrack, player.id),
    hasAlbum: !!album?.id, hasArtist: !!firstArtist?.id,
    hasTranslation: lyricState.lyrics.some(line => line.translation), showTranslation: playerPresentation.showTranslation,
    disliked: discoveryPlayback.disliked,
    actions: {
      dislike: discoveryPlayback.canDislike ? () => { void discoveryPlayback.toggleDislike() } : undefined,
      like: like.toggle, queue: toggleQueuePanel, share: shareTrack,
      add: () => openMenuView('add'), remove: () => openMenuView('remove'),
      album: openAlbum, artist: openArtist, quality: () => openSecondaryPanel('quality'),
      translation: () => { playerPresentation.showTranslation = !playerPresentation.showTranslation },
      comments: () => openContextPanel('comments'),
      songs: () => openContextPanel('songs'), playlists: () => openContextPanel('playlists'),
    },
  }));

</script>

<!-- PC Layout: Two Columns -->
<div class="ly-pc-player" style:--pc-scale={fitScale}>
  <div class="ly-back-rail morph-in" role="group" aria-label="音量" class:visible={volumeVisible} style="--s:0.2;--d:0.55" bind:this={volumeRailEl}
    onpointerenter={() => { volumeHovered = true; wakeVolume() }}
    onpointerleave={() => { volumeHovered = false; scheduleVolumeHide() }}
    onfocusin={() => wakeVolume()}
    onfocusout={(event) => {
      const next = event.relatedTarget;
      if (!(next instanceof Node) || !volumeRailEl?.contains(next)) scheduleVolumeHide();
    }}>
    <div class="ly-back-pill ly-volume-pill" data-no-window-drag>
      <LyricsVolumeControl onOpenChange={handleVolumeOpen} />
    </div>
  </div>

  <PlayerCore desktop {lyricState} onOpenArtist={handleOpenArtist} onQueue={toggleQueuePanel} showQueue={showLocalQueue}>
    {#snippet trackActions()}
            <PlayerLikeButton liked={like.liked} busy={like.busy} mutating={like.mutating}
              bili={like.bili} label={like.label} onToggle={like.toggle} />
            <MoreButton class="ly-star-btn" overlay bind:element={menuAnchor} onOpen={(event) => toggleLyricTools(event.currentTarget instanceof HTMLElement ? event.currentTarget : null)} label="更多" popup="menu" controls={showLyricTools ? 'pc-lyric-menu' : undefined} open={showLyricTools} />
            <PlayerMoreMenu open={showLyricTools} desktopAnchor={menuAnchor} {menuWidth} bind:menuElement={menuEl}
              onClose={closeLyricTools} onDismiss={dismissMenu} items={moreMenuItems} showItems={menuView === 'main'} message={menuFeedback.value}
              cover={player.cover ? coverUrl(player.cover, 96) : ''} title={player.title || ''} artist={player.artist || ''}>
              {#if menuView === 'add' || menuView === 'remove'}
                <div class="pc-menu-view" in:desktopPanel out:desktopPanel>
                  <SongPlaylistPanel active mode={menuView === 'remove' ? 'remove' : 'add'}
                    trackId={player.id ?? null} trackName={player.title} onBack={() => menuView = 'main'} onToast={showMenuMessage} />
                </div>
              {/if}
            </PlayerMoreMenu>
    {/snippet}
  </PlayerCore>

  <PlayerSecondarySheet
    panel={panelState.panel}
    onClose={() => panelState.close()}
    playerTheme={playerPresentation.theme}
    onSetPlayerTheme={setPlayerTheme}
    contextPanel={panelState.context}
    {lyricState}
    onToast={showMenuMessage}
    onOpenArtist={handleOpenArtist}
  />

  <LyricsDock menuOpen={panelState.panel === 'lyrics'}
    onLyricSettings={() => openLyricSettings()} />
</div>

{#if like.biliTarget}<BiliFavoritePicker {...like.biliTarget} onClose={like.closeBili} />{/if}

<style>
  .pc-menu-view { display: flex; flex-direction: column; min-width: 0; }
</style>
