<script lang="ts">
  import { tick } from 'svelte';
  import { reducedMotion } from '../app/desktop-motion.ts';
  import type { DisplayLyricLine } from '../services/lyrics-loader.ts';
  import { player } from '../stores/player.svelte.ts';
  import type { useLyrics } from '../composables/useLyrics.svelte.ts';
  import { playerPresentation } from '../stores/player-presentation.svelte.ts';
  import { cancelLyricScroll, scrollLyricIntoView } from '../utils/scroll-lyric.ts';
  import { mobilePlayerTiming } from '../app/mobile-player-motion.ts';
  import LyricWords from './LyricWords.svelte';

  let { active = false, layout = 'mobile', lyricState }: {
    active?: boolean;
    layout?: 'mobile' | 'desktop';
    lyricState: ReturnType<typeof useLyrics>;
  } = $props();
  let desktop = $derived(layout === 'desktop');
  let selector = $derived(desktop ? '.ly-line' : '.am-lyric-line');
  let ratio = $derived(desktop ? 0.32 : 0.25);

  function formatClock(value: unknown): string {
    const seconds = Math.max(0, Math.floor(Number(value) || 0));
    return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
  }
  function jumpToLine(line: DisplayLyricLine, index: number): void {
    const target = Number(line.time);
    if (!player.duration || !Number.isFinite(target)) return;
    player.seek(Math.max(0, Math.min(player.duration, target)));
    resumeFollow();
    if (desktop && lyricsEl) {
      hasPositionedActiveLyrics = true;
      void tick().then(() => {
        if (lyricsEl) scrollLyricIntoView(lyricsEl, index, '.ly-line', ratio, reducedMotion() ? 'instant' : 'smooth');
      });
    }
  }

  let lyricsEl = $state<HTMLElement | null>(null);
  let hasPositionedActiveLyrics = false;
  let introSettlesAt = 0;
  let browsing = $state(false);
  let startY: number | null = null;
  let resumeTimer: ReturnType<typeof setTimeout> | null = null;
  function clearResumeTimer() {
    if (resumeTimer) { clearTimeout(resumeTimer); resumeTimer = null; }
  }
  function targetIndex(): number {
    const count = lyricState.lyrics.length;
    if (!count) return -1;
    const highlighted = lyricState.highlightIndex;
    return highlighted < 0 ? 0 : Math.min(highlighted, count - 1);
  }
  function suspendFollow() {
    if (!active) return;
    browsing = true;
    if (lyricsEl) cancelLyricScroll(lyricsEl);
    clearResumeTimer();
    resumeTimer = setTimeout(() => { resumeTimer = null; resumeFollow(); }, 1500);
  }
  function resumeFollow() { clearResumeTimer(); browsing = false; }
  $effect(() => { player.id; player.currentTrack?.source; active; clearResumeTimer(); browsing = false; });
  $effect(() => () => clearResumeTimer());
  function browseGesture(node: HTMLElement) {
    const down = (e: PointerEvent) => { if (e.isPrimary) startY = e.clientY; };
    const move = (e: PointerEvent) => { if (startY !== null && Math.abs(e.clientY - startY) > 8) suspendFollow(); };
    const end = () => { startY = null; };
    const key = (e: KeyboardEvent) => { if (['ArrowUp','ArrowDown','PageUp','PageDown','Home','End'].includes(e.key)) suspendFollow(); };
    node.addEventListener('wheel', suspendFollow, { passive: true });
    node.addEventListener('pointerdown', down);
    node.addEventListener('pointermove', move);
    const touchMove = () => suspendFollow();
    node.addEventListener('touchmove', touchMove, { passive: true });
    node.addEventListener('pointerup', end);
    node.addEventListener('pointercancel', end);
    node.addEventListener('pointerleave', end);
    node.addEventListener('keydown', key);
    return { destroy() {
      node.removeEventListener('wheel', suspendFollow);
      node.removeEventListener('pointerdown', down);
      node.removeEventListener('pointermove', move);
      node.removeEventListener('touchmove', touchMove);
      node.removeEventListener('pointerup', end);
      node.removeEventListener('pointercancel', end);
      node.removeEventListener('pointerleave', end);
      node.removeEventListener('keydown', key);
    } };
  }

  // The cover/lyrics transition is composed of GPU transforms. During its
  // damped tail, keep scrollTop stationary so the visual rise stays smooth.
  // Once the artwork settles, subsequent lyric changes scroll naturally.
  $effect(() => {
    if (!active || !lyricsEl) {
      hasPositionedActiveLyrics = false;
      introSettlesAt = 0;
      if (lyricsEl) cancelLyricScroll(lyricsEl);
      return;
    }
    if (browsing) return;
    void playerPresentation.showTranslation;
    const index = targetIndex();
    if (index < 0) return;
    const node = lyricsEl;
    const lineSelector = selector;
    const anchor = ratio;
    const firstPosition = !hasPositionedActiveLyrics;
    if (firstPosition) introSettlesAt = performance.now() + (desktop ? 0 : mobilePlayerTiming.enterDuration);
    const behavior = reducedMotion() || firstPosition || performance.now() < introSettlesAt ? 'instant' : 'smooth';
    hasPositionedActiveLyrics = true;
    if (desktop) {
      let cancelled = false;
      void tick().then(() => { if (!cancelled) scrollLyricIntoView(node, index, lineSelector, anchor, behavior); });
      return () => { cancelled = true; cancelLyricScroll(node); };
    }
    scrollLyricIntoView(node, index, lineSelector, anchor, behavior);
  });

  // Desktop text reflows when the window is resized; preserve its current anchor.
  $effect(() => {
    if (!desktop || !active || !lyricsEl) return;
    const node = lyricsEl;
    const observer = new ResizeObserver(() => { if (!browsing) scrollLyricIntoView(node, targetIndex(), '.ly-line', 0.32, 'instant'); });
    observer.observe(node);
    return () => observer.disconnect();
  });
  $effect(() => { const node = lyricsEl; return () => { if (node) cancelLyricScroll(node); }; });
