import { takeCoverOrigin } from './desktop-motion.ts'
import { frameDiagnostics } from './frame-diagnostics.ts'
import { createAnimationLayers } from './animation-layers.ts'
import { playlistDismissProgress, outgoingViewportClipTop, finishPlaylistDismiss } from './mobile-dismiss-geometry.ts'
export { playlistDismissProgress, outgoingViewportClipTop, finishPlaylistDismiss } from './mobile-dismiss-geometry.ts'
import { dampedOut } from './mobile-interaction.ts'
import { mobileMotion, mobileSheetTiming } from './motion-tokens.ts'

export type MobileNavigationKind = 'tab' | 'push' | 'pop'
export function isDetailSheetView(view: string | undefined): boolean {
  return view === 'playlist' || view === 'album' || view === 'recommendation' || view === 'artist' || view === 'dailyHistory'
}
export { mobileMotion }

interface RectLike {
  left: number
  top: number
  right: number
  bottom: number
  width: number
  height: number
}

interface SharedReturnGeometry {
  rect: RectLike
  radius: string
  viewportWidth: number
  viewportHeight: number
}

export function mobileNavigationKind(direction: string, primary: boolean): MobileNavigationKind {
  return direction === 'back' ? 'pop' : primary || direction === 'soft' ? 'tab' : 'push'
}

export function playlistSheetFrames(entering: boolean): Keyframe[] {
  return Array.from({ length: 21 }, (_, i) => {
    const t = i / 20
    const progress = entering ? 1 - dampedOut(t) : t ** 3
    return { offset: t, transform: `translate3d(0,${progress * 100}vh,0)` }
  })
}

export function mobilePageFrames(
  kind: MobileNavigationKind,
  entering: boolean,
  sharedCover = false,
  surface = false,
  surfaceClip?: string | null,
  bottomEntrance = false,
  tabDirection: -1 | 1 = 1,
): [Keyframe, Keyframe, ...Keyframe[]] {
  if (surface) {
    const fullSurface = { opacity: 1, transform: 'none', clipPath: 'inset(0 0 0 0 round 0px)' }
    if (bottomEntrance && kind === 'pop') return entering
      ? [{ opacity: 1, transform: 'none' }, { opacity: 1, transform: 'none' }]
      : [{ opacity: 1, transform: 'none' }, { opacity: 1, transform: 'translate3d(0,100vh,0)' }]
    if (kind === 'push' && bottomEntrance) return entering
      ? [{ opacity: 1, transform: 'translate3d(0,100vh,0)' }, { opacity: 1, transform: 'none' }]
      : [{ opacity: 1, transform: 'none' }, { opacity: 1, transform: 'none' }]
    if (kind === 'pop') {
      return entering
        ? [fullSurface, fullSurface]
        : [fullSurface, surfaceClip ? { opacity: 1, transform: 'none', clipPath: surfaceClip } : { opacity: 0, transform: 'translate3d(0,12px,0)', clipPath: fullSurface.clipPath }]
    }
    return entering
      ? [surfaceClip ? { opacity: 1, transform: 'none', clipPath: surfaceClip } : { opacity: 0, transform: 'translate3d(0,12px,0)', clipPath: fullSurface.clipPath }, fullSurface]
      : [fullSurface, { opacity: .96, transform: 'none', clipPath: fullSurface.clipPath }]
  }

  if (kind === 'tab') {
    return entering
      ? [
          { opacity: .72, transform: `translate3d(${tabDirection * 12}px,0,0) scale(.992)` },
          { opacity: 1, transform: 'none' },
        ]
      : [
          { opacity: 1, transform: 'none' },
          { opacity: 0, transform: `translate3d(${tabDirection * -12}px,0,0) scale(.992)` },
        ]
  }

  const offset = kind === 'pop' ? 'translate3d(-24px,0,0)' : 'translate3d(24px,0,0)'
  if (entering) return [{ opacity: sharedCover ? .7 : 0, transform: sharedCover ? 'none' : offset }, { opacity: 1, transform: 'none' }]
  return [{ opacity: 1, transform: 'none' }, { opacity: 0, transform: kind === 'pop' ? 'translate3d(24px,0,0)' : 'translate3d(-12px,0,0)' }]
}

function sharedCoverSource(): HTMLImageElement | null {
  if (typeof document === 'undefined') return null
  const source = document.querySelector<HTMLImageElement>('img[data-shared-cover-return="true"]')
  if (!source?.isConnected) return null
  const rect = source.getBoundingClientRect()
  return rect.width > 0 && rect.height > 0 ? source : null
}

