<script lang="ts">
  import { tick } from 'svelte';
  import { focusVisibleMenuItem } from '../app/menu-focus.ts';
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
  import { PLAYER_THEME_OPTIONS, playerPresentation } from '../stores/player-presentation.svelte.ts';
  import QueuePanel from './QueuePanel.svelte';
  import PlayerMoreMenu from './PlayerMoreMenu.svelte';
  import PlayerCore from './PlayerCore.svelte';
  import PlayerLikeButton from './PlayerLikeButton.svelte';
  import BiliFavoritePicker from './BiliFavoritePicker.svelte';
  import BackgroundSettings from '../player-background/BackgroundSettings.svelte';
  import SourceSelectionPanel from './SourceSelectionPanel.svelte';
  import SongContextStrip from './SongContextStrip.svelte';
  import SongPlaylistPanel from './SongPlaylistPanel.svelte';
  import Icon from './ui/Icon.svelte';
  import MoreButton from './ui/MoreButton.svelte';
  import BackButton from './ui/BackButton.svelte';
  import { playerMorph } from '../stores/player-morph.svelte.ts';

  type MenuView = 'main' | 'add' | 'remove' | 'quality' | 'theme' | 'lyrics';
  const menuOriginLabel: Partial<Record<MenuView, string>> = {
    add: '添加到歌单', remove: '从歌单移除', quality: '音源与词源', theme: '播放器主题',
  };

  let { onClose, onOpenArtist, onOpenAlbum, onOpenPlaylist, showLocalQueue = false, toggleLocalQueue }: {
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
  let showLyricsVolume = $state(false);
  let showLyricTools = $state(false);
  let menuView = $state<MenuView>('main');
  let menuReturnLabel = $state<string | null>(null);
  let menuWidth = $derived(menuView === 'main' ? 240 : (menuView === 'quality' || menuView === 'lyrics' ? 560 : 300));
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
    panelState.open(type);
    closeLyricTools();
  }

  function toggleLyricTools(): void {
    menuAnchor?.focus({ preventScroll: true });
    menuFeedback.clear();
    menuReturnLabel = null;
    menuView = 'main';
    showLyricTools = !showLyricTools;
  }

  /** 「词」胶囊：直接打开歌词设置（匹配 / 来源 / 时间轴校准 / 导入） */
  function openLyricSettings(): void {
    menuAnchor?.focus({ preventScroll: true });
    menuFeedback.clear();
    menuReturnLabel = null;
    menuView = 'lyrics';
    showLyricTools = true;
  }

  function shareTrack(): void { void sharing.share(false); }

  function closeAndNavigate(
    fn: ((id: number | null, push?: boolean, preview?: unknown) => void) | undefined,
    id: SongId | null | undefined,
    preview: unknown,
  ): void {
    if (!id) return;
    closeLyricTools();
    onClose?.();
    fn?.(id as number, true, preview);
  }

  function openAlbum(): void {
    closeAndNavigate(onOpenAlbum, album?.id, album);
  }

  function openArtist(): void {
    closeAndNavigate(onOpenArtist, firstArtist?.id, firstArtist);
  }

  // 接缝：下游 ArtistNames/SongContextStrip 收 SongId，上游 LyricsPageV2 透传的 router 回调收 number|null（在线 id 恒为 number）
  function handleOpenArtist(id: SongId): void {
    onOpenArtist?.(id as number | null);
  }


  let moreMenuItems = $derived(buildSurfaceMenu({
    layout: 'desktop', nested: false, hasTrack: !!player.id, liked: like.liked, likeBusy: like.busy, biliFavorite: like.bili,
    shareBusy: sharing.busy, canEditPlaylist: canEditOnlinePlaylist(player.currentTrack, player.id),
    hasAlbum: !!album?.id, hasArtist: !!firstArtist?.id,
    hasTranslation: lyricState.lyrics.some(line => line.translation), showTranslation: playerPresentation.showTranslation,
    disliked: discoveryPlayback.disliked,
    actions: {
      dislike: discoveryPlayback.canDislike ? () => { void discoveryPlayback.toggleDislike() } : undefined,
      like: like.toggle, queue: toggleLocalQueue ?? (() => {}), share: shareTrack,
      add: () => openMenuView('add'), remove: () => openMenuView('remove'),
      album: openAlbum, artist: openArtist, quality: () => openMenuView('quality'),
      translation: () => { playerPresentation.showTranslation = !playerPresentation.showTranslation },
      theme: () => openMenuView('theme'), comments: () => openContextPanel('comments'),
      songs: () => openContextPanel('songs'), playlists: () => openContextPanel('playlists'),
    },
  }));

</script>

