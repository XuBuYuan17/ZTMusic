import { cancelFrame, frame } from 'motion'
import { sheetCoverTransform } from '../app/mobile-player-motion.ts'
import type { PlayerSurfaceController } from './controller.ts'
import type { SurfaceRect } from './geometry.ts'

const SHEET_DURATION = 300
const SHEET_EASING = 'cubic-bezier(.2,.78,.15,1)'

export function renderPlayerSurface(root: HTMLElement, controller: PlayerSurfaceController) {
  const sheet = root.querySelector<HTMLElement>('.ly-container')!
  const player = root.querySelector<HTMLElement>('.apple-music-player')!
  const cover = root.querySelector<HTMLElement>('.am-flying-cover')
  const dismiss = root.querySelector<HTMLElement>('.m-player-dismiss')
  const backdrop = root.querySelector<HTMLElement>('.m-player-backdrop')
  const background = root.querySelector<HTMLElement>('.am-bg')
  const nav = document.querySelector<HTMLElement>('.mobile-tab-bar')
  const integrated = document.querySelector<HTMLElement>('.mobile-integrated-player')
  const mini = integrated ?? document.querySelector<HTMLElement>('.mobile-mini-player')
  const integratedInNav = Boolean(integrated && nav?.contains(integrated))
  const miniCover = mini?.querySelector<HTMLElement>('.mini-player-artwork')

  let viewport = { width: innerWidth, height: innerHeight }
  let source: SurfaceRect = { left: 0, top: viewport.height, width: viewport.width, height: 0 }
  let miniSource: SurfaceRect | undefined
  let coverSource: SurfaceRect | undefined
  let coverTarget: SurfaceRect | undefined
  let navBaseTransform = 'none'
  let navTravel = 0
  let ghost: HTMLElement | undefined
  let savedMiniCoverVisibility: { value: string; priority: string } | undefined
  let captured = false
  let destroyed = false
  let animations: Animation[] = []
  let timelineEasing = 'linear'
  let builtEasing = ''
  let lastMeasureKey = ''
  let content: Array<{ node: HTMLElement; opacity: number; transform: string }> = []
  let frozenAmbient: Array<{ node: HTMLElement; animation: string; animationPriority: string; transform: string; transformPriority: string }> = []

  function cancelAnimations() {
    for (const animation of animations) animation.cancel()
    animations = []
  }

  function hideIntegratedMiniCover() {
    if (!integratedInNav || !miniCover || savedMiniCoverVisibility) return
    savedMiniCoverVisibility = {
      value: miniCover.style.getPropertyValue('visibility'),
      priority: miniCover.style.getPropertyPriority('visibility'),
    }
    miniCover.style.setProperty('visibility', 'hidden', 'important')
  }

  function restoreIntegratedMiniCover() {
    if (!miniCover || !savedMiniCoverVisibility) return
    const saved = savedMiniCoverVisibility
    if (saved.value) miniCover.style.setProperty('visibility', saved.value, saved.priority)
    else miniCover.style.removeProperty('visibility')
    savedMiniCoverVisibility = undefined
  }

  function addAnimation(node: HTMLElement | null | undefined, frames: Keyframe[]) {
    if (!node) return
    const animation = node.animate(frames, {
      duration: SHEET_DURATION,
      easing: timelineEasing,
      fill: 'both',
    })
    animation.pause()
    animations.push(animation)
  }

  function seek(progress: number) {
    const time = Math.max(0, Math.min(1, progress)) * SHEET_DURATION
    for (const animation of animations) animation.currentTime = time
  }

  function measure(): boolean {
    const classes = document.documentElement.classList
    const wasExpanded = classes.contains('mobile-player-expanded')
    const transition = nav?.style.getPropertyValue('transition') ?? ''
    const transitionPriority = nav?.style.getPropertyPriority('transition') ?? ''

    // Measure both endpoints with transitions disabled. The expanded distance
    // is read from CSS, including the extra safe-area travel used by floating dock.
    if (nav) nav.style.setProperty('transition', 'none', 'important')
    let collapsedNavTop = 0
    let expandedNavTop = 0
    if (nav) {
      if (wasExpanded) {
        expandedNavTop = nav.getBoundingClientRect().top
        classes.remove('mobile-player-expanded')
        collapsedNavTop = nav.getBoundingClientRect().top
      } else {
        collapsedNavTop = nav.getBoundingClientRect().top
        classes.add('mobile-player-expanded')
        expandedNavTop = nav.getBoundingClientRect().top
        classes.remove('mobile-player-expanded')
      }
      navBaseTransform = getComputedStyle(nav).transform
      navTravel = Math.max(0, expandedNavTop - collapsedNavTop)
    } else {
      navBaseTransform = 'none'
      navTravel = 0
    }

    viewport = { width: innerWidth, height: innerHeight }
    miniSource = mini?.getBoundingClientRect()
    source = (integratedInNav ? nav?.getBoundingClientRect() : miniSource) ?? {
      left: 0, top: viewport.height, width: viewport.width, height: 0,
    }
    const from = miniCover?.getBoundingClientRect()
    const to = cover?.getBoundingClientRect()
    coverSource = from?.width && from.height
      ? { left: from.left, top: from.top, width: from.width, height: from.height }
      : undefined
    coverTarget = to?.width && to.height
      ? { left: to.left, top: to.top, width: to.width, height: to.height }
      : undefined

    if (wasExpanded) classes.add('mobile-player-expanded')
    if (nav) {
      if (transition) nav.style.setProperty('transition', transition, transitionPriority)
      else nav.style.removeProperty('transition')
    }

    const rectKey = (rect: SurfaceRect | undefined) => rect
      ? `${rect.left},${rect.top},${rect.width},${rect.height}`
      : ''
    const key = [
      viewport.width, viewport.height,
      rectKey(source), rectKey(miniSource), rectKey(coverSource), rectKey(coverTarget),
      navTravel, navBaseTransform,
    ].join('|')
    const changed = key !== lastMeasureKey
    lastMeasureKey = key
    return changed
  }

  function measureContent() {
    content = [...root.querySelectorAll<HTMLElement>(
      '.am-track-info, .am-corner-info, .am-bottom-controls, .am-mobile-footer, .am-more-shell, .am-mobile-like, .am-lyrics-area',
    )].map(node => {
      const style = getComputedStyle(node)
      const opacity = Number.parseFloat(style.opacity)
      return {
        node,
        opacity: Number.isFinite(opacity) ? opacity : 1,
        transform: style.transform === 'none' ? 'none' : style.transform,
      }
    })
  }

  function createGhost() {
    if (!mini || integratedInNav || !miniSource) return
    const parent = root.getBoundingClientRect()
    const ghostNode = mini.cloneNode(true) as HTMLElement
    ghostNode.classList.add('player-surface-mini')
    ghostNode.setAttribute('aria-hidden', 'true')
    ghostNode.inert = true
    ghostNode.querySelector<HTMLElement>('.mini-player-artwork')?.style.setProperty('visibility', 'hidden')
    Object.assign(ghostNode.style, {
      position: 'absolute',
      inset: 'auto',
      left: (miniSource.left - parent.left) + 'px',
      top: (miniSource.top - parent.top) + 'px',
      width: miniSource.width + 'px',
      height: miniSource.height + 'px',
      minHeight: miniSource.height + 'px',
      margin: '0',
      padding: getComputedStyle(mini).padding,
      background: 'transparent',
      border: '0',
      boxShadow: 'none',
      visibility: 'visible',
      zIndex: '20',
      pointerEvents: 'none',
    })
    // Lay the ghost above the moving sheet, pinned to the mini-player's viewport slot.
    root.append(ghostNode)
    ghost = ghostNode
  }

  function buildTimeline() {
    const sheetOffset = Math.max(0, source.top)
    // Only transform/opacity: full-screen clip-path rounds repaint on Android WebView.
    addAnimation(sheet, [
      { transform: `translate3d(0, ${sheetOffset}px, 0)` },
      { transform: 'translate3d(0, 0, 0)' },
    ])

    // The original mobile player moves the real artwork node. It does not create
    // a second cover layer, so the mini cover and fullscreen cover never race.
    // sheetOffset compensates for the sheet's own translate so the cover lands on
    // the mini artwork at progress 0 and on its layout slot at progress 1.
    if (cover && coverSource && coverTarget) {
      addAnimation(cover, [
        {
          transformOrigin: '0 0',
          transform: sheetCoverTransform(coverTarget, coverSource, sheetOffset),
        },
        { transformOrigin: '0 0', transform: 'none' },
      ])
    }

    if (ghost) addAnimation(ghost, [
      { opacity: 1 },
      { opacity: 0, offset: .18 },
      { opacity: 0 },
    ])

    // The dismiss handle already sits at the sheet's top edge, so it only fades in.
    if (dismiss) addAnimation(dismiss, [
      { opacity: 0 },
      { opacity: 1, offset: .86 },
      { opacity: 1 },
    ])

    if (nav) {
      const navFrom = navBaseTransform
      const navTo = 'translateY(' + navTravel + 'px)' + (navBaseTransform !== 'none' ? ' ' + navBaseTransform : '')
      addAnimation(nav, [{ transform: navFrom }, { transform: navTo }])
    }

    addAnimation(backdrop, [{ opacity: 0 }, { opacity: 1 }])
    addAnimation(background, [
      { opacity: 0 },
      { opacity: 1, offset: .16 },
      { opacity: 1 },
    ])

    const sourceBottom = source.top + source.height
    const coverBottom = coverTarget ? coverTarget.top + coverTarget.height : 0
    const contentOffset = Math.max(24, sourceBottom - coverBottom)
    for (const item of content) {
      addAnimation(item.node, [
        { opacity: 0, transform: 'translateY(' + contentOffset + 'px)' },
        { opacity: item.opacity, transform: item.transform },
      ])
    }
    builtEasing = timelineEasing
  }

  function render() {
    if (destroyed || !captured) return
    seek(controller.sheetProgress.get())
    // Publish visibility only after the sheet, artwork, scrim and content all
    // share the same progress value.
    root.classList.add('surface-ready')
  }

  function release() {
    const hadCapture = captured
    cancelFrame(render)
    cancelAnimations()
    ghost?.remove()
    ghost = undefined
    restoreIntegratedMiniCover()
    restoreAmbientBackground()
    captured = false
    root.classList.remove('surface-transitioning')
    if (hadCapture) player.dispatchEvent(new Event('mobile-player-resume'))
  }

  function freezeAmbientBackground() {
    if (!document.documentElement.classList.contains('mobile-runtime')) return
    const background = root.querySelector<HTMLElement>('.ambient-background')
    if (!background || background.dataset.transitionFrozen === 'true') return
    background.dataset.transitionFrozen = 'true'
    frozenAmbient = [...background.querySelectorAll<HTMLElement>('.ambient-field, .ambient-sheen, .liquid-blob')].map(node => {
      const saved = {
        node,
        animation: node.style.getPropertyValue('animation'),
        animationPriority: node.style.getPropertyPriority('animation'),
        transform: node.style.getPropertyValue('transform'),
        transformPriority: node.style.getPropertyPriority('transform'),
      }
      const transform = getComputedStyle(node).transform
      node.style.setProperty('animation', 'none', 'important')
      if (transform && transform !== 'none') node.style.setProperty('transform', transform, 'important')
      return saved
    })
  }

  function restoreAmbientBackground() {
    const background = root.querySelector<HTMLElement>('.ambient-background')
    if (!background || background.dataset.transitionFrozen !== 'true') return
    for (const saved of frozenAmbient) {
      if (!saved.node.style) continue
      if (saved.animation) saved.node.style.setProperty('animation', saved.animation, saved.animationPriority)
      else saved.node.style.removeProperty('animation')
      if (saved.transform) saved.node.style.setProperty('transform', saved.transform, saved.transformPriority)
      else saved.node.style.removeProperty('transform')
    }
    frozenAmbient = []
    delete background.dataset.transitionFrozen
  }

  function capture() {
    if (captured) return
    captured = true
    timelineEasing = controller.phase === 'dragging' ? 'linear' : SHEET_EASING
    // Snapshot the ambient field poses before disabling their animations. Removing
    // CSS animations only for the transition makes Android Chrome jump to the base
    // pose at both transition boundaries, which reads as a dark flash.
    freezeAmbientBackground()
    root.classList.add('surface-transitioning')
    player.dispatchEvent(new Event('mobile-player-suspend'))

    measure()
    measureContent()
    hideIntegratedMiniCover()
    createGhost()
    buildTimeline()
    document.documentElement.classList.add('mobile-player-expanded')
    render()

    // Svelte can finish a pending layout update after the open/drag event. Rebuild
    // the paused WAAPI timeline from the settled DOM geometry before the next paint.
    queueMicrotask(remeasure)
  }

  function remeasure() {
    if (destroyed || !captured) return
    const progress = controller.sheetProgress.get()
    const easingChanged = timelineEasing !== builtEasing
    const geometryChanged = measure()
    if (!geometryChanged && !easingChanged) { seek(progress); return }
    cancelAnimations()
    ghost?.remove()
    ghost = undefined
    measureContent()
    hideIntegratedMiniCover()
    createGhost()
    buildTimeline()
    seek(progress)
  }

  const unsubscribeProgress = controller.sheetProgress.on('change', () => frame.render(render))
  const unsubscribeState = controller.subscribe(({ phase }) => {
    if (phase === 'open') {
      release()
      document.documentElement.classList.add('mobile-player-expanded')
      root.classList.add('surface-ready')
      return
    }
    if (phase === 'closed') {
      root.classList.remove('surface-ready')
      document.documentElement.classList.remove('mobile-player-expanded')
      release()
      return
    }
    if (captured && phase === 'dragging' && timelineEasing !== 'linear') {
      timelineEasing = 'linear'
      remeasure()
    }
    capture()
    render()
  })

  function refresh() {
    if (document.hidden) return
    controller.refresh()
    remeasure()
  }
  const media = window.matchMedia('(prefers-reduced-motion: reduce)')
  window.addEventListener('resize', refresh)
  document.addEventListener('visibilitychange', refresh)
  media.addEventListener('change', refresh)

  return {
    destroy() {
      destroyed = true
      unsubscribeProgress()
      unsubscribeState()
      release()
      document.documentElement.classList.remove('mobile-player-expanded')
      window.removeEventListener('resize', refresh)
      document.removeEventListener('visibilitychange', refresh)
      media.removeEventListener('change', refresh)
    },
  }
}
