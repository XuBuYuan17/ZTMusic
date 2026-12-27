<script lang="ts">
  import { onDestroy, tick } from 'svelte';
  import { reducedMotion } from '../app/desktop-motion.ts';
  import { interpolatePlaybackTime } from '../player/progress-motion.ts';
  import { buildLyricNodes, findActiveNodeIndex, intervalTargetExpanded, LYRIC_LOOKAHEAD_SECONDS, type LyricNode } from '../player/lyric-timeline.ts';
  import { LyricSpringEngine, integrateInertia, rubberBand } from '../player/lyric-spring.ts';
  import { applyRowVisualTargets, formatLyricClock, renderIntervalDots, renderRowTransforms } from '../player/lyric-render.ts';
  import { player } from '../stores/player.svelte.ts';
  import type { useLyrics } from '../composables/useLyrics.svelte.ts';
  import { playerPresentation } from '../stores/player-presentation.svelte.ts';
  import { isHibernated, onHibernationChange } from '../app/idle-hibernation.ts';
  import { getSetting } from '../utils/settings.ts'
  import { PLAYBACK } from '../utils/constants.ts'
  let { active = false, layout = 'mobile', lyricState }: {
    active?: boolean;
    layout?: 'mobile' | 'desktop';
    lyricState: ReturnType<typeof useLyrics>;
  } = $props();
  let desktop = $derived(layout === 'desktop');
  let timelineNodes = $derived(buildLyricNodes(lyricState.lyrics));
  let hasLyrics = $derived(!lyricState.loading && timelineNodes.length > 0);
  let viewportEl = $state<HTMLElement | null>(null);
  let activeIndex = $state(0);
  let scanning = $state(false);
  function makeEngine(): LyricSpringEngine {
    const isDesktop = layout === 'desktop';
    return new LyricSpringEngine({ anchorRatio: isDesktop ? 0.31 : 0.30, intervalHeight: isDesktop ? 58 : 50, rowGap: isDesktop ? 14 : 10 });
  }
  const engine = makeEngine();
  let currentNodes: LyricNode[] = [];
  let rowEls: Array<HTMLElement | undefined> = [];
  let dotEls: Array<Array<HTMLElement | undefined> | undefined> = [];
  let lastTransforms: string[] = [];
  let raf = 0, lastFrameAt = 0, timelineToken = 0, intervalLive = false, lastDotPaint = 0;
  let lastWidth = -1, lastHeight = -1, baseTime = 0, baseAt = 0;
  let manualOffset = 0, manualVelocity = 0;
  let returning = false, touching = false;
  let touchId: number | null = null;
  let touchY = 0, touchAt = 0, touchMoved = false, suppressClickUntil = 0;
  const LYRIC_TOUCH_SLOP = 8;
  let returnTimer: ReturnType<typeof setTimeout> | null = null;
  function clampIndex(index: number, count: number): number { return count <= 0 ? 0 : index < 0 ? 0 : Math.min(index, count - 1); }
  function visualTimeAt(now: number): number {
    return interpolatePlaybackTime(baseTime, now - baseAt, player.playing, Number(player.duration));
  }
  function visualTimeNow(now = performance.now()): number { return visualTimeAt(now) + LYRIC_LOOKAHEAD_SECONDS; }
  function stopLoop(): void {
    if (raf) { cancelAnimationFrame(raf); raf = 0; }
    lastFrameAt = 0;
  }
  function wake(now = performance.now()): void {
    if (!active || !hasLyrics || !viewportEl || raf || isHibernated()) return;
    engine.begin(now);
    lastFrameAt = now;
    raf = requestAnimationFrame(frame);
  }
  function clearReturnTimer(): void { if (returnTimer !== null) { clearTimeout(returnTimer); returnTimer = null; } }
  function scheduleReturn(): void {
    clearReturnTimer();
    returnTimer = setTimeout(() => {
      returnTimer = null;
      if (touching) return;
      if (Math.abs(manualOffset) > 0.5 || Math.abs(manualVelocity) > 0.5) {
        returning = true;
        wake(performance.now());
      } else {
        manualOffset = 0;
        manualVelocity = 0;
        returning = false;
        scanning = false;
      }
    }, 2500);
  }
  function beginManual(): void { returning = false; clearReturnTimer(); scanning = true; wake(performance.now()); }
  function measureRows(): boolean {
    const viewport = viewportEl;
    if (!viewport) return false;
    const width = viewport.clientWidth;
    const height = viewport.clientHeight;
    if (width <= 0 || height <= 0) return false;
    const heights: number[] = [];
    for (let i = 0; i < currentNodes.length; i++) {
      const node = currentNodes[i]!;
      const el = rowEls[i];
      heights[i] = node.kind === 'line' && el ? el.offsetHeight : 0;
    }
    engine.setViewportHeight(height);
    engine.setLineHeights(heights);
    lastWidth = width;
    lastHeight = height;
    return true;
  }
  function syncIntervalTargets(time: number): void {
    for (let i = 0; i < currentNodes.length; i++) {
      const node = currentNodes[i]!;
      if (node.kind === 'interval') {
        engine.setIntervalTargetHeight(i, intervalTargetExpanded(node, time) ? engine.intervalHeight : 0);
      }
    }
  }
  function applyRowTargets(index: number): void { applyRowVisualTargets(rowEls, currentNodes, index, desktop, reducedMotion(), desktop && getSetting('lyrics_text_blur_effect') !== 'false'); }
  function renderRows(): void { renderRowTransforms(rowEls, engine.rows, currentNodes, manualOffset, lastTransforms, engine.viewportHeight); }
  function renderIntervals(time: number, now: number): boolean { return renderIntervalDots(dotEls, currentNodes, time, now); }
  function applyTimeline(list: LyricNode[]): void {
    if (!viewportEl) return;
    currentNodes = list;
    lastTransforms = [];
    lastWidth = -1;
    lastHeight = -1;
    engine.reset(list.map(node => node.kind));
    measureRows();
    const now = performance.now();
    const time = visualTimeNow(now);
    const index = clampIndex(findActiveNodeIndex(list, time), list.length);
    activeIndex = index;
    syncIntervalTargets(time);
    engine.setActive(index, now, true);
    applyRowTargets(index);
    manualOffset = 0;
    manualVelocity = 0;
    returning = false;
    touching = false;
    scanning = false;
    renderRows();
    renderIntervals(time, now);
    if (player.playing) wake(now);
  }
  function updateManual(dt: number): void {
    if (touching) return;
    if (Math.abs(manualVelocity) > 0.01) {
      const bounds = engine.getManualBounds();
      const [nextOffset, nextVelocity] = integrateInertia(manualOffset, manualVelocity, dt);
      manualOffset = rubberBand(nextOffset, bounds.min, bounds.max);
      manualVelocity = Math.abs(nextVelocity) < 2 ? 0 : nextVelocity;
    }
    if (returning) {
      manualOffset *= Math.exp(-dt * 8);
      if (Math.abs(manualOffset) < 0.25) {
        manualOffset = 0;
        manualVelocity = 0;
        returning = false;
        scanning = false;
      }
    }
  }
  function frame(now: number): void {
    raf = 0;
    if (!active || !viewportEl || !currentNodes.length) return;
    if (isHibernated()) { lastFrameAt = 0; return; }
    const time = visualTimeNow(now);
    syncIntervalTargets(time);
    const next = clampIndex(findActiveNodeIndex(currentNodes, time), currentNodes.length);
    const lineChanged = next !== activeIndex;
    if (lineChanged) {
      activeIndex = next;
      engine.setActive(next, now, reducedMotion());
      applyRowTargets(next);
    }
    const dt = lastFrameAt > 0 ? Math.min(0.064, Math.max(0, (now - lastFrameAt) / 1000)) : 0;
    lastFrameAt = now;
    updateManual(dt);
    const settled = engine.step(now);
    const manualBusy = touching || Math.abs(manualVelocity) > 0.01 || returning;
    // 静止时跳过整棵歌词的 O(n) 遍历与 style 写入：逐帧写 transform 会连带 backdrop 层每帧重光栅
    const moving = lineChanged || manualBusy || !settled;
    if (moving) renderRows();
    if (!moving && !intervalLive) intervalLive = false; else if (now - lastDotPaint >= PLAYBACK.LYRIC_DOT_INTERVAL) { lastDotPaint = now; intervalLive = renderIntervals(time, now) }
    if (active) raf = requestAnimationFrame(frame); else { raf = 0; lastFrameAt = 0; }
  }
  function handleResize(): void {
    if (!active || !currentNodes.length || !viewportEl) return;
    const width = viewportEl.clientWidth;
    const height = viewportEl.clientHeight;
    if (width <= 0 || height <= 0) return;
    if (width !== lastWidth) measureRows();
    else if (height !== lastHeight) {
      lastHeight = height;
      engine.setViewportHeight(height);
    }
    const now = performance.now();
    engine.setActive(activeIndex, now, true);
    applyRowTargets(activeIndex);
    renderRows();
    renderIntervals(visualTimeNow(now), now);
    wake(now);
  }
  function jumpToLine(node: LyricNode, index: number): void {
    if (performance.now() < suppressClickUntil) return;
    const duration = Number(player.duration);
    const raw = Number(node.start);
    if (!Number.isFinite(raw)) return;
    const end = Number.isFinite(duration) && duration > 0 ? duration : raw;
    const target = Math.max(0, Math.min(end, raw));
    player.seek(target);
    const now = performance.now();
    baseTime = target;
    baseAt = now;
    manualOffset = 0;
    manualVelocity = 0;
    returning = false;
    touching = false;
    scanning = false;
    clearReturnTimer();
    activeIndex = clampIndex(findActiveNodeIndex(currentNodes, target + LYRIC_LOOKAHEAD_SECONDS), currentNodes.length);
    syncIntervalTargets(target + LYRIC_LOOKAHEAD_SECONDS);
    engine.setActive(activeIndex, now, reducedMotion());
    if (!reducedMotion()) engine.press(index);
    applyRowTargets(activeIndex);
    renderRows();
    renderIntervals(target + LYRIC_LOOKAHEAD_SECONDS, now);
    wake(now);
  }
  function onWheel(event: WheelEvent): void {
    if (!active || !viewportEl) return;
    event.preventDefault();
    const unit = event.deltaMode === 1 ? 18 : event.deltaMode === 2 ? viewportEl.clientHeight : 1;
    const delta = event.deltaY * unit;
    if (!Number.isFinite(delta) || delta === 0) return;
    beginManual();
    const bounds = engine.getManualBounds();
    manualVelocity = 0;
    manualOffset = rubberBand(manualOffset - delta, bounds.min, bounds.max);
    scheduleReturn();
    wake(performance.now());
  }
  function findTouch(list: TouchList, id: number): Touch | null {
    for (let i = 0; i < list.length; i++) {
      const touch = list[i];
      if (touch && touch.identifier === id) return touch;
    }
    return null;
  }
  function onTouchStart(event: TouchEvent): void {
    if (!active || event.touches.length !== 1) return;
    const touch = event.touches[0]!;
    touchId = touch.identifier; touchY = touch.clientY; touchAt = performance.now();
    touchMoved = false; touching = true; manualVelocity = 0; returning = false; clearReturnTimer();
  }
  function onTouchMove(event: TouchEvent): void {
    if (!touching || touchId === null) return;
    const touch = findTouch(event.touches, touchId);
    if (!touch) return;
    const now = performance.now();
    const dy = touch.clientY - touchY;
    if (!touchMoved) {
      // 手指轻微抖动不算滚动；未过阈值前不能 preventDefault，否则会取消点击事件
      if (Math.abs(dy) < LYRIC_TOUCH_SLOP) return;
      touchMoved = true;
      suppressClickUntil = now + 320;
      beginManual();
    }
    event.preventDefault();
    const dt = Math.max(0.001, (now - touchAt) / 1000);
    const bounds = engine.getManualBounds();
    manualOffset = rubberBand(manualOffset + dy, bounds.min, bounds.max);
    manualVelocity = dy / dt;
    touchY = touch.clientY;
    touchAt = now;
    wake(now);
  }
  function finishTouch(cancel: boolean): void {
    if (!touching) return;
    touching = false;
    touchId = null;
    const now = performance.now();
    if (!touchMoved) { manualVelocity = 0; return; }
    if (cancel || now - touchAt > 80 || Math.abs(manualVelocity) < 40) manualVelocity = 0;
    if (!manualOffset) scanning = false;
    scheduleReturn();
    wake(now);
  }
  function onTouchEnd(event: TouchEvent): void {
    if (touchId !== null && findTouch(event.touches, touchId)) return;
    finishTouch(false);
  }
  function onTouchCancel(): void { finishTouch(true); }
  function rowRef(node: HTMLElement, index: number) {
    rowEls[index] = node;
    return { destroy() { if (rowEls[index] === node) rowEls[index] = undefined; } };
  }
  function dotRef(node: HTMLElement, params: { row: number; dot: number }) {
    (dotEls[params.row] ??= [])[params.dot] = node;
    return { destroy() { if (dotEls[params.row]?.[params.dot] === node) dotEls[params.row]![params.dot] = undefined; } };
  }
  function gestures(node: HTMLElement) {
    node.addEventListener('wheel', onWheel, { passive: false });
    node.addEventListener('touchstart', onTouchStart, { passive: true });
    node.addEventListener('touchmove', onTouchMove, { passive: false });
    node.addEventListener('touchend', onTouchEnd, { passive: true });
    node.addEventListener('touchcancel', onTouchCancel, { passive: true });
    return { destroy() {
      node.removeEventListener('wheel', onWheel);
      node.removeEventListener('touchstart', onTouchStart);
      node.removeEventListener('touchmove', onTouchMove);
      node.removeEventListener('touchend', onTouchEnd);
      node.removeEventListener('touchcancel', onTouchCancel);
    } };
  }
  $effect(() => {
    const playing = player.playing;
    const time = Number(player.currentTime);
    void playing;
    baseTime = Number.isFinite(time) ? Math.max(0, time) : 0;
    baseAt = performance.now();
    if (!active || !hasLyrics) return;
    if (!document.hidden) wake();
  });
  $effect(() => {
    const list = timelineNodes;
    const isActive = active;
    const loading = lyricState.loading;
    const token = ++timelineToken;
    if (!isActive) { stopLoop(); return; }
    if (loading || !list.length) {
      stopLoop();
      currentNodes = [];
      rowEls.length = 0;
      dotEls.length = 0;
      lastTransforms = [];
      engine.reset([]);
      activeIndex = 0;
      return;
    }
    void tick().then(() => { if (token === timelineToken) applyTimeline(list); });
  });
  $effect(() => {
    void playerPresentation.showTranslation;
    if (!active || !currentNodes.length) return;
    const token = timelineToken;
    void tick().then(() => {
      if (token !== timelineToken || !active || !currentNodes.length) return;
      measureRows();
      const now = performance.now();
      engine.setActive(activeIndex, now, reducedMotion());
      wake(now);
    });
  });
  $effect(() => {
    const node = viewportEl;
    if (!node) return;
    const observer = new ResizeObserver(() => handleResize());
    observer.observe(node);
    return () => observer.disconnect();
  });
  function onGateChange(): void {
    if (isHibernated()) { stopLoop(); return; }
    const now = performance.now();
    baseTime = visualTimeAt(now); baseAt = now;
    if (active && hasLyrics) wake(now);
  }
  $effect(() => onHibernationChange(onGateChange));
  onDestroy(() => {
    timelineToken++;
    stopLoop();
    clearReturnTimer();
  });
