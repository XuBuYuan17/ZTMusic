<script lang="ts">
  import type { Snippet } from 'svelte'
  import type { CompactTrack } from '../player/queue.ts'
  import type { SongId } from '../types/music.ts'
  import type { useLyrics } from '../composables/useLyrics.svelte.ts'
  import { trackIdentity } from '../player/track-identity.ts'
  import { player } from '../stores/player.svelte.ts'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { closeDrag } from '../app/close-drag.ts'
  import { playerSurfaceGesture } from '../player-motion/gesture.ts'
  import { surfaceTrackInfo } from '../player/player-surface-model.ts'
  import { coverUrl } from '../utils/image.ts'
  import { useLayoutSurface } from '../app/layout-surface.ts'
  const layoutSurface = useLayoutSurface()
  const mobile = $derived(layoutSurface() === 'mobile')
  import { playbackQualityLabel } from '../utils/audio-quality.ts'
  import PlayerArtwork from './PlayerArtwork.svelte'
  import PlayerLyrics from './PlayerLyrics.svelte'
  import PlaybackControls from './PlaybackControls.svelte'
  import ProgressBar from './ProgressBar.svelte'
  import StartupArtwork from './StartupArtwork.svelte'
  import ArtistNames from './ArtistNames.svelte'
  import Icon from './ui/Icon.svelte'
  import { openArtistRef } from '../app/nav-refs.ts'

  let { desktop = false, lyricsMode = false, initialTrack = null, lyricState, onCoverClick,
    coverGesture, onOpenArtist = openArtistRef, onQueue, showQueue = false, trackActions }: {
    desktop?: boolean; lyricsMode?: boolean; initialTrack?: CompactTrack | null
    lyricState: ReturnType<typeof useLyrics>; onCoverClick?: () => void
    coverGesture?: Parameters<typeof playerSurfaceGesture>[1]
    onOpenArtist?: (id: SongId) => void; onQueue?: () => void; showQueue?: boolean
    trackActions?: Snippet
  } = $props()
  const track = $derived(player.currentTrack || initialTrack)
  const info = $derived(surfaceTrackInfo(track))
  const cover = $derived(player.cover || initialTrack?.picUrl || '')
  const title = $derived(player.title || initialTrack?.name || '未在播放')
  const duration = $derived(player.duration || (initialTrack?.dt || 0) / 1000)
  const vinyl = $derived(playerPresentation.theme === 'vinyl')
  const qualityLabel = $derived.by(() => {
    if (!desktop) return ''
    void player.loading
    void player.preferredLevel
    return playbackQualityLabel(player._firstUrlLevel, player.currentTrack)
  })
  function desktopDrag(node: HTMLElement, enabled: boolean) {
    let action = enabled ? closeDrag(node) : undefined
    return { update(next: boolean) { action?.destroy(); action = next ? closeDrag(node) : undefined }, destroy() { action?.destroy() } }
  }
</script>

