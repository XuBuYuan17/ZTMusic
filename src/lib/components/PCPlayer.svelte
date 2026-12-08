<script lang="ts">
  import { tick } from 'svelte';
  import type { SongId } from '../types/music.ts';
  import { player } from '../stores/player.svelte.ts';
  import { discoveryPlayback } from '../stores/discovery-playback.svelte.ts';
  import { auth } from '../stores/auth.svelte.ts';
  import { toast } from '../stores/toast.svelte.ts';
  import { coverUrl } from '../utils/image.ts';
  import { useSurfaceLyrics } from '../composables/surface-lyrics.svelte.ts';
  import { useSurfaceShare } from '../composables/useSurfaceShare.svelte.ts';
  import { buildSurfaceMenu, canEditOnlinePlaylist, surfaceTrackInfo } from '../player/player-surface-model.ts';
  import { useLike } from '../composables/useLike.svelte.ts';
  import { PLAYER_THEME_OPTIONS, playerPresentation } from '../stores/player-presentation.svelte.ts';
  import QueuePanel from './QueuePanel.svelte';
  import PlayerMoreMenu from './PlayerMoreMenu.svelte';
  import PlayerCore from './PlayerCore.svelte';
  import BiliFavoritePicker from './BiliFavoritePicker.svelte';
  import BackgroundSettings from '../player-background/BackgroundSettings.svelte';
  import SourceSelectionPanel from './SourceSelectionPanel.svelte';
  import SongContextStrip from './SongContextStrip.svelte';
  import SongPlaylistPanel from './SongPlaylistPanel.svelte';
  import Icon from './ui/Icon.svelte';
  import MoreButton from './ui/MoreButton.svelte';
  import BackButton from './ui/BackButton.svelte';
  import { playerMorph } from '../stores/player-morph.svelte.ts';

  type ContextPanel = 'songs' | 'playlists' | 'comments';
  type MenuView = 'main' | 'add' | 'remove' | 'quality' | 'theme' | 'lyrics';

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
  let contextPanelRequest = $state<ContextPanel | null>(null);
  let showLyricsVolume = $state(false);
  let showLyricTools = $state(false);
  let menuView = $state<MenuView>('main');
  let menuWidth = $derived(menuView === 'main' ? 240 : (menuView === 'quality' || menuView === 'lyrics' ? 560 : 300));
  let menuMessage = $state('');
  const sharing = useSurfaceShare(showMenuMessage);
  let menuAnchor = $state<HTMLButtonElement | null>(null);
  let menuEl = $state<HTMLDivElement | null>(null);
  let messageTimer: ReturnType<typeof setTimeout> | undefined;

  $effect(() => {
    void player.id;
    void playerMorph.phase;
    closeLyricTools();
  });
  $effect(() => () => clearTimeout(messageTimer));

  // 切视图会卸载刚点的那颗按钮，焦点掉到 <body>，lyricMenu 的方向键就找不到落点了。
  // 切完送回菜单里第一个「看得见」的可点项，不用先按 Tab 也能继续用方向键。
  // 必须按可见性过滤：两个子面板是 hidden 常驻的，不过滤会命中隐藏面板里的按钮
  // ponytail: 回主菜单时落点是第一项而不是刚才那颗按钮 —— {#if} 会重建按钮节点，
  // 存旧引用没意义。真要精确还原得给按钮加 data-menu 标记再按名查找
  $effect(() => {
    void menuView;
    if (!showLyricTools) return;
    tick().then(() => {
      const items = [...(menuEl?.querySelectorAll<HTMLButtonElement>('button:not(:disabled)') ?? [])];
      items.find(el => el.getClientRects().length > 0)?.focus({ preventScroll: true });
    });
  });

  function closeLyricTools(): void {
    showLyricTools = false;
    menuView = 'main';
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
    menuView = view;
  }

  function openContextPanel(type: ContextPanel): void {
    contextPanelRequest = type;
    closeLyricTools();
  }

  function toggleLyricTools(): void {
    menuAnchor?.focus({ preventScroll: true });
    menuMessage = '';
    menuView = 'main';
    showLyricTools = !showLyricTools;
  }

  /** 「词」胶囊：直接打开歌词设置（匹配 / 来源 / 时间轴校准 / 导入） */
  function openLyricSettings(): void {
    menuAnchor?.focus({ preventScroll: true });
    menuMessage = '';
    menuView = 'lyrics';
    showLyricTools = true;
  }

  function showMenuMessage(text: string): void {
    menuMessage = text;
    clearTimeout(messageTimer);
    messageTimer = setTimeout(() => {
      if (menuMessage === text) menuMessage = '';
    }, 1600);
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
            <button class="ly-star-btn" class:active={like.liked} class:like-pop={like.mutating && like.liked} onclick={like.toggle} disabled={like.busy} aria-label={like.label} aria-pressed={like.bili ? undefined : like.liked}>
              {#if like.bili}<Icon name="folder" size={16} />
              {:else if like.liked}
                <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor"><path d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"/></svg>
              {:else}
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.5"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 1 0-7.78 7.78L12 21.23l8.84-8.84a5.5 5.5 0 0 0 0-7.78z"/></svg>
              {/if}
            </button>
            <MoreButton class="ly-star-btn" overlay bind:element={menuAnchor} onOpen={toggleLyricTools} label="更多" popup="menu" controls={showLyricTools ? 'pc-lyric-menu' : undefined} open={showLyricTools} />
            <PlayerMoreMenu open={showLyricTools} desktopAnchor={menuAnchor} {menuWidth} bind:menuElement={menuEl}
              onClose={closeLyricTools} onDismiss={dismissMenu} sourceDetail={menuView === 'quality' || menuView === 'lyrics'} items={moreMenuItems} showItems={menuView === 'main'} message={menuMessage}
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
        <SongContextStrip variant="desktop" activePanel={contextPanelRequest} showCards={false} onActivePanelChange={(value) => { contextPanelRequest = value }} onOpenArtist={handleOpenArtist} {onClose} />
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
  .like-pop :global(svg) { animation: like-pop 260ms cubic-bezier(.2,.85,.35,1); }
  @keyframes like-pop { 0% { scale: .85; } 48% { scale: 1.18; } 100% { scale: 1; } }
  @media (prefers-reduced-motion: reduce) { .like-pop :global(svg) { animation: none; } }

  .pc-more-quality:not([hidden]) { display: flex; flex-direction: column; }
  .pc-more-quality button { display: flex; align-items: center; gap: 12px; min-height: 44px; padding: 10px 20px; color: inherit; text-align: left; background: transparent; }
  .pc-more-quality button:hover, .pc-more-quality button:focus-visible { background: var(--bg-hover); }
  .pc-more-quality button :global(svg) { flex: 0 0 20px; color: var(--text-secondary); }
</style>