</script>

{#snippet lyricLine(line: DisplayLyricLine, i: number)}
  <button class:am-lyric-line={!desktop} class:ly-line={desktop} class:active={i === lyricState.highlightIndex}
    class:before={!desktop && i < lyricState.highlightIndex} class:sung={desktop && i < lyricState.highlightIndex}
    style:--distance={desktop ? Math.min(4, Math.abs(i - lyricState.highlightIndex)) : undefined}
    aria-current={i === lyricState.highlightIndex ? 'true' : undefined}
    onclick={() => jumpToLine(line, i)}>
    <span class:am-lyric-text={!desktop} class:ly-line-text={desktop}>
      {#if active && i === lyricState.highlightIndex && line.words?.length}
        <LyricWords words={line.words} />
      {:else}{line.text || '...'}{/if}
    </span>
    {#if playerPresentation.showTranslation && line.translation}
      <span class:am-lyric-trans={!desktop} class:ly-line-trans={desktop}>{line.translation}</span>
    {/if}
    {#if desktop}
      <span class="ly-line-time" aria-hidden="true">{formatClock(line.time)}</span>
    {/if}
  </button>
{/snippet}

<!-- Lyrics area -->
<div inert={!active} aria-hidden={!active} class:am-lyrics-area={!desktop} class:ly-lyrics-scroll={desktop}
  class:empty={desktop && (lyricState.loading || !lyricState.lyrics.length)} bind:this={lyricsEl} use:browseGesture
  aria-live={desktop ? undefined : "polite"} aria-atomic={desktop ? undefined : "false"}>
  <div class:am-lyrics-inner={!desktop} class:ly-lyrics-inner={desktop}>
    {#if lyricState.loading}
      <div class:am-no-lyric={!desktop} class:ly-no-lyric={desktop} aria-busy="true">歌词加载中…</div>
    {:else if lyricState.lyrics.length > 0}
      {#each lyricState.lyrics as line, i}
        {@render lyricLine(line, i)}
      {/each}
    {:else}
      <div class:am-no-lyric={!desktop} class:ly-no-lyric={desktop}>暂无歌词</div>
    {/if}
    {#if lyricState.sourceLabel && (lyricState.source !== 'netease' || lyricState.manual)}
      <p class:am-lyric-source={!desktop} class:ly-lyric-source={desktop}>歌词来源：{lyricState.sourceLabel}{lyricState.manual ? ' · 手动匹配' : ''}</p>
    {/if}
  </div>
</div>
<!-- Gradient overlays replace mask-image for better mobile performance -->
{#if !desktop}
  <div class="am-lyrics-fade-bottom"></div>
{/if}

<style>
  .ly-lyric-source { margin: 0; padding: 10px 0 4px; color: var(--text-tertiary); font-size: 12px; text-align: center; }
  .am-lyrics-area {
    position: absolute;
    top: calc(134px + env(safe-area-inset-top));
    bottom: 0;
    left: 0;
    right: 0;
    z-index: 5;
    overflow-y: auto;
    overflow-x: hidden;
    -webkit-overflow-scrolling: touch;
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.3s ease;
    /* Removed mask-image for performance — using padding + overflow instead */
    padding-top: 26px;
    padding-bottom: 96px;
  }
  :global(.lyrics-mode) .am-lyrics-area {
    opacity: 1;
    pointer-events: auto;
  }
  .am-lyrics-area::-webkit-scrollbar { display: none; }

  /* Gradient fade overlays — GPU-friendly alternative to mask-image */
  .am-lyrics-fade-bottom {
    content: '';
    position: absolute;
    left: 0;
    right: 0;
    height: 96px;
    z-index: 6;
    pointer-events: none;
  }
  .am-lyrics-fade-bottom {
    bottom: -40px;
    background: linear-gradient(to top, rgba(0,0,0,0.38) 0%, transparent 100%);
  }

  .am-lyrics-inner {
    display: flex;
    flex-direction: column;
    justify-content: flex-start;
    min-height: 100%;
    padding: 20px 28px;
  }

  .am-lyric-line {
    display: block;
    width: 100%;
    text-align: left;
    background: none;
    border: none;
    padding: 10px 0;
    cursor: pointer;
    transition: transform 0.25s ease, opacity 0.25s ease;
    outline: none;
    -webkit-tap-highlight-color: transparent;
  }
  .am-lyric-text {
    display: block;
    font-size: 20px;
    font-weight: 500;
    color: rgba(255,255,255,0.3);
    line-height: 1.6;
    transition: color 0.3s ease;
  }
  .am-lyric-line.before .am-lyric-text {
    color: rgba(255,255,255,0.6);
  }
  .am-lyric-line.active .am-lyric-text {
    font-weight: 700;
    color: #fff;
    font-size: 20px;
  }
  .am-lyric-trans {
    display: block;
    font-size: 13px;
    font-weight: 400;
    color: rgba(255,255,255,0.25);
    margin-top: 4px;
    transition: color 0.3s ease;
  }
  .am-lyric-line.active .am-lyric-trans {
    color: rgba(255,255,255,0.5);
  }
  .am-lyric-source {
    margin: 8px 0 0;
    font-size: 12px;
    color: rgba(255,255,255,0.3);
  }
  .am-no-lyric {
    font-size: 15px;
    color: rgba(255,255,255,0.3);
    text-align: center;
    padding: 40px 0;
  }

  @media (prefers-reduced-motion: reduce) {
    .am-lyrics-area,
    .am-lyric-line,
    .am-lyric-text {
      transition-duration: 0.01ms;
    }
  }
</style>