function copyRect(rect: RectLike): RectLike {
  return { left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom, width: rect.width, height: rect.height }
}

function clipInsets(page: RectLike, rect: RectLike) {
  return {
    top: Math.max(0, rect.top - page.top),
    right: Math.max(0, page.right - rect.right),
    bottom: Math.max(0, page.bottom - rect.bottom),
    left: Math.max(0, rect.left - page.left),
  }
}

function clipToRect(page: HTMLElement, rect: RectLike, radius: string): string | null {
  const box = page.getBoundingClientRect()
  if (!box.width || !box.height || !rect.width || !rect.height) return null
  const inset = clipInsets(box, rect)
  return `inset(${inset.top}px ${inset.right}px ${inset.bottom}px ${inset.left}px round ${radius})`
}

function interpolatedClip(page: RectLike, rect: RectLike, radius: string, progress: number): string {
  const inset = clipInsets(page, rect)
  const p = Math.max(0, Math.min(1, progress))
  const radiusPx = (Number.parseFloat(radius) || 22) * p
  return `inset(${inset.top * p}px ${inset.right * p}px ${inset.bottom * p}px ${inset.left * p}px round ${radiusPx}px)`
}

function clearSharedCoverReturn(): void {
  if (typeof document === 'undefined') return
  document.querySelector<HTMLElement>('[data-shared-cover-return="true"]')?.removeAttribute('data-shared-cover-return')
}

