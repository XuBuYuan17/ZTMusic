<script lang="ts">
  import { tick, untrack } from 'svelte'
  import { playerMorph } from '../stores/player-morph.svelte.ts'
  import { dialogFocus } from '../app/desktop-motion.ts'
  import { cachedCover, coverUrl, preloadCover } from '../utils/image.ts'
  import { player } from '../stores/player.svelte.ts'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import PCPlayer from './PCPlayer.svelte'
  import PlayerBackground from '../player-background/PlayerBackground.svelte'
  import { closeDrag } from '../app/close-drag.ts'
  import { getSetting } from '../utils/settings.ts'
  import { createHoverReveal } from '../utils/hover-reveal.ts'
  import {
    PcLyricsTransition,
    closedStart,
    exitStart,
    openFrame,
    sampleDragFrame,
    type StageFrame,
    type StageState,
  } from '../player/pc-lyrics-transition.ts'
  import {
    applyOpenStyles,
    applyStageFrame,
    clearStageStyles,
    measureGeometry,
    prepareStage,
    queryStageEls,
    rectOf,
    type Geometry,
    type StageEls,
  } from '../player/pc-lyrics-dom.ts'

  let { onOpenArtist, onOpenAlbum, onOpenPlaylist, showLocalQueue = false, toggleLocalQueue }: {
    onOpenArtist?: (id: number | null) => void
    onOpenAlbum?: (id: number | null) => void
    onOpenPlaylist?: (id: number | null) => void
    showLocalQueue?: boolean
    toggleLocalQueue?: () => void
  } = $props()

  let stageMounted = $state(false)
  let stageState = $state<StageState>('closed')
  let stageInteractive = $state(false)
  let textBlur = $state(true)
  let flyerEl = $state<HTMLDivElement | null>(null)
  let bgEl = $state<HTMLDivElement | null>(null)
  let closeHandleEl = $state<HTMLButtonElement | null>(null)
  let fcoverSrc = $state('')
  let handleVisible = $state(false)
  let handleTimer: ReturnType<typeof setTimeout> | null = null
  const handleReveal = createHoverReveal()

  let els: StageEls | null = null
  let geometry: Geometry | null = null
  let lastFrame: StageFrame | null = null
  let dragActive = false
  let flyerActive = false
  let barInteractive = false
  let reducedRun = false
  let opToken = 0
  let dragToken = 0
  let destroyed = false

  const prefersReducedMotion = (): boolean =>
    typeof window !== 'undefined' && window.matchMedia('(prefers-reduced-motion: reduce)').matches

  $effect(() => {
    playerMorph.stageDriven = true
    return () => { playerMorph.stageDriven = false }
  })

  $effect(() => {
    if (playerMorph.active || stageMounted) textBlur = getSetting('lyrics_text_blur_effect') !== 'false'
  })

  $effect(() => {
    const c = player.cover
    if (!c || (!stageMounted && !playerMorph.active)) { fcoverSrc = ''; return }
    const cached = cachedCover(c)
    fcoverSrc = cached && cached.size >= 600 ? cached.url : coverUrl(c, 600)
    if (cached && cached.size >= 600) return
    let current = true
    void preloadCover(c, 600).then(url => { if (current && url) fcoverSrc = url })
    return () => { current = false }
  })

  function wakeHandle(): void {
    handleVisible = true
    if (handleTimer) clearTimeout(handleTimer)
    handleTimer = setTimeout(() => { handleTimer = null; handleVisible = false }, 1800)
  }
  function inHandleZone(event: PointerEvent): boolean {
    const rect = closeHandleEl?.getBoundingClientRect()
    if (rect && rect.width > 0) {
      return event.clientX >= rect.left - 28 && event.clientX <= rect.right + 28 &&
        event.clientY >= rect.top - 12 && event.clientY <= rect.bottom + 20
    }
    return event.clientY <= 56 && Math.abs(event.clientX - window.innerWidth / 2) <= 120
  }
  $effect(() => {
    if (!stageMounted && !playerMorph.active) { handleVisible = false; handleReveal.reset(); return }
    handleVisible = false
    handleReveal.reset()
    const onMove = (event: PointerEvent) => {
      if (!inHandleZone(event)) { handleReveal.reset(); return }
      if (handleVisible) { wakeHandle(); return }
      if (handleReveal.move(true, event.clientX, event.clientY)) wakeHandle()
    }
    const onDown = (event: PointerEvent) => {
      if (event.target instanceof Element && event.target.closest('.pm-close')) wakeHandle()
    }
    window.addEventListener('pointermove', onMove, { passive: true })
    window.addEventListener('pointerdown', onDown, { passive: true })
    return () => {
      window.removeEventListener('pointermove', onMove)
      window.removeEventListener('pointerdown', onDown)
      if (handleTimer) { clearTimeout(handleTimer); handleTimer = null }
    }
  })

  function refreshEls(): void {
    els = queryStageEls(closeHandleEl, flyerEl, bgEl)
  }
  function measureStageGeometry(): Geometry {
    refreshEls()
    return measureGeometry(els, Boolean(player.cover), lastFrame?.shellScale ?? 1)
  }
  function prepareStageForTransition(geom: Geometry): void {
    geometry = geom
    prepareStage(els, geom)
    barInteractive = false
    flyerActive = geom.hasCover
  }
  function applyFrame(frame: StageFrame): void {
    lastFrame = { ...frame, flyerRect: { ...frame.flyerRect } }
    applyStageFrame(els, geometry, frame)
    if (els?.barWrap) {
      const clickable = transition.state === 'exiting' && frame.miniOpacity > 0.02
      if (clickable !== barInteractive) {
        barInteractive = clickable
        els.barWrap.style.pointerEvents = clickable ? 'auto' : 'none'
      }
    }
  }
  function dispatchChrome(active: boolean): void {
    if (destroyed) return
    window.dispatchEvent(new CustomEvent('pc-lyrics-stage', { detail: { active } }))
  }

  function finalizeOpen(): void {
    const reduced = reducedRun
    const geom = geometry
    if (geom) {
      const base = openFrame(geom.full, geom.mini)
      const frame = reduced ? { ...base, shellScale: 1, shellOpacity: 1 } : base
      lastFrame = { ...frame, flyerRect: { ...frame.flyerRect } }
      applyOpenStyles(els, geom, frame, reduced)
    }
    flyerActive = false
    stageInteractive = true
    stageState = 'open'
  }
  function finalizeClosed(): void {
    flyerActive = false
    dragActive = false
    barInteractive = false
    stageInteractive = false
    clearStageStyles(els)
    stageMounted = false
    stageState = 'closed'
    els = null
    geometry = null
    lastFrame = null
    dispatchChrome(false)
  }
  function resetStage(): void {
    opToken++
    dragToken++
    dragActive = false
    flyerActive = false
    barInteractive = false
    if (transition.active) transition.cancel()
    clearStageStyles(els)
    stageMounted = false
    stageInteractive = false
    stageState = 'closed'
    els = null
    geometry = null
    lastFrame = null
    dispatchChrome(false)
  }

  const transition = new PcLyricsTransition({
    reducedMotion: prefersReducedMotion,
    onFrame: frame => { if (!destroyed) applyFrame(frame) },
    onStateChange: state => { if (!destroyed) stageState = state },
    onComplete: state => {
      if (destroyed) return
      if (state === 'open') {
        finalizeOpen()
        playerMorph.completeOpen()
      } else {
        finalizeClosed()
        playerMorph.completeClose()
      }
    },
  })

  function captureLiveStart(direction: 'enter' | 'exit', fromDrag = false): StageFrame {
    const geom = geometry!
    let base: StageFrame
    if (direction === 'exit' && !fromDrag && (stageState === 'open' || transition.state === 'open')) {
      base = exitStart(geom.full, geom.mini)
    } else if (lastFrame) {
      base = { ...lastFrame, flyerRect: { ...lastFrame.flyerRect } }
    } else {
      base = direction === 'exit' ? exitStart(geom.full, geom.mini) : closedStart(geom.mini)
    }
    if (flyerActive && geom.hasCover && els?.flyer) {
      const live = rectOf(els.flyer)
      if (live.width > 0 && live.height > 0) base.flyerRect = live
    }
    return base
  }

  async function runEnter(fromDrag = false): Promise<void> {
    const token = ++opToken
    const interrupting = transition.state === 'exiting' || stageState === 'exiting' || (fromDrag && lastFrame !== null)
    if (!stageMounted) {
      stageMounted = true
      await tick()
      if (destroyed || token !== opToken) return
    }
    const geom = measureStageGeometry()
    geometry = geom
    const start = interrupting ? captureLiveStart('enter', fromDrag) : closedStart(geom.mini)
    prepareStageForTransition(geom)
    stageInteractive = true
    reducedRun = prefersReducedMotion()
    dispatchChrome(true)
    transition.enter({ start, full: geom.full, mini: geom.mini, hasCover: geom.hasCover, force: interrupting || fromDrag })
  }

  function runExit(fromDrag = false): void {
    if (!stageMounted) return
    opToken++
    const geom = measureStageGeometry()
    geometry = geom
    const start = captureLiveStart('exit', fromDrag)
    prepareStageForTransition(geom)
    stageInteractive = false
    reducedRun = prefersReducedMotion()
    dispatchChrome(false)
    transition.exit({ start, full: geom.full, mini: geom.mini, hasCover: geom.hasCover, force: fromDrag })
  }

  function applyDragFromStore(progress: number): void {
    if (!dragActive || !geometry || !els) return
    applyFrame(sampleDragFrame(progress, geometry.mini, geometry.full, geometry.hasCover))
  }

  async function startDragSession(): Promise<void> {
    const token = ++dragToken
    opToken++
    dragActive = true
    if (transition.active) transition.cancel()
    if (!stageMounted) {
      stageMounted = true
      await tick()
      if (destroyed || token !== dragToken || !dragActive) return
    }
    const geom = measureStageGeometry()
    prepareStageForTransition(geom)
    stageInteractive = false
    dispatchChrome(true)
    applyDragFromStore(playerMorph.p)
  }

  $effect(() => {
    const phase = playerMorph.phase
    const target = playerMorph.target
    untrack(() => {
      if (destroyed) return
      if (phase === 'closed') {
        if (transition.active) return
        if (dragActive) { dragActive = false; dragToken++ }
        if (stageMounted) resetStage()
        return
      }
      if (phase === 'dragging') {
        if (!dragActive) void startDragSession()
        return
      }
      if (dragActive) {
        dragActive = false
        dragToken++
        if (target === 1) void runEnter(true)
        else runExit(true)
        return
      }
      if (transition.active) {
        if (target === 1 && transition.state === 'exiting') void runEnter(false)
        else if (target === 0 && transition.state === 'entering') runExit(false)
        return
      }
      if (target === 1) {
        if (stageMounted && stageState === 'open') return
        if (!stageMounted || stageState === 'closed') void runEnter(false)
      } else if (target === 0) {
        if (!stageMounted || stageState === 'closed') return
        runExit(false)
      }
    })
  })

  $effect(() => {
    const phase = playerMorph.phase
    const progress = playerMorph.p
    if (phase !== 'dragging' || !dragActive) return
    untrack(() => applyDragFromStore(progress))
  })

  $effect(() => () => {
    destroyed = true
    opToken++
    dragToken++
    dragActive = false
    flyerActive = false
    transition.cancel()
    clearStageStyles(els)
    if (handleTimer) { clearTimeout(handleTimer); handleTimer = null }
    window.dispatchEvent(new CustomEvent('pc-lyrics-stage', { detail: { active: false } }))
  })

  $effect(() => {
    document.body.classList.toggle('player-morph-active', stageMounted)
    return () => document.body.classList.remove('player-morph-active')
  })