<!-- One artwork, metadata, controls and lyrics tree; classes select the layout. -->
<div class:ly-left={desktop} class:surface-mobile-group={!desktop} use:desktopDrag={desktop}>
  <div class:ly-left-cover={desktop} class:surface-mobile-group={!desktop}>
    <div class:ly-cover-wrap={desktop} class:am-flying-cover={!desktop}
      class:vinyl-theme={desktop && vinyl} class:playing={desktop && player.playing}
      role={desktop ? 'presentation' : 'button'} tabindex={desktop ? undefined : 0}
      aria-label={desktop ? undefined : '切换封面与歌词，左右滑动切歌'}
      onclick={onCoverClick} onkeydown={(e) => { if (!desktop && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); onCoverClick?.() } }}
      use:playerSurfaceGesture={coverGesture || {}}>
      {#if !cover}
        {#if desktop}<span class="ly-cover ly-cover-placeholder"><Icon name="music" size={64} /></span>{:else}<StartupArtwork />{/if}
      {:else}
        {#if !desktop}
          {#if vinyl}{#key track?.id ?? cover}<div class="am-record-change" aria-hidden="true"><div class="am-record"><img src={coverUrl(cover, 300)} alt="" draggable="false" referrerpolicy="no-referrer" decoding="async" /></div></div>{/key}{/if}
          {#if !mobile && vinyl}
            <img draggable="false" class="am-vinyl-label" src={coverUrl(cover, 300)} alt="" referrerpolicy="no-referrer" onerror={(event) => event.currentTarget.setAttribute('hidden', '')} onload={(event) => event.currentTarget.removeAttribute('hidden')} decoding="async" />
          {/if}
        {/if}
        <PlayerArtwork class={desktop ? 'ly-cover' : 'am-flying-cover-img'} source={cover} size={desktop ? 600 : 400} hideOnError={!desktop} />
      {/if}
    </div>
    <div class:ly-track-wrap={desktop} class:am-track-info={!desktop && !lyricsMode} class:am-corner-info={!desktop && lyricsMode} data-surface-track-info>
      {#if desktop}
        <div class="ly-track-head">
          <div class="ly-track-copy">
            <div class="ly-track-title">{title}</div>
            <div class="ly-track-sub">
              <div class="ly-track-info">
                <span class="ly-artist"><ArtistNames artists={info.artists} {onOpenArtist} fallback={player.artist || ''} /></span>
                {#if player.artist && info.album?.name}<span class="ly-sep">—</span>{/if}
                <span class="ly-album">{info.album?.name || player.title || ''}</span>
              </div>
            </div>
          </div>
          {#if trackActions}<div class="ly-track-actions">{@render trackActions()}</div>{/if}
        </div>
      {:else}
        <div class="surface-mobile-group">
          <div class:am-track-title={!lyricsMode} class:am-corner-title={lyricsMode}>{title}</div>
        </div>
        <div class="surface-mobile-group">
          <div class:am-track-artist={!lyricsMode} class:am-corner-artist={lyricsMode}>
            <ArtistNames artists={info.artists} {onOpenArtist} fallback={player.artist || ''} />
          </div>
        </div>
        {#if trackActions}{@render trackActions()}{/if}
      {/if}
    </div>
    <div class:ly-left-controls={desktop} class:am-bottom-controls={!desktop} inert={!desktop && lyricsMode} aria-hidden={!desktop && lyricsMode}>
      <div class:morph-in={desktop} class:am-bottom-progress={!desktop} style="--s:0.2;--d:0.55">
        <ProgressBar variant={desktop ? 'desktop' : 'mobile'} currentTime={initialTrack && !player.id ? 0 : player.currentTime} {duration} playing={player.playing} remaining trackKey={trackIdentity(player.currentTrack) ?? String(player.id)} disabled={!player.id} qualityLabel={desktop ? qualityLabel : ''} onseek={(t) => player.seek(t)} />
      </div>
      <div class:morph-in={desktop} class:surface-mobile-group={!desktop} style="--s:0.2;--d:0.55">
        <PlaybackControls variant={desktop ? 'lyrics' : 'mobile'} mode={player.mode} playing={player.playing} disabled={!player.id}
          loading={player.loading && !player.playing} error={player.error || ''}
          playDisabled={!player.id && !initialTrack}
          showQueueButton={!desktop}
          onmodechange={(mode) => player.setMode(mode)} onprev={() => player.prev()} onnext={() => player.next()}
          onplaypause={() => { if (player.id && player.error) player.retryPlayback(); else if (player.id) player.togglePlay(); else if (initialTrack) player.playTrack(initialTrack, 0); else if (desktop) player.togglePlay() }}
          onqueue={onQueue} {showQueue} />
      </div>
    </div>
  </div>
</div>
<div class:ly-right={desktop} class:surface-mobile-group={!desktop}>
  <div class:ly-right-panel={desktop} class:surface-mobile-group={!desktop}>
    <PlayerLyrics active={desktop || lyricsMode} layout={desktop ? 'desktop' : 'mobile'} {lyricState} />
  </div>
</div>

<style>
  /* ---- Flying Cover ---- */
  .am-flying-cover {
    position: absolute;
    z-index: 10;
    border-radius: var(--radius-lg);
    overflow: hidden;
    box-shadow: none;
    cursor: pointer;
    transition: transform .45s ease, opacity .45s ease, border-radius .45s ease;
    -webkit-tap-highlight-color: transparent;
    top: calc(50% - var(--am-cover-half) - var(--am-cover-lift));
    left: calc(50% - var(--am-cover-half));
    width: var(--am-cover-size);
    height: var(--am-cover-size); aspect-ratio: 1;
  }

  :global(.vinyl-theme) .am-flying-cover {
    top: calc(50% - var(--am-cover-half) - var(--am-cover-lift));
    left: calc(50% - var(--am-cover-half));
    width: var(--am-cover-size);
    height: var(--am-cover-size);
    overflow: visible;
    border-radius: var(--radius-lg);
    box-shadow: none;
  }

  :global(.vinyl-theme) .am-flying-cover::before {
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
    box-shadow: inset 0 0 0 1px rgba(255,255,255,0.08), inset 0 0 46px rgba(0,0,0,0.76);
    animation: vinyl-spin 14s linear infinite;
  }

  :global(.vinyl-theme) .am-flying-cover::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: 3;
    border-radius: var(--radius-lg);
    box-shadow: inset 0 1px 0 rgba(255,255,255,0.22), inset 0 -28px 44px rgba(0,0,0,0.16);
    pointer-events: none;
  }

  :global(.vinyl-theme) .am-flying-cover::before,
  :global(.vinyl-theme) .am-vinyl-label {
    animation-play-state: paused;
  }

  :global(.vinyl-theme.playing) .am-flying-cover::before,
  :global(.vinyl-theme.playing) .am-vinyl-label {
    animation-play-state: running;
  }

  @keyframes vinyl-spin {
    to { transform: rotate(360deg); }
  }

  :global(html:not(.mobile-runtime)) .am-flying-cover:active {
    transform: scale(0.96) !important;
  }
  :global(.lyrics-mode) .am-flying-cover {
    top: calc(38px + env(safe-area-inset-top));
    left: 18px;
    width: 62px;
    height: 62px;
    border-radius: var(--radius-md);
  }

  :global(.lyrics-mode.vinyl-theme) .am-flying-cover {
    overflow: hidden;
    border-radius: var(--radius-md);
    box-shadow: none;
  }

  :global(.lyrics-mode.vinyl-theme) .am-flying-cover::before,
  :global(.lyrics-mode.vinyl-theme) .am-flying-cover::after {
    display: none;
  }
  .am-flying-cover {
    opacity: 0;
    transform: scale(0.85);
  }
  :global(.entered) .am-flying-cover {
    opacity: 1;
    transform: scale(1);
  }
  :global(.closing) .am-flying-cover {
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

  :global(.vinyl-theme) .am-flying-cover :global(.am-flying-cover-img) {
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

  :global(.vinyl-theme) .am-vinyl-label {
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

  :global(.lyrics-mode.vinyl-theme) .am-flying-cover :global(.am-flying-cover-img) {
    position: static;
    width: 100%;
    height: 100%;
    border-radius: 0;
    box-shadow: none;
  }

  .am-flying-cover :global(img[hidden]) { display: none !important; }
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
  :global(.entered) .am-track-info {
    opacity: 1;
    transform: translateY(0);
  }
  :global(.lyrics-mode) .am-track-info {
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
  :global(.lyrics-mode) .am-corner-info {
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
  :global(.entered) .am-bottom-controls {
    opacity: 1;
    transform: translateY(0);
  }
  :global(.lyrics-mode) .am-bottom-controls {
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

    :global(.vinyl-theme) .am-flying-cover::before,
    :global(.vinyl-theme) .am-vinyl-label {
      animation: none;
    }
  }

  .surface-mobile-group { display: contents; }
</style>