export function attachPlaylistDismiss(
  page: HTMLElement,
  geometry: SharedReturnGeometry,
  commit: (isCurrent: () => boolean) => Promise<void>,
  sheet = false,
): (preserve?: boolean) => void {
  const maybeScroller = page.closest<HTMLElement>('.mobile-page-content')
  if (!maybeScroller) return () => {}
  const scroller: HTMLElement = maybeScroller

  let pointer: number | null = null
  let startX = 0
  let startY = 0
  let startTime = 0
  let currentY = 0
  let active = false
  let suppressClick = false
  let box: RectLike | null = null
  let travel = 1
  let animation: Animation | null = null
  let committing = false
  let gestureGeneration = 0

  const fullClip = 'inset(0px 0px 0px 0px round 0px)'
  const reset = () => {
    if (committing) return
    page.style.removeProperty('clip-path')
    page.style.removeProperty('transform')
    page.style.removeProperty('will-change')
  }

  function down(event: PointerEvent): void {
    if (pointer !== null || committing || event.button !== 0 || !event.isPrimary || scroller.scrollTop > 1) return
    if (Math.abs(window.innerWidth - geometry.viewportWidth) > 8 || Math.abs(window.innerHeight - geometry.viewportHeight) > 8) return
    if ((event.target as Element).closest('button, a, input, textarea, select, [role="slider"], [contenteditable="true"]')) return
    gestureGeneration++; animation?.cancel()
    reset()
    pointer = event.pointerId
    startX = event.clientX
    startY = event.clientY
    currentY = event.clientY
    startTime = event.timeStamp
    active = false
    suppressClick = false
    box = null
  }

  function move(event: PointerEvent): void {
    if (pointer !== event.pointerId) return
    const dx = event.clientX - startX
    const dy = event.clientY - startY
    currentY = event.clientY
    if (!active) {
      if (Math.max(Math.abs(dx), Math.abs(dy)) < 10) return
      if (dy <= 0 || Math.abs(dy) <= Math.abs(dx) * 1.25) { pointer = null; return }
      active = true
      frameDiagnostics.mark('playlist-drag')
      suppressClick = true
      box = copyRect(page.getBoundingClientRect())
      travel = Math.max(240, Math.min(box.height * .68, window.innerHeight * .62))
      page.style.willChange = sheet ? 'transform' : 'clip-path'
      try { page.setPointerCapture(event.pointerId) } catch {}
    }
    if (!box) return
    const progress = playlistDismissProgress(dy, travel)
    if (sheet) page.style.transform = `translate3d(0,${Math.max(0, dy)}px,0)`
    else page.style.clipPath = interpolatedClip(box, geometry.rect, geometry.radius, progress)
    event.preventDefault()
    event.stopPropagation()
  }

  function finish(event: PointerEvent): void {
    if (pointer !== event.pointerId) return
    const cancelled = event.type !== 'pointerup'
    if (!cancelled) move(event)
    const dy = Math.max(0, currentY - startY)
    const elapsed = Math.max(16, event.timeStamp - startTime)
    const velocity = dy / elapsed
    const progress = playlistDismissProgress(dy, travel)
    const complete = active && finishPlaylistDismiss(progress, velocity, dy, cancelled)
    pointer = null
    if (page.hasPointerCapture(event.pointerId)) page.releasePointerCapture(event.pointerId)

    if (!active || !box) { active = false; return }
    active = false
    const from = sheet ? page.style.transform || 'translate3d(0,0,0)' : page.style.clipPath || interpolatedClip(box, geometry.rect, geometry.radius, progress)
    const frames = (start: string, end: string): Keyframe[] => sheet ? [{ transform: start }, { transform: end }] : [{ clipPath: start }, { clipPath: end }]
    const full = sheet ? 'translate3d(0,0,0)' : fullClip
    const version = gestureGeneration
    const isCurrent = () => version === gestureGeneration
    const resetCurrent = () => { if (isCurrent()) reset() }
    if (complete) {
      committing = true
      const target = sheet ? `translate3d(0,${Math.max(0, window.innerHeight - box.top)}px,0)` : interpolatedClip(box, geometry.rect, geometry.radius, 1)
      animation = page.animate(frames(from, target), {
        duration: Math.max(120, Math.round((sheet ? mobileSheetTiming.exit : mobileMotion.dismiss) * (1 - progress))),
        easing: sheet ? 'cubic-bezier(.55,.055,.675,.19)' : mobileMotion.shared,
        fill: 'forwards',
      })
      animation.finished.then(() => {
        if (!isCurrent()) return
        if (sheet) page.style.transform = target
        else page.style.clipPath = target
        void commit(isCurrent).catch(() => {
          if (!isCurrent()) return
          committing = false
          page.style.removeProperty('will-change')
          animation = page.animate(frames(target, full), {
            duration: 220,
            easing: 'cubic-bezier(.22,.8,.2,1)',
          })
          animation.finished.then(resetCurrent).catch(resetCurrent)
        })
      }).catch(() => { if (isCurrent()) { committing = false; reset() } })
      return
    }

    animation = page.animate(frames(from, full), {
      duration: 300,
      easing: 'cubic-bezier(.22,.8,.2,1)',
    })
    animation.finished.then(resetCurrent).catch(resetCurrent)
  }

  function click(event: MouseEvent): void {
    if (!suppressClick) return
    event.preventDefault()
    event.stopImmediatePropagation()
    suppressClick = false
  }

  page.addEventListener('pointerdown', down)
  page.addEventListener('pointermove', move)
  page.addEventListener('pointerup', finish)
  page.addEventListener('pointercancel', finish)
  page.addEventListener('lostpointercapture', finish)
  page.addEventListener('click', click, true)

  return (preserve = false) => {
    gestureGeneration++
    page.removeEventListener('pointerdown', down)
    page.removeEventListener('pointermove', move)
    page.removeEventListener('pointerup', finish)
    page.removeEventListener('pointercancel', finish)
    page.removeEventListener('lostpointercapture', finish)
    page.removeEventListener('click', click, true)
    if (pointer !== null && page.hasPointerCapture(pointer)) page.releasePointerCapture(pointer)
    pointer = null
    animation?.cancel()
    if (!preserve) {
      committing = false
      reset()
    }
  }
}