</script>

<!-- 桌面常驻外壳：与 .app-shell 平级；过渡只操作 transform / opacity -->
<div
  class="player-morph"
  class:active={stageMounted}
  class:is-open={stageState === 'open'}
  class:is-interactive={stageInteractive}
  class:has-vinyl-theme={playerPresentation.theme === 'vinyl'}
  class:ly-no-text-blur={!textBlur}
>
  {#if stageMounted}
    <div class="pm-focus" role="dialog" aria-modal="true" aria-label="正在播放" tabindex="-1" use:dialogFocus={() => playerMorph.close()}>
      <div class="pm-stage">
        <div class="pm-bg" bind:this={bgEl}>
          <PlayerBackground cover={player.cover || ''} paused={!playerMorph.isOpen} />
        </div>
        <div class="pm-container">
          <PCPlayer
            onClose={() => playerMorph.close()}
            {onOpenArtist} {onOpenAlbum} {onOpenPlaylist}
            {showLocalQueue} {toggleLocalQueue}
          />
        </div>
      </div>
      <div class="pm-flip-flyer" class:vinyl-theme={playerPresentation.theme === 'vinyl'} bind:this={flyerEl} aria-hidden="true">
        {#if fcoverSrc}<img src={fcoverSrc} alt="" referrerpolicy="no-referrer" decoding="async" />{/if}
      </div>
      <button
        class="pm-close"
        class:handle-visible={handleVisible}
        bind:this={closeHandleEl}
        type="button"
        use:closeDrag={true}
        onpointerdown={wakeHandle}
        onfocus={wakeHandle}
        onclick={() => playerMorph.close()}
        aria-label="收起歌词页"
        title="点击或向下拖动收起"
      >
        <span class="pm-close-bar" aria-hidden="true"></span>
      </button>
    </div>
  {/if}
</div>