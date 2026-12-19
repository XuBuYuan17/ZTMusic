import { reducedMotion } from './desktop-motion.ts'

export function placeLyricMenu(anchor: { left: number; right: number; bottom: number }, width: number, height: number, viewportWidth: number, viewportHeight: number, topInset = 0) {
  const margin = 12
  const menuWidth = Math.min(width, Math.max(0, viewportWidth - margin * 2))
  const maxHeight = Math.max(0, viewportHeight - topInset - margin * 2)
  const right = anchor.right + 10
  const left = right + menuWidth <= viewportWidth - margin ? right : anchor.left - menuWidth - 10
  return {
    left: Math.max(margin, Math.min(left, viewportWidth - menuWidth - margin)),
    top: Math.max(topInset + margin, Math.min(anchor.bottom - Math.min(height, maxHeight), viewportHeight - Math.min(height, maxHeight) - margin)),
    width: menuWidth,
    maxHeight,
  }
}

export function placePointMenu(point: { x: number; y: number }, width: number, height: number, viewportWidth: number, viewportHeight: number, topInset = 0) {
  const margin = 12
  const menuWidth = Math.min(Math.max(0, width), Math.max(0, viewportWidth - margin * 2))
  const maxHeight = Math.max(0, viewportHeight - topInset - margin * 2)
  const menuHeight = Math.min(Math.max(0, height), maxHeight)
  const minTop = Math.min(viewportHeight, topInset + margin)
  const maxLeft = Math.max(margin, viewportWidth - menuWidth - margin)
  const maxTop = Math.max(minTop, viewportHeight - menuHeight - margin)
  return {
    left: Math.max(margin, Math.min(point.x, maxLeft)),
    top: Math.max(minTop, Math.min(point.y, maxTop)),
    width: menuWidth,
    maxHeight,
  }
}

export function menuKeyIndex(key: string, current: number, count: number): number | null {
  if (!count) return null
  if (key === 'Home') return 0
  if (key === 'End') return count - 1
  if (key === 'ArrowDown') return (current + 1) % count
  if (key === 'ArrowUp') return current <= 0 ? count - 1 : current - 1
  return null
}

type AnchorMenuOptions = { kind: 'anchor'; anchor: HTMLElement; close: () => void; width?: number; maxHeight?: number }
type PointMenuOptions = { kind: 'point'; x: number; y: number; close: () => void; width?: number; maxHeight?: number }
export type MenuPositionOptions = AnchorMenuOptions | PointMenuOptions

function windowChromeInset(): number {
  const root = document.documentElement
  return root.classList.contains('is-desktop')
    ? parseFloat(getComputedStyle(root).getPropertyValue('--win-ctrl-safe-top')) || 0
    : 0
}

/** One positioning engine for button-anchored menus and pointer context menus. */
export function menuPosition(node: HTMLElement, initial: MenuPositionOptions) {
  let options = initial

  function moveToLayer() {
    if (options.kind !== 'anchor') return
    const layer = options.anchor.closest<HTMLElement>('.pm-focus')
    if (layer && node.parentElement !== layer) layer.append(node)
  }

  function position() {
    if (document.documentElement.classList.contains('mobile-runtime')) return
    if (options.kind === 'anchor' && !options.anchor.isConnected) return

    const width = options.width ?? 240
    const height = Math.max(node.scrollHeight, node.offsetHeight) + 2
    const inset = windowChromeInset()
    const rect = options.kind === 'point'
      ? placePointMenu({ x: options.x, y: options.y }, width, height, window.innerWidth, window.innerHeight, inset)
      : placeLyricMenu(options.anchor.getBoundingClientRect(), width, height, window.innerWidth, window.innerHeight, inset)

    Object.assign(node.style, {
      left: `${rect.left}px`,
      top: `${rect.top}px`,
      width: `${rect.width}px`,
      maxHeight: `${Math.min(rect.maxHeight, options.maxHeight ?? (options.kind === 'anchor' ? Math.min(620, window.innerHeight * 0.82) : rect.maxHeight))}px`,
    })
  }

  function outside(event: PointerEvent) {
    if (!(event.target instanceof Node)) return
    if (node.contains(event.target)) return
    if (options.kind === 'anchor' && options.anchor.contains(event.target)) return
    options.close()
  }

  function key(event: KeyboardEvent) {
    const items = [...node.querySelectorAll<HTMLButtonElement>('button:not(:disabled)')]
      .filter(item => item.getClientRects().length > 0)
    const index = menuKeyIndex(event.key, items.indexOf(document.activeElement as HTMLButtonElement), items.length)
    if (index === null) return
    event.preventDefault()
    event.stopPropagation()
    items[index]?.focus({ preventScroll: true })
    items[index]?.scrollIntoView({ block: 'nearest' })
  }

  moveToLayer()
  position()
  const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(position)
  observer?.observe(node)
  window.addEventListener('resize', position)
  window.addEventListener('scroll', position, true)
  document.addEventListener('pointerdown', outside, true)
  node.addEventListener('keydown', key)

  return {
    update(next: MenuPositionOptions) {
      const changed = options.kind !== next.kind
        || options.width !== next.width
        || options.maxHeight !== next.maxHeight
        || (options.kind === 'point' && next.kind === 'point' && (options.x !== next.x || options.y !== next.y))
        || (options.kind === 'anchor' && next.kind === 'anchor' && options.anchor !== next.anchor)
      options = next
      moveToLayer()
      if (changed) position()
    },
    destroy() {
      observer?.disconnect()
      window.removeEventListener('resize', position)
      window.removeEventListener('scroll', position, true)
      document.removeEventListener('pointerdown', outside, true)
      node.removeEventListener('keydown', key)
    },
  }
}

type LyricMenuOptions = { anchor: HTMLElement; close: () => void; width?: number }

/** Backwards-compatible anchor adapter used by the desktop player menu. */
export function lyricMenu(node: HTMLElement, options: LyricMenuOptions) {
  const positioned = menuPosition(node, { kind: 'anchor', ...options })
  return {
    update(next: LyricMenuOptions) {
      positioned.update({ kind: 'anchor', ...next })
    },
    destroy() {
      positioned.destroy()
      node.remove()
    },
  }
}

export function lyricMenuTransition(_node: Element) {
  return { duration: reducedMotion() ? 0 : 150, css: (t: number) => `opacity:${t};transform:translateY(${(1 - t) * 4}px)` }
}
