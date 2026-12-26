import type { CompactTrack } from '../player/queue.ts'

export interface QueueDragHost {
  list: () => HTMLElement | null
  queue: () => readonly CompactTrack[]
  move: (from: number, to: number) => void
  isMobile: () => boolean
}

interface DragSession {
  pointerId: number
  from: number
  to: number
  startX: number
  startY: number
  pointerY: number
  grabOffset: number
  rowHeight: number
  rowTop: number
  centers: number[]
  row: HTMLElement
  rows: HTMLElement[]
  listRect: { top: number; bottom: number; left: number }
  pending: boolean
  settling: boolean
}

const SHIFT_TRANSITION = 'transform 160ms cubic-bezier(.22, 1, .36, 1)'
const SETTLE_TRANSITION = 'transform 150ms cubic-bezier(.22, 1, .36, 1)'

function rowElements(list: HTMLElement): HTMLElement[] {
  return Array.from(list.querySelectorAll<HTMLElement>('[data-queue-index]'))
}

export function createQueueDrag(host: QueueDragHost) {
  let session: DragSession | null = null
  let frame = 0
  let settleTimer: ReturnType<typeof setTimeout> | undefined
  let suppressClickUntil = 0
  let destroyed = false

  function clearRow(row: HTMLElement): void {
    row.classList.remove('is-shifting')
    row.style.transform = ''
    row.style.transition = ''
  }

  function clearAll(list: HTMLElement): void {
    list.classList.remove('is-reordering')
    for (const row of rowElements(list)) {
      row.classList.remove('is-dragging')
      clearRow(row)
    }
  }

  function detach(): void {
    window.removeEventListener('pointermove', pointerMove)
    window.removeEventListener('pointerup', pointerUp)
    window.removeEventListener('pointercancel', pointerCancel)
  }

  function stopFrame(): void {
    if (frame) cancelAnimationFrame(frame)
    frame = 0
  }

  function start(s: DragSession, event: PointerEvent): void {
    const list = host.list()
    if (!list) { cleanup(); return }
    const rowRect = s.row.getBoundingClientRect()
    const listRect = list.getBoundingClientRect()
    s.pending = false
    s.listRect = { top: listRect.top, bottom: listRect.bottom, left: listRect.left }
    s.rows = rowElements(list)
    s.rowHeight = rowRect.height || 60
    s.rowTop = rowRect.top - listRect.top + list.scrollTop
    s.grabOffset = Math.max(0, Math.min(s.rowHeight, s.startY - rowRect.top))
    s.centers = s.rows.map(row => {
      const rect = row.getBoundingClientRect()
      return rect.top - listRect.top + list.scrollTop + rect.height / 2
    })
    suppressClickUntil = performance.now() + 320
    list.classList.add('is-reordering')
    s.row.classList.add('is-dragging')
    s.row.style.transition = 'none'
    try { s.row.setPointerCapture(event.pointerId) } catch {}
    apply(s)
    frame = requestAnimationFrame(tick)
  }

  function apply(s: DragSession): void {
    const list = host.list()
    if (!list) return
    const pointerContent = s.pointerY - s.listRect.top + list.scrollTop
    const delta = pointerContent - s.grabOffset - s.rowTop
    const rows = s.rows
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i]!
      if (i === s.from) {
        row.classList.add('is-dragging')
        row.style.transition = 'none'
        row.style.transform = `translate3d(0, ${delta.toFixed(1)}px, 0)`
        continue
      }
      let offset = 0
      if (s.from < s.to && i > s.from && i <= s.to) offset = -s.rowHeight
      else if (s.from > s.to && i >= s.to && i < s.from) offset = s.rowHeight
      if (offset) {
        row.classList.add('is-shifting')
        row.style.transition = SHIFT_TRANSITION
        row.style.transform = `translate3d(0, ${offset.toFixed(1)}px, 0)`
      } else {
        row.classList.remove('is-shifting')
        row.style.transform = ''
        row.style.transition = ''
      }
    }
  }

  function tick(): void {
    frame = 0
    const s = session
    const list = host.list()
    if (!s || !list || s.pending || s.settling) return
    const rect = s.listRect
    const edge = 44
    let speed = 0
    if (s.pointerY < rect.top + edge) speed = -Math.min(11, (rect.top + edge - s.pointerY) / 3)
    else if (s.pointerY > rect.bottom - edge) speed = Math.min(11, (s.pointerY - rect.bottom + edge) / 3)
    if (speed) {
      const before = list.scrollTop
      list.scrollTop = Math.max(0, Math.min(list.scrollHeight - list.clientHeight, list.scrollTop + speed))
      if (list.scrollTop !== before) apply(s)
    }
    frame = requestAnimationFrame(tick)
  }

  function pointerMove(event: PointerEvent): void {
    const s = session
    if (!s || event.pointerId !== s.pointerId) return
    s.pointerY = event.clientY
    if (s.pending) {
      const dx = event.clientX - s.startX
      const dy = event.clientY - s.startY
      if (Math.abs(dy) < 4) return
      if (Math.abs(dx) > Math.abs(dy) * 1.6) { cleanup(); return }
      start(s, event)
      return
    }
    if (s.settling) return
    if (event.cancelable) event.preventDefault()
    const list = host.list()
    if (!list) return
    const pointerContent = s.pointerY - s.listRect.top + list.scrollTop
    let nearest = 0
    let best = Number.POSITIVE_INFINITY
    for (let i = 0; i < s.centers.length; i++) {
      const distance = Math.abs(s.centers[i]! - pointerContent)
      if (distance < best) { best = distance; nearest = i }
    }
    s.to = Math.max(0, Math.min(host.queue().length - 1, nearest))
    apply(s)
  }

  function pointerUp(event: PointerEvent): void { finish(event.pointerId, false) }
  function pointerCancel(event: PointerEvent): void { finish(event.pointerId, true) }

  function cleanup(): void {
    detach()
    stopFrame()
    const list = host.list()
    if (list) clearAll(list)
    session = null
  }

  function settle(s: DragSession, commit: boolean): void {
    const list = host.list()
    const rows = s.rows
    s.settling = true
    const target = commit ? s.to : s.from
    const targetDelta = commit && list
      ? (s.centers[target] ?? s.rowTop + s.rowHeight / 2) - s.rowHeight / 2 - s.rowTop
      : 0
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i]!
      if (i === s.from) {
        row.classList.remove('is-dragging')
        row.classList.add('is-shifting')
        row.style.transition = SETTLE_TRANSITION
        row.style.transform = `translate3d(0, ${targetDelta.toFixed(1)}px, 0)`
      } else if (!commit) {
        row.classList.remove('is-shifting')
        row.style.transition = SHIFT_TRANSITION
        row.style.transform = ''
      }
    }
    clearTimeout(settleTimer)
    settleTimer = setTimeout(() => {
      settleTimer = undefined
      if (destroyed) return
      if (commit && target !== s.from) host.move(s.from, target)
      const node = host.list()
      if (node) clearAll(node)
      session = null
    }, 150)
  }

  function finish(pointerId: number, cancelled: boolean): void {
    const s = session
    if (!s || pointerId !== s.pointerId) return
    detach()
    stopFrame()
    try { if (s.row.hasPointerCapture(pointerId)) s.row.releasePointerCapture(pointerId) } catch {}
    if (s.pending) { cleanup(); return }
    suppressClickUntil = performance.now() + 240
    if (cancelled || s.to === s.from) { settle(s, false); return }
    settle(s, true)
  }

  function pointerDown(event: PointerEvent, index: number): void {
    if (destroyed || session || settleTimer) return
    if (event.pointerType === 'mouse' && event.button !== 0) return
    if (host.queue().length < 2) return
    const target = event.target instanceof Element ? event.target : null
    const handle = target?.closest('.queue-drag-handle')
    if (!handle) {
      if (host.isMobile() || event.pointerType !== 'mouse') return
      if (target?.closest('button, a, input, [role="button"], .queue-item-artist')) return
    }
    const row = event.currentTarget instanceof HTMLElement ? event.currentTarget : null
    if (!row) return
    session = {
      pointerId: event.pointerId,
      from: index,
      to: index,
      startX: event.clientX,
      startY: event.clientY,
      pointerY: event.clientY,
      grabOffset: 0,
      rowHeight: 60,
      rowTop: 0,
      centers: [],
      row,
      rows: [],
      listRect: { top: 0, bottom: 0, left: 0 },
      pending: !handle,
      settling: false,
    }
    window.addEventListener('pointermove', pointerMove, { passive: false })
    window.addEventListener('pointerup', pointerUp)
    window.addEventListener('pointercancel', pointerCancel)
    if (handle) {
      event.preventDefault()
      start(session, event)
    }
  }

  function ignoreClick(): boolean { return performance.now() < suppressClickUntil }

  function cancel(): void {
    clearTimeout(settleTimer)
    settleTimer = undefined
    const s = session
    if (s) {
      try { if (s.row.hasPointerCapture(s.pointerId)) s.row.releasePointerCapture(s.pointerId) } catch {}
    }
    cleanup()
  }

  function destroy(): void {
    destroyed = true
    cancel()
  }

  return { pointerDown, ignoreClick, cancel, destroy }
}