</script>
<div inert={!active} aria-hidden={!active} class:am-lyrics-area={!desktop} class:ly-lyrics-scroll={desktop}
  class="lyric-viewport" class:lyric-viewport--desktop={desktop} class:lyric-viewport--mobile={!desktop}
  class:is-scanning={scanning} class:empty={lyricState.loading || timelineNodes.length === 0}
  bind:this={viewportEl} use:gestures
  aria-live={desktop ? undefined : 'polite'} aria-atomic={desktop ? undefined : 'false'}>
  <div class:am-lyrics-inner={!desktop} class:ly-lyrics-inner={desktop} class="lyric-stage">
    {#if lyricState.loading}
      <div class:am-no-lyric={!desktop} class:ly-no-lyric={desktop} class="lyric-empty" aria-busy="true">歌词加载中…</div>
    {:else if timelineNodes.length > 0}
      {#each timelineNodes as node, i}
        {#if node.kind === 'interval'}
          <div class="lyric-row lyric-row--interval" aria-hidden="true" use:rowRef={i}>
            <span class="lyric-dots" aria-hidden="true">
              {#each [0, 1, 2] as dot}
                <span class="lyric-dot" use:dotRef={{ row: i, dot }}></span>
              {/each}
            </span>
          </div>
        {:else}
          <button type="button" class="lyric-row lyric-line" class:active={i === activeIndex}
            aria-current={i === activeIndex ? 'true' : undefined}
            onclick={() => jumpToLine(node, i)} use:rowRef={i}>
            <span class="lyric-text">{node.text || '...'}</span>
            {#if playerPresentation.showTranslation && node.translation}
              <span class="lyric-trans">{node.translation}</span>
            {/if}
            {#if desktop}
              <span class="lyric-time" aria-hidden="true">{formatLyricClock(node.start)}</span>
            {/if}
          </button>
        {/if}
      {/each}
    {:else}
      <div class:am-no-lyric={!desktop} class:ly-no-lyric={desktop} class="lyric-empty">
        {lyricState.instrumental ? '纯音乐，请欣赏' : '暂无歌词'}
      </div>
    {/if}
  </div>
  {#if lyricState.sourceLabel && (lyricState.source !== 'netease' || lyricState.manual)}
    <p class:am-lyric-source={!desktop} class:ly-lyric-source={desktop}>歌词来源：{lyricState.sourceLabel}{lyricState.manual ? ' · 手动匹配' : ''}</p>
  {/if}
</div>