export function createMobileNavigationMotion() {
  let generation = 0
  const animations = new Set<Animation>()
  const layers = createAnimationLayers()
  let dismissCleanup: ((preserve?: boolean) => void) | null = null
  let sharedCleanup: (() => void) | null = null
  let backdrop: HTMLElement | null = null
  let skipNextInteractivePop = false

  function cancel() {
    generation++
    animations.forEach(animation => animation.cancel())
    animations.clear()
    layers.release()
    dismissCleanup?.(skipNextInteractivePop)
    dismissCleanup = null
    sharedCleanup?.()
    sharedCleanup = null
    backdrop?.remove()
    backdrop = null
  }

  function armDismiss(page: HTMLElement, rect: RectLike, radius: string, sheet: boolean): void {
    dismissCleanup = attachPlaylistDismiss(page, {
      rect: copyRect(rect), radius, viewportWidth: window.innerWidth, viewportHeight: window.innerHeight,
    }, async (isCurrent) => {
      const { router } = await import('../stores/router.svelte.ts')
      if (!isCurrent()) return
      skipNextInteractivePop = true
      try { router.goBack() }
      catch (error) { skipNextInteractivePop = false; throw error }
    }, sheet)
  }

  return {
    cancel,
    capture(outgoing: HTMLElement | null) {
      const hero = outgoing?.querySelector<HTMLImageElement>('.playlist-cover') ?? null
      const visibleFlight = document.querySelector<HTMLElement>('.shared-cover-flight')
      return {
        origin: takeCoverOrigin(),
        hero,
        heroRect: hero ? copyRect((visibleFlight || hero).getBoundingClientRect()) : null,
        heroRadius: hero ? getComputedStyle(hero).borderRadius : '0px',
      }
    },
    play(incoming: HTMLElement, outgoing: HTMLElement | null, kind: MobileNavigationKind, sharedCover: boolean, surface: boolean, reduced: boolean, done: () => void, snapshot?: {
      origin: ReturnType<typeof takeCoverOrigin>
      hero: HTMLImageElement | null
      heroRect: RectLike | null
      heroRadius: string
    }, tabDirection: -1 | 1 = 1) {
      cancel()
      const current = generation
      const incomingSheet = isDetailSheetView(incoming.dataset?.routeKey?.split(':', 1)[0])

      if (surface && kind === 'pop' && skipNextInteractivePop) {
        skipNextInteractivePop = false
        clearSharedCoverReturn()
        if (incomingSheet && !reduced) armDismiss(incoming, incoming.getBoundingClientRect(), '22px', true)
        done()
        if (outgoing) queueMicrotask(() => {
          if (current !== generation) return
          outgoing.style.removeProperty('clip-path')
          outgoing.style.removeProperty('transform')
          outgoing.style.removeProperty('will-change')
        })
        return
      }

      if (reduced) { if (surface && kind === 'pop') clearSharedCoverReturn(); done(); return }
      frameDiagnostics.mark(kind === 'push' ? 'navigation-push' : kind === 'pop' ? 'navigation-pop' : 'navigation-tab')

      const playlistView = (kind === 'pop' ? outgoing : incoming)?.dataset?.routeKey?.split(':', 1)[0]
      const playlistTransition = isDetailSheetView(playlistView)
      // Bottom-sheet transitions never use shared-cover geometry.
      const sharedSurface = surface && !playlistTransition
      const source = sharedSurface ? sharedCoverSource() : null
      const sourceRect = sharedSurface && kind === 'push' && snapshot?.origin ? snapshot.origin.rect : source?.getBoundingClientRect() ?? null
      const sourceRadius = source ? (getComputedStyle(source).borderRadius || getComputedStyle(source.parentElement!).borderRadius || '22px') : '22px'
      const incomingClip = sourceRect ? clipToRect(incoming, sourceRect, sourceRadius) : null
      const outgoingClip = outgoing && sourceRect ? clipToRect(outgoing, sourceRect, sourceRadius) : null
      const duration = surface
        ? playlistTransition ? kind === 'pop' ? mobileMotion.playlistExit : mobileMotion.playlistEnter
          : kind === 'pop' ? mobileMotion.dismiss : mobileMotion.expand
        : kind === 'tab' ? mobileMotion.tab : mobileMotion.page
      const hasSharedGeometry = Boolean(sourceRect && (kind === 'pop' ? outgoingClip : incomingClip))
      const easing = surface && playlistTransition ? mobileMotion.playlistEasing : surface && hasSharedGeometry ? mobileMotion.shared : surface && kind === 'pop' ? mobileMotion.exit : kind === 'tab' ? mobileMotion.tabEasing : mobileMotion.standard
      const returnRect = kind === 'pop' && incomingSheet
        ? incoming.getBoundingClientRect()
        : kind === 'push' && surface && (incomingSheet || incoming.querySelector('.playlist-detail-page'))
          ? sourceRect ?? (incomingSheet ? incoming.getBoundingClientRect() : null)
          : null

      const sharedPending: Promise<unknown>[] = []
      const bottomEntrance = playlistTransition || (kind === 'push' && Boolean(incoming.querySelector('.playlist-detail-page')))
      const scroller = playlistTransition ? incoming.closest?.<HTMLElement>('.mobile-page-content') : null
      const parent = incoming.parentElement
      if (scroller && parent) {
        const bounds = scroller.getBoundingClientRect()
        backdrop = document.createElement('div')
        backdrop.setAttribute('aria-hidden', 'true')
        Object.assign(backdrop.style, {
          position: 'fixed', left: `${bounds.left}px`, top: `${bounds.top}px`, width: `${bounds.width}px`, height: `${bounds.height}px`,
          background: '#000', opacity: '0', pointerEvents: 'none', zIndex: '1',
        })
        parent.insertBefore(backdrop, incoming)
        const overlay = backdrop.animate(kind === 'pop' ? [{ opacity: .22 }, { opacity: 0 }] : [{ opacity: 0 }, { opacity: .22 }], {
          duration: kind === 'pop' ? mobileSheetTiming.backdrop : 220,
          easing: 'ease-out', fill: 'both',
        })
        animations.add(overlay)
        sharedPending.push(overlay.finished.catch(() => {}))
      }
      if (surface && (kind === 'push' || kind === 'pop') && !bottomEntrance) {
        const hero = kind === 'push'
          ? incoming.querySelector<HTMLImageElement>('.playlist-cover')
          : snapshot?.hero ?? outgoing?.querySelector<HTMLImageElement>('.playlist-cover')
        const heroRect = kind === 'pop'
          ? snapshot?.heroRect ?? hero?.getBoundingClientRect()
          : hero?.getBoundingClientRect()
        const from = kind === 'push' ? sourceRect : heroRect
        const to = kind === 'push' ? heroRect : sourceRect
        if (hero && from?.width && to?.width) {
          const flightCover = document.createElement('img')
          flightCover.className = 'shared-cover-flight'
          flightCover.src = hero.currentSrc || hero.src || snapshot?.origin?.src || ''
          flightCover.alt = ''
          flightCover.referrerPolicy = 'no-referrer'
          flightCover.setAttribute('aria-hidden', 'true')
          const sourceOpacity = source?.style.opacity ?? ''
          const heroOpacity = hero.style.opacity
          const sx = from.width / to.width
          const sy = from.height / to.height
          const fromRadius = kind === 'push' ? snapshot?.origin?.radius || sourceRadius : snapshot?.heroRadius || getComputedStyle(hero).borderRadius
          const toRadius = kind === 'push' ? getComputedStyle(hero).borderRadius : sourceRadius
          Object.assign(flightCover.style, {
            position: 'fixed', inset: 'auto', left: `${to.left}px`, top: `${to.top}px`,
            width: `${to.width}px`, height: `${to.height}px`, margin: '0', padding: '0', border: '0',
            display: 'block', objectFit: 'cover', maxWidth: 'none', maxHeight: 'none',
            pointerEvents: 'none', transformOrigin: '0 0', willChange: 'transform',
            opacity: '1', visibility: 'visible', zIndex: '1100', transition: 'none',
          })
          if (source) source.style.opacity = '0'
          hero.style.opacity = '0'
          document.body.append(flightCover)
          const flight = flightCover.animate([
            { transform: `translate3d(${from.left - to.left}px,${from.top - to.top}px,0) scale(${sx},${sy})`, borderRadius: `calc(${fromRadius} / ${sx})` },
            { transform: 'translate3d(0,0,0) scale(1)', borderRadius: toRadius },
          ], { duration, easing: mobileMotion.shared, fill: 'both' })
          animations.add(flight)
          sharedCleanup = () => {
            if (source) source.style.opacity = sourceOpacity
            hero.style.opacity = heroOpacity
            flightCover.remove()
          }
          sharedPending.push(flight.finished.catch(() => {}))
        }
      }

      const pending = [incoming, outgoing].filter((node): node is HTMLElement => !!node).map((node, index) => {
        const entering = index === 0
        if (surface && playlistTransition && ((kind === 'pop' && entering) || (kind === 'push' && bottomEntrance && !entering))) return Promise.resolve()
        layers.promote(node)
        const clip = entering ? incomingClip : outgoingClip
        const frames = playlistTransition && surface ? playlistSheetFrames(kind !== 'pop') : mobilePageFrames(kind, entering, sharedCover, surface, clip, bottomEntrance, tabDirection)
        const animation = node.animate(frames, {
          duration,
          easing,
          fill: playlistTransition && surface ? 'both' : 'none',
        })
        animations.add(animation)
        return animation.finished.catch(() => {})
      })

      Promise.all([...pending, ...sharedPending]).then(() => {
        if (current !== generation) return
        animations.forEach(animation => animation.cancel())
        animations.clear()
        layers.release()
        sharedCleanup?.()
        sharedCleanup = null
        backdrop?.remove()
        backdrop = null
        if (surface && kind === 'pop') clearSharedCoverReturn()
        if (returnRect) armDismiss(incoming, returnRect, sourceRadius, incomingSheet)
        done()
      })
    },
  }
}
