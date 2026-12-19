<script lang="ts" generics="T extends { title: string; pic?: string; meta?: string; action: string }">
  import { onMount, untrack } from 'svelte'
  import { createMobileSwipe } from '../app/mobile-interaction.ts'
  import FeaturedDesktop from './FeaturedDesktop.svelte'
  import FeaturedMobile from './FeaturedMobile.svelte'

  let { items = [], loading = false, active: pageActive = true, onSelect, onPlay }: {
    items?: T[]
    loading?: boolean
    active?: boolean
    onSelect?: (item: T) => void
    onPlay?: (item: T) => void
  } = $props()

  let activeIndex = $state(0)
  let enterDirection = $state(1)
  const selected = $derived(Math.min(activeIndex, Math.max(items.length - 1, 0)))
  const swipe = createMobileSwipe(true)
  const AUTOPLAY_MS = 10_000
  let paused = $state(false)
  let manualPaused = $state(false)
  let pageVisible = $state(true)
  let canAutoplay = $state(false)
  let dragged = false
  let playToken = $state(0)
  let autoplayWasRunning = false
  const autoplayRunning = $derived(items.length > 1 && pageActive && canAutoplay && pageVisible && !paused && !manualPaused)

  function play(option: T): void {
    ;(onPlay ?? onSelect)?.(option)
  }

  function step(by: number) {
    if (items.length <= 1) return
    enterDirection = by
    activeIndex = (selected + by + items.length) % items.length
  }

  onMount(() => {
    const finePointer = window.matchMedia('(hover: hover) and (pointer: fine)')
    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)')
    const updatePreferences = () => { canAutoplay = finePointer.matches && !reducedMotion.matches }
    const updateVisibility = () => { pageVisible = !document.hidden }
    updatePreferences()
    updateVisibility()
    finePointer.addEventListener('change', updatePreferences)
    reducedMotion.addEventListener('change', updatePreferences)
    document.addEventListener('visibilitychange', updateVisibility)
    return () => {
      finePointer.removeEventListener('change', updatePreferences)
      reducedMotion.removeEventListener('change', updatePreferences)
      document.removeEventListener('visibilitychange', updateVisibility)
    }
  })

  $effect(() => {
    if (items.length < 2 || !pageActive || !canAutoplay || !pageVisible || paused || manualPaused) return
    const timer = setInterval(() => step(1), AUTOPLAY_MS)
    return () => clearInterval(timer)
  })

  // 继续轮播时重置进度条；untrack 确保读取/写入 playToken 不会自触发死循环
  $effect(() => {
    const running = autoplayRunning
    if (running && !autoplayWasRunning) untrack(() => { playToken++ })
    autoplayWasRunning = running
  })

  // PC 鼠标也能横向拖拽翻页：用 pointer 事件统一鼠标与触摸
  function startDrag(event: PointerEvent) {
    if (event.pointerType === 'mouse' && event.button !== 0) return
    dragged = false
    swipe.start(event.clientX, event.clientY)
  }

  function moveDrag(event: PointerEvent) {
    const result = swipe.move(event.clientX, event.clientY)
    if (result.direction === 'horizontal' && Math.abs(result.x) > 12) dragged = true
  }

  function finishDrag() {
    const direction = swipe.end()
    if (direction === 'next') { manualPaused = true; step(1) }
    if (direction === 'previous') { manualPaused = true; step(-1) }
    // 拖拽结束后紧跟的那次 click 不该被当成点卡片
    setTimeout(() => { dragged = false })
  }

  function select(index: number): void {
    manualPaused = true
    enterDirection = index < selected ? -1 : 1
    activeIndex = index
  }

  function blockClickAfterDrag(event: MouseEvent) {
    if (!dragged) return
    event.stopPropagation()
    event.preventDefault()
  }
</script>

{#if loading || items.length}
  <section class="discover-feature" aria-label="精选推荐" aria-busy={loading && !items.length} onfocusin={() => (paused = true)} onfocusout={() => (paused = false)}>
    <FeaturedDesktop
      {items}
      {selected}
      {enterDirection}
      {paused}
      {manualPaused}
      {autoplayRunning}
      {playToken}
      onSelectIndex={select}
      onTogglePause={() => { manualPaused = !manualPaused; paused = false }}
      onPlay={play}
      onDragStart={startDrag}
      onDragMove={moveDrag}
      onDragEnd={finishDrag}
      onDragCancel={swipe.cancel}
      onBlockClick={blockClickAfterDrag}
      onHoverPause={(value) => (paused = value)}
    />
    <FeaturedMobile
      {items}
      {loading}
      {selected}
      onSelect={(option) => onSelect?.(option)}
      onPlay={play}
      onIndex={(index) => (activeIndex = index)}
      onSelectIndex={select}
      onPauseTouch={() => (paused = true)}
      onResumeTouch={() => (paused = false)}
    />
  </section>
{/if}

<style>
  .discover-feature { display: grid; gap: 0; min-width: 0; }
</style>
