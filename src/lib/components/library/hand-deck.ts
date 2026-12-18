import {
  HAND_DAMP_SPEED,
  HAND_DEADZONE_PC,
  HAND_DEADZONE_TOUCH,
  HAND_SPRING_OMEGA,
  damp,
  getRestingPose,
  glowForCard,
  handPoseTransform,
  hitTestRestingSlots,
  inertiaFromVelocity,
  stepCriticalSpring,
  type HandCardInfo,
} from './hand-motion.ts'

export interface HandDeckHost {
  stage: () => HTMLElement | null
  cards: () => readonly HandCardInfo[]
  focus: () => number
  setFocus: (index: number) => void
  isMobile: () => boolean
  open: () => void
  orbs?: () => { primary: HTMLElement | null; secondary: HTMLElement | null }
}

interface CardPhysics {
  x: number
  y: number
  rot: number
  scale: number
  op: number
  br: number
  dealAt: number
}

interface PointerState {
  id: number
  touch: boolean
  startX: number
  startY: number
  lastX: number
  lastTime: number
  dragVel: number
  dragging: boolean
}

export function createHandDeck(host: HandDeckHost) {
  let signature = ''
  let physics: CardPhysics[] = []
  let deckPos = 0
  let deckVel = 0
  let hovered: number | null = null
  let pointer: PointerState | null = null
  let suppressClickUntil = 0
  let lastTickIndex = -1
  let glowPrimary: [number, number, number] = [244, 114, 182]
  let glowSecondary: [number, number, number] = [45, 212, 191]
  let tucked = false
  let disposed = false

  const cards = () => host.cards()
  const total = () => cards().length
  const clampIndex = (index: number) => {
    const n = total()
    return n ? Math.max(0, Math.min(n - 1, index)) : 0
  }
  const stage = () => host.stage()
  const isMobile = () => host.isMobile()

  function buildPhysics(mode: 'deal' | 'return', targetIndex = clampIndex(host.focus())): void {
    const n = total()
    const now = performance.now()
    const mobile = isMobile()
    deckPos = targetIndex
    deckVel = 0
    hovered = null
    lastTickIndex = targetIndex
    physics = new Array<CardPhysics>(n)
    for (let i = 0; i < n; i++) {
      const rest = getRestingPose(i, targetIndex, mobile)
      if (mode === 'return') {
        physics[i] = i === targetIndex
          ? { x: rest.x, y: rest.y, rot: rest.rot, scale: rest.scale, op: rest.op, br: rest.br, dealAt: 0 }
          : { x: 0, y: rest.y + 40, rot: 0, scale: 0.88, op: 0, br: rest.br, dealAt: now + 90 + Math.abs(i - targetIndex) * 26 }
      } else {
        physics[i] = { x: 0, y: rest.y + 64, rot: 0, scale: 0.88, op: 0, br: rest.br, dealAt: now + i * 26 }
      }
    }
  }

  function resetTuck(): void {
    tucked = false
    const node = stage()
    if (!node) return
    for (let i = 0; i < node.children.length; i++) (node.children[i] as HTMLElement).style.visibility = ''
  }

  function sync(nextSignature: string): void {
    if (nextSignature === signature && physics.length === total()) return
    signature = nextSignature
    resetTuck()
    buildPhysics('deal')
  }

  function returnTo(id: string, nextSignature: string): void {
    const index = cards().findIndex(card => card.id === id)
    signature = nextSignature
    resetTuck()
    if (index >= 0) host.setFocus(index)
    buildPhysics('return', index >= 0 ? index : clampIndex(host.focus()))
  }

  function tuck(): void {
    tucked = true
    hovered = null
    const node = stage()
    const active = clampIndex(host.focus())
    const el = node?.children[active] as HTMLElement | undefined
    if (el) el.style.visibility = 'hidden'
  }

  function tick(now: number, dt: number): void {
    if (disposed) return
    const node = stage()
    const n = total()
    if (!node || !n) return
    const mobile = isMobile()
    const active = clampIndex(host.focus())
    if (!pointer?.dragging) {
      const [nextPos, nextVel] = stepCriticalSpring(deckPos, deckVel, active, HAND_SPRING_OMEGA, dt)
      deckPos = nextPos
      deckVel = nextVel
    }
    const focusCard = cards()[active]
    if (focusCard) {
      const target = glowForCard(focusCard)
      for (let c = 0; c < 3; c++) {
        glowPrimary[c] = damp(glowPrimary[c]!, target.primary[c]!, HAND_DAMP_SPEED, dt)
        glowSecondary[c] = damp(glowSecondary[c]!, target.secondary[c]!, HAND_DAMP_SPEED, dt)
      }
      const orbs = host.orbs?.()
      if (orbs?.primary) orbs.primary.style.backgroundColor = `rgb(${Math.round(glowPrimary[0])}, ${Math.round(glowPrimary[1])}, ${Math.round(glowPrimary[2])})`
      if (orbs?.secondary) orbs.secondary.style.backgroundColor = `rgb(${Math.round(glowSecondary[0])}, ${Math.round(glowSecondary[1])}, ${Math.round(glowSecondary[2])})`
    }
    const hov = !pointer?.dragging && !mobile && !tucked ? hovered : null
    const nodes = node.children
    for (let i = 0; i < n && i < nodes.length; i++) {
      const el = nodes[i] as HTMLElement
      const p = physics[i]
      if (!p) continue
      el.classList.toggle('is-hovered', hov === i && i !== active)
      el.classList.toggle('is-center-hovered', hov === i && i === active)
      if (now < p.dealAt) {
        el.style.opacity = '0'
        continue
      }
      const rest = getRestingPose(i, deckPos, mobile)
      let targetX = rest.x
      let targetY = rest.y
      let targetRot = rest.rot
      let targetScale = rest.scale
      let targetOp = rest.op
      let targetBr = rest.br
      const isCenter = i === active
      if (tucked) {
        if (!isCenter) {
          targetX += (i < active ? -1 : 1) * 26
          targetY += 72
          targetScale *= 0.88
          targetOp = 0
        }
      } else if (hov !== null) {
        if (hov === i) {
          if (isCenter) {
            targetScale += 0.015
          } else {
            targetY -= 9
            targetRot *= 0.85
            targetScale += 0.02
            targetBr = 1.02
            targetOp = Math.min(1, rest.op + 0.12)
          }
        } else {
          const dist = i - hov
          if (Math.abs(dist) === 1) targetX += dist < 0 ? -3 : 3
        }
      }
      const speed = tucked ? 11 : HAND_DAMP_SPEED
      p.x = damp(p.x, targetX, speed, dt)
      p.y = damp(p.y, targetY, speed, dt)
      p.rot = damp(p.rot, targetRot, speed, dt)
      p.scale = damp(p.scale, targetScale, speed, dt)
      p.op = damp(p.op, targetOp, tucked ? 13 : HAND_DAMP_SPEED, dt)
      p.br = damp(p.br, targetBr, HAND_DAMP_SPEED, dt)
      const z = String(rest.z)
      if (el.style.zIndex !== z) el.style.zIndex = z
      el.style.opacity = Math.max(0, Math.min(1, p.op)).toFixed(3)
      el.style.filter = `brightness(${p.br.toFixed(3)})`
      el.style.transform = handPoseTransform(p)
      el.style.pointerEvents = rest.op <= 0.05 ? 'none' : ''
    }
  }

  function pointerDown(event: PointerEvent): void {
    if (tucked || (event.pointerType === 'mouse' && event.button !== 0)) return
    const target = event.target as Element | null
    if (target?.closest('.hand-more')) return
    pointer = {
      id: event.pointerId,
      touch: event.pointerType === 'touch' || isMobile(),
      startX: event.clientX,
      startY: event.clientY,
      lastX: event.clientX,
      lastTime: performance.now(),
      dragVel: 0,
      dragging: false,
    }
  }

  function pointerMove(event: PointerEvent): void {
    const node = stage()
    if (!node) return
    if (!pointer) {
      if (tucked || event.pointerType === 'touch' || isMobile()) return
      const rect = node.getBoundingClientRect()
      if (!rect.width || !rect.height) return
      hovered = hitTestRestingSlots(event.clientX, event.clientY, rect, total(), deckPos, isMobile())
      return
    }
    if (event.pointerId !== pointer.id) return
    const totalDx = event.clientX - pointer.startX
    const totalDy = event.clientY - pointer.startY
    if (!pointer.dragging) {
      const deadzone = pointer.touch ? HAND_DEADZONE_TOUCH : HAND_DEADZONE_PC
      if (Math.abs(totalDx) <= deadzone) return
      if (pointer.touch && Math.abs(totalDy) > Math.abs(totalDx) * 1.2) { pointer = null; return }
      pointer.dragging = true
      hovered = null
      node.classList.add('is-dragging')
      try { node.setPointerCapture(pointer.id) } catch {}
    }
    event.preventDefault()
    const now = performance.now()
    const deltaX = event.clientX - pointer.lastX
    const dt = Math.max(0.008, (now - pointer.lastTime) / 1000)
    const pxPerCard = pointer.touch ? 78 : 112
    let nextPos = deckPos - deltaX / pxPerCard
    const maxIdx = Math.max(0, total() - 1)
    if (nextPos < 0) nextPos *= 0.30
    else if (nextPos > maxIdx) nextPos = maxIdx + (nextPos - maxIdx) * 0.30
    deckPos = nextPos
    const instant = (-deltaX / pxPerCard) / dt
    pointer.dragVel = pointer.dragVel * 0.45 + instant * 0.55
    pointer.lastX = event.clientX
    pointer.lastTime = now
    const nearest = Math.max(0, Math.min(maxIdx, Math.round(deckPos)))
    if (nearest !== lastTickIndex) {
      lastTickIndex = nearest
      host.setFocus(nearest)
    }
  }

  function pointerUp(event: PointerEvent | null, cancelled = false): void {
    if (!pointer) return
    const state = pointer
    pointer = null
    const node = stage()
    if (node) {
      node.classList.remove('is-dragging')
      try { if (node.hasPointerCapture(state.id)) node.releasePointerCapture(state.id) } catch {}
    }
    if (!state.dragging) {
      if (cancelled || !event || !node) return
      const rect = node.getBoundingClientRect()
      const hit = hitTestRestingSlots(event.clientX, event.clientY, rect, total(), deckPos, isMobile())
      if (hit !== null && hit !== clampIndex(host.focus())) {
        suppressClickUntil = performance.now() + 180
        host.setFocus(hit)
      }
      return
    }
    suppressClickUntil = performance.now() + 220
    const maxIdx = Math.max(0, total() - 1)
    let target: number
    if (cancelled) target = Math.max(0, Math.min(maxIdx, Math.round(deckPos)))
    else {
      const idle = performance.now() - state.lastTime > 90
      const inertia = idle ? 0 : inertiaFromVelocity(state.dragVel)
      target = Math.max(0, Math.min(maxIdx, Math.round(deckPos + inertia)))
    }
    deckVel = 0
    lastTickIndex = target
    host.setFocus(target)
  }

  function pointerLeave(): void {
    if (!pointer?.dragging) hovered = null
  }

  function move(step: number): void {
    if (tucked || !total()) return
    const active = clampIndex(host.focus())
    const next = Math.max(0, Math.min(total() - 1, active + step))
    if (next !== active) host.setFocus(next)
  }

  function keydown(event: KeyboardEvent): void {
    if (event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey || tucked) return
    const node = stage()
    if (!node || !node.getClientRects().length) return
    const targetEl = event.target instanceof Element ? event.target : null
    if (targetEl?.closest('input, textarea, select, [contenteditable="true"], [role="dialog"], .cab-create-menu, .playlist-action-sheet, .song-menu')) return
    if (event.key === 'ArrowLeft') { event.preventDefault(); move(-1); return }
    if (event.key === 'ArrowRight') { event.preventDefault(); move(1); return }
    if (event.key !== 'Enter') return
    if (targetEl?.closest('button, a, input, textarea, select, [role="button"]')) return
    const active = document.activeElement
    if (active && active !== document.body && !active.closest('.hand-shell') && active.closest('button, a, input, textarea, select, [role="button"]')) return
    event.preventDefault()
    host.open()
  }

  function ignoreClick(): boolean {
    return performance.now() < suppressClickUntil
  }

  function clearClickSuppress(): void {
    suppressClickUntil = 0
  }

  function destroy(): void {
    disposed = true
    pointer = null
    hovered = null
    physics = []
  }

  return { sync, returnTo, tuck, resetTuck, tick, pointerDown, pointerMove, pointerUp, pointerLeave, keydown, ignoreClick, clearClickSuppress, destroy }
}
