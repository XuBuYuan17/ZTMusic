import { createMobileSwipe, clearTranslate, setTranslate, translateFrame } from './mobile-interaction.ts'

export interface MobilePageSwipeOptions {
  enabled: () => boolean
  onSwipe: (direction: 1 | -1) => void
  canSwipe?: (direction: 1 | -1) => boolean
  ignoreEdge?: () => boolean
}

const IGNORE_SELECTOR = 'input, textarea, select, [role="slider"], [role="switch"], [contenteditable="true"], .account-card, .hand-shell, .hand-stage, .sr-tabs, .mobile-carousel-track, .guess-grid, [data-page-swipe-ignore]'
const FLING_DISTANCE = 22
const FLING_VELOCITY = 0.35

function insideHorizontalScroller(target: EventTarget | null, boundary: HTMLElement): boolean {
  let element = target && typeof (target as Element).closest === 'function' ? target as Element | null : null
  while (element && element !== boundary) {
    if (element.scrollWidth > element.clientWidth + 2 && typeof getComputedStyle === 'function') {
      const overflowX = getComputedStyle(element).overflowX
      if (overflowX === 'auto' || overflowX === 'scroll') return true
    }
    element = element.parentElement
  }
  return false
}

function prefersReducedMotion(): boolean {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function'
    && window.matchMedia('(prefers-reduced-motion: reduce)').matches
}

export function mobilePageSwipe(node: HTMLElement, initial: MobilePageSwipeOptions) {
  let options = initial
  const swipe = createMobileSwipe(true)
  let pointer: number | null = null
  let horizontal = false
  let suppressClick = false
  let moved = false
  let startX = 0
  let startY = 0
  let startTime = 0
  let lastX = 0
  let lastTime = 0
  let targetPage: HTMLElement | null = null
  let dragX = 0
  let animation: Animation | null = null
  let clickTimer: ReturnType<typeof setTimeout> | undefined
  let generation = 0

  const available = () => options.enabled() && document.documentElement.classList.contains('mobile-runtime')
  const findPage = () => node.querySelector<HTMLElement>('.mobile-shared-page:not([inert]), .mobile-detail-page:not([inert])')

  function resetPage(): void {
    animation?.cancel()
    animation = null
    if (targetPage) clearTranslate(targetPage)
    dragX = 0
    targetPage = null
  }

  function clear(): void {
    const id = pointer
    pointer = null
    horizontal = false
    swipe.cancel()
    if (id !== null && node.hasPointerCapture(id)) node.releasePointerCapture(id)
    window.removeEventListener('blur', cancel)
    window.removeEventListener('resize', cancel)
  }

  function cancel(): void {
    generation++
    clear()
    resetPage()
  }

  function releasePage(): void {
    const page = targetPage
    if (!page) return
    const movedX = dragX
    const version = ++generation
    const cleanup = () => {
      if (version !== generation) return
      clearTranslate(page)
      dragX = 0
      if (targetPage === page) targetPage = null
    }
    if (!movedX || prefersReducedMotion() || !page.animate) { cleanup(); return }
    animation = page.animate([translateFrame(movedX, 0), translateFrame(0, 0)], {
      duration: 200,
      easing: 'cubic-bezier(.22,.8,.2,1)',
    })
    animation.finished.then(cleanup).catch(cleanup)
  }

  function suppressNextClick(): void {
    clearTimeout(clickTimer)
    clickTimer = setTimeout(() => { suppressClick = false }, 350)
  }

  function down(event: PointerEvent): void {
    if (pointer === null && event.isPrimary && event.button === 0) {
      suppressClick = false
      moved = false
    }
    if (pointer !== null || !available() || !event.isPrimary || event.button !== 0 || event.pointerType === 'mouse') return
    if (options.ignoreEdge?.() && event.clientX <= 28) return
    if ((event.target as Element | null)?.closest?.(IGNORE_SELECTOR)) return
    if (insideHorizontalScroller(event.target, node)) return
    generation++
    animation?.cancel()
    animation = null
    if (targetPage) clearTranslate(targetPage)
    dragX = 0
    targetPage = null
    pointer = event.pointerId
    startX = lastX = event.clientX
    startY = event.clientY
    startTime = lastTime = event.timeStamp
    horizontal = false
    moved = false
    suppressClick = false
    swipe.start(event.clientX, event.clientY)
    window.addEventListener('blur', cancel)
    window.addEventListener('resize', cancel)
  }

  function move(event: PointerEvent): void {
    if (event.pointerId !== pointer) return
    if (!available()) { cancel(); return }
    const delta = swipe.move(event.clientX, event.clientY)
    if (delta.direction === 'vertical') { cancel(); return }
    if (delta.direction !== 'horizontal') return
    if (!horizontal) {
      horizontal = true
      moved = true
      suppressClick = true
      targetPage = findPage()
      try { node.setPointerCapture(event.pointerId) } catch { /* synthetic pointers cannot be captured */ }
    }
    lastX = event.clientX
    lastTime = event.timeStamp
    if (targetPage) {
      const direction: 1 | -1 = delta.x < 0 ? 1 : -1
      const allowed = options.canSwipe ? options.canSwipe(direction) : true
      targetPage.style.transition = 'none'
      dragX = delta.x * (allowed ? .38 : .12)
      setTranslate(targetPage, dragX, 0)
    }
    if (event.cancelable) event.preventDefault()
  }

  function finish(event: PointerEvent): void {
    if (event.pointerId !== pointer) return
    if (event.type === 'lostpointercapture' && event.target !== node) return
    if (event.type !== 'pointerup') { cancel(); return }
    move(event)
    if (event.pointerId !== pointer) return
    const dx = lastX - startX
    const elapsed = Math.max(16, lastTime - startTime)
    const fling = Math.abs(dx) >= FLING_DISTANCE && Math.abs(dx) / elapsed >= FLING_VELOCITY
    const result = horizontal ? (swipe.end() ?? (fling ? (dx < 0 ? 'next' : 'previous') : null)) : null
    const direction: 1 | -1 | 0 = result === 'next' ? 1 : result === 'previous' ? -1 : 0
    const allowed = direction !== 0 && (options.canSwipe ? options.canSwipe(direction) : true)
    clear()
    if (result && allowed) {
      resetPage()
      if (moved) suppressNextClick()
      options.onSwipe(direction)
      return
    }
    swipe.cancel()
    releasePage()
    if (moved) suppressNextClick()
  }

  function click(event: MouseEvent): void {
    if (!suppressClick || event.detail === 0) return
    suppressClick = false
    event.preventDefault()
    event.stopImmediatePropagation()
  }

  node.addEventListener('pointerdown', down)
  node.addEventListener('pointermove', move as EventListener, { passive: false })
  node.addEventListener('pointerup', finish)
  node.addEventListener('pointercancel', finish)
  node.addEventListener('lostpointercapture', finish)
  node.addEventListener('click', click, true)
  node.addEventListener('mobile-view-change', cancel)
  return {
    update(next: MobilePageSwipeOptions) {
      options = next
      if (!available()) cancel()
    },
    destroy() {
      cancel()
      clearTimeout(clickTimer)
      node.removeEventListener('pointerdown', down)
      node.removeEventListener('pointermove', move as EventListener)
      node.removeEventListener('pointerup', finish)
      node.removeEventListener('pointercancel', finish)
      node.removeEventListener('lostpointercapture', finish)
      node.removeEventListener('click', click, true)
      node.removeEventListener('mobile-view-change', cancel)
    },
  }
}
