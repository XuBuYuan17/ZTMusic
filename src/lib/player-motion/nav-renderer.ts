import { cancelFrame, frame } from 'motion'
import type { PlayerSurfaceController } from './controller.ts'
import { clampProgress } from './geometry.ts'
import { navIconFrame, navMorphFrame } from './nav-geometry.ts'

/** One clipped surface, with the actual configured dock SVGs handed off to
 * their destination icons. No layout reads in the progress callback. */
export function renderNavMorph(root: HTMLElement, controller: PlayerSurfaceController) {
  const sourceDock = document.querySelector<HTMLElement>('.mobile-tab-bar')
  const surface = root.querySelector<HTMLElement>('.nav-morph-surface')!
  const panel = root.querySelector<HTMLElement>('.nav-card')!
  const flights = root.querySelector<HTMLElement>('.nav-flights')!
  const scrim = root.querySelector<HTMLElement>('.nav-card-backdrop')!
  if (!sourceDock) { controller.reset(); return { destroy() {} } }
  const dock: HTMLElement = sourceDock
  const floating = dock.classList.contains('floating')
  root.classList.toggle('surface-floating', floating)
  const source = dock.getBoundingClientRect()
  const target = panel.getBoundingClientRect()
  const viewport = { width: innerWidth, height: innerHeight }
  const radius = (node: HTMLElement, rect: DOMRect) => {
    const value = getComputedStyle(node).borderTopLeftRadius
    return Math.min(rect.width / 2, rect.height / 2, (parseFloat(value) || 0) * (value.includes('%') ? rect.width / 100 : 1))
  }
  const sourceRadius = radius(dock, source), targetRadius = radius(panel, target)
  const originalOpacity = dock.style.getPropertyValue('opacity')
  const originalOpacityPriority = dock.style.getPropertyPriority('opacity')
  const originalTransition = dock.style.getPropertyValue('transition')
  const originalTransitionPriority = dock.style.getPropertyPriority('transition')
  const entries = [...dock.querySelectorAll<HTMLElement>('.mobile-tab[data-view]')].flatMap(button => {
    const id = button.dataset.view
    const from = button.querySelector<HTMLElement>('.mobile-tab__icon')
    const to = [...panel.querySelectorAll<HTMLElement>('[data-nav-view]')].find(node => node.dataset.navView === id)?.querySelector<HTMLElement>('.nav-entry__icon')
    const svg = from?.querySelector('svg')
    if (!from || !to || !svg) return []
    const start = from.getBoundingClientRect(), end = to.getBoundingClientRect()
    if (!start.width || !end.width) return []
    const flight = document.createElement('span')
    flight.append(svg.cloneNode(true))
    Object.assign(flight.style, { position: 'absolute', left: '0', top: '0', width: end.width + 'px', height: end.height + 'px', color: getComputedStyle(from).color, transformOrigin: '0 0', display: 'grid', placeItems: 'center' })
    const graphic = flight.querySelector('svg')!
    graphic.style.width = graphic.style.height = '100%'
    flights.append(flight)
    const label = button.querySelector<HTMLElement>('.mobile-tab__label')
    let labelFlight: HTMLElement | undefined
    if (label && label.getBoundingClientRect().width > 0) {
      const rect = label.getBoundingClientRect(), style = getComputedStyle(label)
      labelFlight = document.createElement('span')
      labelFlight.textContent = label.textContent
      Object.assign(labelFlight.style, { position: 'absolute', left: rect.left + 'px', top: rect.top + 'px', fontSize: style.fontSize, fontWeight: style.fontWeight, lineHeight: style.lineHeight, color: style.color, whiteSpace: 'nowrap' })
      flights.append(labelFlight)
    }
    return [{ to, flight, labelFlight, start, end }]
  })
  let destroyed = false
  const restore = (name: string, value: string, priority: string) => value ? dock.style.setProperty(name, value, priority) : dock.style.removeProperty(name)
  function render() {
    if (destroyed) return
    const p = clampProgress(controller.sheetProgress.get())
    const visual = navMorphFrame(p, source, target, viewport, sourceRadius, targetRadius, floating)
    const inFlight = controller.phase !== 'open'
    surface.style.clipPath = visual.clipPath
    panel.style.setProperty('--nav-body-opacity', String(visual.bodyOpacity))
    scrim.style.opacity = String(visual.scrimOpacity)
    flights.style.visibility = inFlight ? 'visible' : 'hidden'
    for (const item of entries) {
      item.to.style.visibility = inFlight ? 'hidden' : ''
      const icon = navIconFrame(p, item.start, item.end)
      item.flight.style.transform = `translate3d(${icon.x}px,${icon.y}px,0) scale(${icon.scale})`
      if (item.labelFlight) item.labelFlight.style.opacity = String(visual.labelOpacity)
    }
    if (p > .001) {
      dock.style.setProperty('transition', 'none', 'important')
      dock.style.setProperty('opacity', '0', 'important')
      root.classList.add('nav-ready')
    } else {
      root.classList.remove('nav-ready')
      restore('opacity', originalOpacity, originalOpacityPriority)
      restore('transition', originalTransition, originalTransitionPriority)
    }
  }
  const offProgress = controller.sheetProgress.on('change', () => frame.render(render))
  const offPhase = controller.subscribe(({ phase }) => {
    render()
    if (phase === 'open' && !root.contains(document.activeElement)) root.focus({ preventScroll: true })
  })
  // A changed viewport invalidates both measured rectangles. Return to the dock
  // rather than displaying stale geometry after rotation or keyboard resize.
  const resize = () => controller.reset()
  window.addEventListener('resize', resize)
  return { destroy() {
    destroyed = true
    cancelFrame(render)
    offProgress(); offPhase()
    root.classList.remove('nav-ready')
    restore('opacity', originalOpacity, originalOpacityPriority)
    restore('transition', originalTransition, originalTransitionPriority)
    entries.forEach(item => { item.to.style.visibility = ''; item.flight.remove(); item.labelFlight?.remove() })
    window.removeEventListener('resize', resize)
  } }
}