<!-- PC Layout: Two Columns -->
<div class="ly-pc-player">
  <div class="ly-system-actions morph-in" style="--s:0.2;--d:0.55" aria-label="歌词页工具">
    <div class="ly-volume-control" class:open={showLyricsVolume} role="button" tabindex="0" aria-label="音量" aria-expanded={showLyricsVolume} onclick={(event) => { event.stopPropagation(); showLyricsVolume = !showLyricsVolume }} onkeydown={(event) => { if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); showLyricsVolume = !showLyricsVolume } }}>
      <span class="ly-volume-shell">
        <button class="ly-glass-icon-btn" type="button" onclick={(event) => { event.stopPropagation(); showLyricsVolume = !showLyricsVolume }} aria-label={showLyricsVolume ? '收起音量调节' : '展开音量调节'}>
          <Icon name={player.volume > 0 ? 'volume-full' : 'volume-off'} size={19} strokeWidth={2.2} />
        </button>
        {#if showLyricsVolume}
          <span class="ly-volume-track">
            <input type="range" min="0" max="1" step="0.01" value={player.volume} onclick={(event) => event.stopPropagation()} oninput={(event) => player.setVolume(event.currentTarget.value)} aria-label="音量" />
            <span class="ly-volume-fill" style={`width:${Math.round(player.volume * 100)}%`}></span>
          </span>
        {/if}
      </span>
    </div>
    <span class="ly-volume-shell ly-word-shell">
      <button class="ly-glass-icon-btn ly-word-btn" class:active={showLyricTools && menuView === 'lyrics'} type="button"
        aria-label="歌词设置" aria-haspopup="menu" aria-expanded={showLyricTools && menuView === 'lyrics'}
        onclick={(event) => { event.stopPropagation(); openLyricSettings() }}>词</button>
    </span>
  </div>

  <div class="ly-back-rail morph-in" style="--s:0.2;--d:0.55">
    <BackButton variant="capsule" label="返回" tone="overlay" onclick={() => onClose?.()} />
  </div>

  <PlayerCore desktop {lyricState} onOpenArtist={handleOpenArtist} onQueue={toggleLocalQueue} showQueue={showLocalQueue}>
    {#snippet trackActions()}
          <div class="ly-track-actions">
            <PlayerLikeButton liked={like.liked} busy={like.busy} mutating={like.mutating}
              bili={like.bili} label={like.label} onToggle={like.toggle} />
            <MoreButton class="ly-star-btn" overlay bind:element={menuAnchor} onOpen={toggleLyricTools} label="更多" popup="menu" controls={showLyricTools ? 'pc-lyric-menu' : undefined} open={showLyricTools} />
            <PlayerMoreMenu open={showLyricTools} desktopAnchor={menuAnchor} {menuWidth} bind:menuElement={menuEl}
              onClose={closeLyricTools} onDismiss={dismissMenu} sourceDetail={menuView === 'quality' || menuView === 'lyrics'} items={moreMenuItems} showItems={menuView === 'main'} message={menuFeedback.value}
              cover={player.cover ? coverUrl(player.cover, 96) : ''} title={player.title || ''} artist={player.artist || ''}>
              {#if menuView === 'quality' || menuView === 'lyrics'}
                <SourceSelectionPanel {lyricState} initialTab={menuView === 'lyrics' ? 'lyrics' : 'audio'} onToast={showMenuMessage} onBack={() => menuView = 'main'} />
              {/if}
              <div class="pc-more-quality" hidden={menuView !== 'theme'}>
                <button class="ly-song-menu-back" type="button" onclick={() => menuView = 'main'}><Icon name="chevron-left" size={16} /><span>播放器主题</span></button>
                {#each PLAYER_THEME_OPTIONS as option (option.value)}
                  <button type="button" role="menuitemradio" aria-checked={playerPresentation.theme === option.value} onclick={() => playerPresentation.theme = option.value}>
                    <Icon name={playerPresentation.theme === option.value ? 'check' : option.icon} size={16} /><span>{option.label}</span>
                  </button>
                {/each}
                <BackgroundSettings />
              </div>
              <div hidden={menuView !== 'add' && menuView !== 'remove'}>
                <SongPlaylistPanel active={menuView === 'add' || menuView === 'remove'} mode={menuView === 'remove' ? 'remove' : 'add'}
                  trackId={player.id ?? null} trackName={player.title} onBack={() => menuView = 'main'} onToast={showMenuMessage} />
              </div>
            </PlayerMoreMenu>
          </div>
    {/snippet}
    {#snippet contextActions()}
      <div class="morph-in" style="--s:0.2;--d:0.55">
        <SongContextStrip variant="desktop" activePanel={panelState.context} showCards={false} onActivePanelChange={panelState.setContext} onOpenArtist={handleOpenArtist} {onClose} />
      </div>
    {/snippet}
  </PlayerCore>

  <!-- PC Queue Panel -->
  {#if showLocalQueue}
    <div class="ly-local-queue" role="presentation" onclick={(e) => e.stopPropagation()}>
      <QueuePanel show={true} onClose={toggleLocalQueue} onOpenArtist={onOpenArtist} />
    </div>
  {/if}
</div>

{#if like.biliTarget}<BiliFavoritePicker {...like.biliTarget} onClose={like.closeBili} />{/if}

<style>
  .pc-more-quality:not([hidden]) { display: flex; flex-direction: column; }
  .pc-more-quality button { display: flex; align-items: center; gap: 12px; min-height: 44px; padding: 10px 20px; color: inherit; text-align: left; background: transparent; }
  .pc-more-quality button:hover, .pc-more-quality button:focus-visible { background: var(--bg-hover); }
  .pc-more-quality button :global(svg) { flex: 0 0 20px; color: var(--text-secondary); }
</style>
