import { cancelFrame, frame } from 'motion'
import type { PlayerSurfaceController } from './controller.ts'
import { clampProgress, coverFrame, squareCoverRect, surfaceFrame, type SurfaceRect } from './geometry.ts'

export function renderPlayerSurface(root: HTMLElement, controller: PlayerSurfaceController) {
  const sheet = root.querySelector<HTMLElement>('.ly-container')!
  const player = root.querySelector<HTMLElement>('.apple-music-player')!
  const cover = root.querySelector<HTMLElement>('.am-flying-cover')
  const backdrop = root.querySelector<HTMLElement>('.m-player-backdrop')
  const background = root.querySelector<HTMLElement>('.am-bg')
  const nav = document.querySelector<HTMLElement>('.mobile-tab-bar')
  const integrated = document.querySelector<HTMLElement>('.mobile-integrated-player')
  const mini = integrated ?? document.querySelector<HTMLElement>('.mobile-mini-player')
  const integratedInNav = Boolean(integrated && nav?.contains(integrated))
  const miniCover = mini?.querySelector<HTMLElement>('.mini-player-artwork')
  const saved = new Map<HTMLElement, Map<string, { value: string; priority: string }>>()
  let source: SurfaceRect
  let miniSource: SurfaceRect | undefined
  let sourceRadius = 0
  let coverSource: SurfaceRect | undefined
  let coverTarget: SurfaceRect | undefined
  let coverSourceRadius = 0
  let coverTargetRadius = 0
  let viewport = { width: innerWidth, height: innerHeight }
  let shared: HTMLElement | undefined
  let ghost: HTMLElement | undefined
  let captured = false
  let wasOpen = false
  let returning = false
  let returnNavTravel = 0
  let returnNavRest = ''
  let destroyed = false
  let content: Array<{ node: HTMLElement; opacity: number; transform: string }> = []

  function set(node: HTMLElement | null | undefined, property: string, value: string) {
    if (!node) return
    let properties = saved.get(node)
    if (!properties) { properties = new Map(); saved.set(node, properties) }
    if (!properties.has(property)) properties.set(property, {
      value: node.style.getPropertyValue(property), priority: node.style.getPropertyPriority(property),
    })
    node.style.setProperty(property, value, 'important')
  }

  function restoreProperty(node: HTMLElement | null | undefined, property: string) {
    if (!node) return
    const original = saved.get(node)?.get(property)
    if (!original) return
    if (original.value) node.style.setProperty(property, original.value, original.priority)
    else node.style.removeProperty(property)
  }

  function restore() {
    saved.forEach((properties, node) => properties.forEach((_original, property) => restoreProperty(node, property)))
    saved.clear()
  }

  function clone(node: HTMLElement, className: string) {
    const visual = node.cloneNode(true) as HTMLElement
    visual.className = `${node.className} ${className}`
    visual.inert = true
    visual.setAttribute('aria-hidden', 'true')
    for (const element of [visual, ...visual.querySelectorAll<HTMLElement>('[id], [tabindex]')]) {
      element.removeAttribute('id')
      element.removeAttribute('tabindex')
    }
    Object.assign(visual.style, {
      position: 'absolute', inset: 'auto', margin: '0', transition: 'none', pointerEvents: 'none',
      visibility: 'visible', transformOrigin: '0 0', transform: 'none',
    })
    root.append(visual)
    return visual
  }

  function measure() {
    const rootClasses = document.documentElement.classList
    let expandedNavTop = 0
    if (returning && nav) {
      set(nav, 'transition', 'none')
      expandedNavTop = nav.getBoundingClientRect().top
      rootClasses.remove('mobile-player-expanded')
      const rest = getComputedStyle(nav).transform
      returnNavRest = rest === 'none' ? '' : rest
      returnNavTravel = expandedNavTop - nav.getBoundingClientRect().top
    }
    viewport = { width: innerWidth, height: innerHeight }
    miniSource = mini?.getBoundingClientRect()
    source = (integratedInNav ? nav?.getBoundingClientRect() : miniSource) ?? { left: 0, top: viewport.height, width: viewport.width, height: 0 }
    const from = miniCover?.getBoundingClientRect()
    const to = cover?.getBoundingClientRect()
    coverSource = from?.width && from.height ? squareCoverRect(from) : undefined
    coverTarget = to?.width && to.height ? squareCoverRect(to) : undefined
    const radius = (node: HTMLElement | null | undefined, width: number): number => {
      if (!node) return 0
      const value = getComputedStyle(node).borderTopLeftRadius
      const parsed = parseFloat(value)
      return Number.isFinite(parsed) ? Math.max(0, Math.min(width / 2, value.includes('%') ? width * parsed / 100 : parsed)) : 0
    }
    coverSourceRadius = radius(miniCover, from?.width ?? 0)
    coverTargetRadius = radius(cover, to?.width ?? 0)
    // 从来源胶囊自身的圆角开始收，展开过程中逐渐收成直角的全屏。
    sourceRadius = radius(integratedInNav ? nav : mini, Math.min(source.width, source.height))
    if (returning && nav) rootClasses.add('mobile-player-expanded')
  }

  function measureContent() {
    content = [...root.querySelectorAll<HTMLElement>('.am-track-info, .am-corner-info, .am-bottom-controls, .am-mobile-footer, .am-more-shell, .am-mobile-like, .am-lyrics-area')].map(node => {
      const style = getComputedStyle(node)
      return { node, opacity: Number(style.opacity), transform: style.transform === 'none' ? '' : style.transform }
    })
  }

  function capture() {
    if (captured) return
    captured = true
    returning = wasOpen
    wasOpen = false
    root.classList.add('surface-transitioning')
    player.dispatchEvent(new Event('mobile-player-suspend'))
    if (integratedInNav && !returning) {
      set(nav, 'transition', 'none')
      set(nav, 'transform', 'none')
    }
    measure()
    measureContent()
    if (mini && !integratedInNav) {
      ghost = clone(mini, 'player-surface-mini')
      ghost.querySelector<HTMLElement>('.mini-player-artwork')?.style.setProperty('visibility', 'hidden')
      Object.assign(ghost.style, {
        left: `${miniSource?.left ?? source.left}px`, top: `${miniSource?.top ?? source.top}px`, width: `${miniSource?.width ?? source.width}px`, height: `${miniSource?.height ?? source.height}px`,
        minHeight: `${miniSource?.height ?? source.height}px`, padding: getComputedStyle(mini).padding,
        background: 'transparent', border: '0', boxShadow: 'none', zIndex: '20',
      })
    }
    if (cover && coverSource && coverTarget) {
      shared = clone(cover, 'player-surface-cover')
      Object.assign(shared.style, {
        left: '0', top: '0', width: `${coverTarget.width}px`, height: `${coverTarget.width}px`,
        borderRadius: getComputedStyle(cover).borderRadius, opacity: '1', zIndex: '30',
      })
      set(cover, 'visibility', 'hidden')
      if (integratedInNav || returning) set(miniCover, 'visibility', 'hidden')
    }
    document.documentElement.classList.add('mobile-player-expanded')
    // A mode click can have a pending Svelte layout update in this same event.
    queueMicrotask(remeasure)
  }

  function release() {
    cancelFrame(render)
    restore()
    shared?.remove()
    ghost?.remove()
    shared = ghost = undefined
    captured = false
    root.classList.remove('surface-transitioning')
    player.dispatchEvent(new Event('mobile-player-resume'))
  }

  function render() {
    if (destroyed || !captured) return
    const p = clampProgress(controller.sheetProgress.get())
    const visual = surfaceFrame(p, source, viewport, sourceRadius)
    set(nav, 'transition', 'none')
    set(sheet, 'clip-path', visual.clipPath)
    // Match the dock only near the origin, then use the ambient player's dark
    // foundation. A growing white page-colored sheet must never flash beneath
    // the incoming artwork palette (especially in Android's light theme).
    const dockWeight = 100 * (1 - clampProgress(p / .18))
    const base = `color-mix(in srgb, var(--bg-surface) ${dockWeight}%, #171719)`
    const classic = mini && !integratedInNav && !mini.closest('.floating-dock')
    const alpha = classic ? 84 + p * 16 : returning && !integratedInNav ? visual.backgroundOpacity * 100 : 100
    set(sheet, 'background-color', `color-mix(in srgb, ${base} ${alpha}%, transparent)`)
    const navTransform = returning
      ? `translateY(${p * returnNavTravel}px)${returnNavRest ? ` ${returnNavRest}` : ''}`
      : integratedInNav ? `translateY(${p * Math.max(0, viewport.height - source.top)}px)` : visual.navTransform
    set(nav, 'transform', navTransform)
    set(backdrop, 'opacity', `${visual.backdropOpacity}`)
    set(background, 'opacity', `${visual.backgroundOpacity}`)
    if (ghost) ghost.style.opacity = `${visual.miniOpacity}`
    for (const { node, opacity, transform } of content) {
      set(node, 'transition', 'none')
      set(node, 'opacity', `${opacity * visual.contentOpacity}`)
      set(node, 'transform', `translateY(${24 * (1 - p)}px) ${transform}`)
    }
    if (shared && coverSource && coverTarget) {
      const next = coverFrame(p, coverSource, coverTarget, coverSourceRadius, coverTargetRadius)
      shared.style.transform = `translate(${next.left}px, ${next.top}px) scale(${next.scale})`
      shared.style.borderRadius = `${next.radius}px`
    }
    // Publish visibility only after clip, scrim, content and artwork agree.
    root.classList.add('surface-ready')
  }

  const unsubscribeProgress = controller.sheetProgress.on('change', () => frame.render(render))
  const unsubscribeState = controller.subscribe(({ phase }) => {
    if (phase === 'open') {
      release(); wasOpen = true
      document.documentElement.classList.add('mobile-player-expanded')
      root.classList.add('surface-ready')
      return
    }
    if (phase === 'closed') {
      if (returning) render()
      // Hide the outgoing surface before removing its last clipping frame.
      root.classList.remove('surface-ready')
      document.documentElement.classList.remove('mobile-player-expanded')
      release()
      return
    }
    capture()
    render()
  })

  function remeasure() {
    if (!destroyed && captured) {
      // Only restore the properties required for measurement. Clearing the
      // sheet clip, scrim or cover visibility here exposes an uncomposed frame.
      restoreProperty(nav, 'transform')
      for (const { node } of content) {
        restoreProperty(node, 'opacity')
        restoreProperty(node, 'transform')
      }
      if (integratedInNav && !returning) {
        set(nav, 'transition', 'none')
        set(nav, 'transform', 'none')
      }
      measure()
      measureContent()
      if (cover && shared && coverTarget) {
        shared.style.width = shared.style.height = `${coverTarget.width}px`
        set(cover, 'visibility', 'hidden')
        if (integratedInNav || returning) set(miniCover, 'visibility', 'hidden')
      }
      if (ghost) Object.assign(ghost.style, { left: `${miniSource?.left ?? source.left}px`, top: `${miniSource?.top ?? source.top}px`, width: `${miniSource?.width ?? source.width}px`, height: `${miniSource?.height ?? source.height}px` })
      render()
    }
  }
  function refresh() {
    if (document.hidden) return
    controller.refresh()
    remeasure()
  }
  const media = window.matchMedia('(prefers-reduced-motion: reduce)')
  window.addEventListener('resize', refresh)
  document.addEventListener('visibilitychange', refresh)
  media.addEventListener('change', refresh)

  return { destroy() {
    destroyed = true
    unsubscribeProgress()
    unsubscribeState()
    release()
    document.documentElement.classList.remove('mobile-player-expanded')
    window.removeEventListener('resize', refresh)
    document.removeEventListener('visibilitychange', refresh)
    media.removeEventListener('change', refresh)
  } }
}
