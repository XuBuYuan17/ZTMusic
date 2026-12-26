import {
  HAND_DAMP_SPEED,
  HAND_DEADZONE_PC,
  HAND_DEADZONE_TOUCH,
  HAND_SPRING_OMEGA,
  buildEnterPhysics,
  damp,
  getRestingPose,
  glowForCard,
  handPoseTransform,
  hitTestRestingSlots,
  hoverPose,
  inertiaFromVelocity,
  releaseDeckVelocity,
  stepCriticalSpring,
  type HandCardInfo,
  type HandCardPhysics,
  type HandEnterMap,
} from './hand-motion.ts'

export interface HandDeckHost {
  stage: () => HTMLElement | null
  cards: () => readonly HandCardInfo[]
  focus: () => number
  setFocus: (index: number) => void
  isMobile: () => boolean
  open: () => void
  orbs?: () => { primary: HTMLElement | null; secondary: HTMLElement | null }
  wake?: () => void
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
  let physics: HandCardPhysics[] = []
  let deckPos = 0
  let deckVel = 0
  let hovered: number | null = null
  let hoverCandidate: number | null = null
  let hoverCandidateAt = 0
  let pointerPos: { x: number; y: number } | null = null
  let wasMoving = false
  const HOVER_INTENT_MS = 55
  let pointer: PointerState | null = null
  let suppressClickUntil = 0
  let lastTickIndex = -1
  let glowPrimary: [number, number, number] = [244, 114, 182]
  let glowSecondary: [number, number, number] = [45, 212, 191]
  let glowKey = ''
  let tucked = false
  let disposed = false
  let lastStyle: Array<string | undefined> = []

  const wake = () => host.wake?.(); const cards = () => host.cards()
  const total = () => cards().length
  const clampIndex = (index: number) => {
    const n = total()
    return n ? Math.max(0, Math.min(n - 1, index)) : 0
  }
  const stage = () => host.stage()
  const isMobile = () => host.isMobile()
  const isMoving = () => Math.abs(deckPos - clampIndex(host.focus())) > 0.002 || Math.abs(deckVel) > 0.015

  function hitAt(x: number, y: number): number | null {
    const node = stage()
    if (!node) return null
    const rect = node.getBoundingClientRect()
    if (!rect.width || !rect.height) return null
    return hitTestRestingSlots(x, y, rect, total(), deckPos, false)
  }

  // 落位时只在指针仍落在同一张牌上时保留悬停，避免切牌结束后误点亮滑到指针下的新牌
  function settleHover(): void {
    if (tucked || pointer?.dragging || isMobile() || !pointerPos) hovered = null
    else {
      const hit = hitAt(pointerPos.x, pointerPos.y)
      hovered = hit === hovered ? hit : null
    }
    hoverCandidate = hovered
  }

  // 悬停意图：快速扫过手牌时保持原有悬停，停留片刻才切换，避免跨牌时来回抽动
  function queueHover(next: number | null, at: number): void {
    if (next === hoverCandidate) return
    hoverCandidate = next
    hoverCandidateAt = at
  }

  function buildPhysics(mode: 'deal' | 'return', targetIndex = clampIndex(host.focus())): void {
    const n = total()
    const now = performance.now()
    const mobile = isMobile()
    deckPos = targetIndex
    deckVel = 0
    hovered = null
    hoverCandidate = null
    lastTickIndex = targetIndex
    physics = new Array<HandCardPhysics>(n); lastStyle = []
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

  function enterFrom(rects: HandEnterMap, nextSignature: string): void {
    signature = nextSignature
    resetTuck()
    const target = clampIndex(host.focus())
    const node = stage()
    const rect = node?.getBoundingClientRect()
    const cab = node?.closest('.cab')?.getBoundingClientRect()
    const center = rect ? { x: rect.left + rect.width / 2 - (cab?.left ?? 0), y: rect.top + rect.height / 2 - (cab?.top ?? 0) } : null
    deckPos = target; deckVel = 0; hovered = null; hoverCandidate = null; lastTickIndex = target
    physics = buildEnterPhysics(cards(), rects, center, target, isMobile(), performance.now()); lastStyle = []
  }

  function resetTuck(): void {
    tucked = false
    const node = stage()
    if (!node) return
    for (let i = 0; i < node.children.length; i++) (node.children[i] as HTMLElement).style.visibility = ''; wake()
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
    hoverCandidate = null
    const node = stage()
    const active = clampIndex(host.focus())
    const el = node?.children[active] as HTMLElement | undefined
    if (el) el.style.visibility = 'hidden'; wake()
  }

  function tick(now: number, dt: number): boolean {
    if (disposed) return false
    const node = stage()
    const n = total()
    if (!node || !n) return false
    const mobile = isMobile()
    const active = clampIndex(host.focus())
    if (!pointer?.dragging) {
      const [nextPos, nextVel] = stepCriticalSpring(deckPos, deckVel, active, HAND_SPRING_OMEGA, dt)
      deckPos = nextPos
      deckVel = nextVel
    }
    const moving = isMoving()
    if (wasMoving && !moving) settleHover()
    wasMoving = moving
    if (!moving && hoverCandidate !== hovered && now - hoverCandidateAt >= HOVER_INTENT_MS) hovered = hoverCandidate
    let wrote = false, glowPending = false
    const focusCard = cards()[active]
    if (focusCard) {
      const target = glowForCard(focusCard)
      for (let c = 0; c < 3; c++) {
        glowPrimary[c] = damp(glowPrimary[c]!, target.primary[c]!, HAND_DAMP_SPEED, dt)
        glowSecondary[c] = damp(glowSecondary[c]!, target.secondary[c]!, HAND_DAMP_SPEED, dt)
      }
      const pr = Math.round(glowPrimary[0]), pg = Math.round(glowPrimary[1]), pb = Math.round(glowPrimary[2])
      const sr = Math.round(glowSecondary[0]), sg = Math.round(glowSecondary[1]), sb = Math.round(glowSecondary[2])
      const key = `${pr},${pg},${pb}|${sr},${sg},${sb}`
      const targetKey = `${Math.round(target.primary[0])},${Math.round(target.primary[1])},${Math.round(target.primary[2])}|${Math.round(target.secondary[0])},${Math.round(target.secondary[1])},${Math.round(target.secondary[2])}`
      if (key !== glowKey) {
        glowKey = key
        wrote = true
        const orbs = host.orbs?.()
        if (orbs?.primary) orbs.primary.style.backgroundColor = `rgb(${pr}, ${pg}, ${pb})`
        if (orbs?.secondary) orbs.secondary.style.backgroundColor = `rgb(${sr}, ${sg}, ${sb})`
        node.style.setProperty('--hand-glow-a', `rgba(${pr}, ${pg}, ${pb}, .22)`)
        node.style.setProperty('--hand-glow-b', `rgba(${sr}, ${sg}, ${sb}, .16)`)
      }
      glowPending = key !== targetKey
    }
    const hov = !pointer?.dragging && !mobile && !tucked ? hovered : null
    const nodes = node.children; let dealPending = false
    for (let i = 0; i < n && i < nodes.length; i++) {
      const el = nodes[i] as HTMLElement
      const p = physics[i]
      if (!p) continue
      if (now < p.dealAt) {
        dealPending = true; el.classList.remove('is-hovered', 'is-center-hovered')
        if (el.style.opacity !== '0') { el.style.opacity = '0'; wrote = true }
        continue
      }
      const rest = getRestingPose(i, deckPos, mobile)
      const classHover = hov === i
      el.classList.toggle('is-hovered', classHover && rest.absD > 0.45)
      el.classList.toggle('is-center-hovered', classHover && !moving && rest.absD <= 0.45)
      const neighbor = hov !== null && hov !== i && Math.abs(i - hov) === 1 ? (i < hov ? -1 : 1) : 0
      const pose = hoverPose(rest, hov === i, neighbor)
      let targetX = pose.x
      let targetY = pose.y
      let targetRot = pose.rot
      let targetScale = pose.scale
      let targetOp = pose.op
      let targetBr = pose.br
      const isCenter = i === active
      if (tucked && !isCenter) {
        targetX += (i < active ? -1 : 1) * 26
        targetY += 72
        targetScale *= 0.88
        targetOp = 0
      }
      const speed = tucked ? 11 : HAND_DAMP_SPEED
      p.x = damp(p.x, targetX, speed, dt)
      p.y = damp(p.y, targetY, speed, dt)
      p.rot = damp(p.rot, targetRot, speed, dt)
      p.scale = damp(p.scale, targetScale, speed, dt)
      p.op = damp(p.op, targetOp, tucked ? 13 : HAND_DAMP_SPEED, dt)
      p.br = damp(p.br, targetBr, HAND_DAMP_SPEED, dt)
      const z = String(rest.z); if (el.style.zIndex !== z) el.style.zIndex = z
      const opacity = Math.max(0, Math.min(1, p.op)).toFixed(3), dimOpacity = (1 - p.br).toFixed(3)
      if (opacity === '0.000' && lastStyle[i]?.startsWith('0.000|')) { if (el.style.willChange) el.style.willChange = ''; continue }
      const transform = handPoseTransform(p), pe = rest.op <= 0.05 ? 'none' : '', key = `${opacity}|${dimOpacity}|${transform}|${pe}`
      if (lastStyle[i] !== key) { lastStyle[i] = key; wrote = true; el.style.opacity = opacity; el.style.transform = transform; el.style.pointerEvents = pe; const dim = ((el as unknown as { __handDim?: HTMLElement | null }).__handDim ??= (el.querySelector?.('.hand-dim') as HTMLElement | null) ?? null); if (dim) dim.style.opacity = dimOpacity; if (p.op > 0.05) { if (el.style.willChange !== 'transform, opacity') el.style.willChange = 'transform, opacity'; if (dim && dim.style.willChange !== 'opacity') dim.style.willChange = 'opacity' } }
    }
    const keep = Boolean(pointer?.dragging) || moving || dealPending || wrote || glowPending || (!moving && hoverCandidate !== hovered)
    if (!keep) for (let i = 0; i < n && i < nodes.length; i++) { const el = nodes[i] as HTMLElement; if (el.style.willChange) el.style.willChange = ''; const d = (el as unknown as { __handDim?: HTMLElement | null }).__handDim; if (d?.style.willChange) d.style.willChange = '' }
    return keep
  }

  function pointerDown(event: PointerEvent): void {
    if (tucked || (event.pointerType === 'mouse' && event.button !== 0)) return
    const target = event.target as Element | null
    if (target?.closest('.hand-more')) return
    pointerPos = event.pointerType === 'touch' ? null : { x: event.clientX, y: event.clientY }
    if (event.pointerType !== 'touch') {
      const hit = hitAt(event.clientX, event.clientY)
      if (hit !== null) { hovered = hit; hoverCandidate = hit }
    }
    pointer = {
      id: event.pointerId,
      touch: event.pointerType === 'touch' || isMobile(),
      startX: event.clientX,
      startY: event.clientY,
      lastX: event.clientX,
      lastTime: performance.now(),
      dragVel: 0,
      dragging: false,
    }; wake()
  }

  function pointerMove(event: PointerEvent): void {
    const node = stage()
    if (!node) return
    if (!pointer) {
      if (tucked || event.pointerType === 'touch' || isMobile()) return
      pointerPos = { x: event.clientX, y: event.clientY }
      if (isMoving()) return
      queueHover(hitAt(event.clientX, event.clientY), performance.now()); wake()
      return
    }
    if (event.pointerId !== pointer.id) return
    if (!pointer.touch) pointerPos = { x: event.clientX, y: event.clientY }
    const totalDx = event.clientX - pointer.startX
    const totalDy = event.clientY - pointer.startY
    if (!pointer.dragging) {
      const deadzone = pointer.touch ? HAND_DEADZONE_TOUCH : HAND_DEADZONE_PC
      if (Math.abs(totalDx) <= deadzone) return
      if (pointer.touch && Math.abs(totalDy) > Math.abs(totalDx) * 1.2) { pointer = null; return }
      pointer.dragging = true
      hovered = null
      hoverCandidate = null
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
    }; wake()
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
      if (!state.touch) pointerPos = { x: event.clientX, y: event.clientY }
      const hit = hitAt(event.clientX, event.clientY)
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
    deckVel = cancelled ? 0 : releaseDeckVelocity(deckPos, state.dragVel, target, HAND_SPRING_OMEGA)
    lastTickIndex = target
    host.setFocus(target); wake()
  }

  function pointerLeave(): void {
    pointerPos = null
    if (!pointer?.dragging) { hovered = null; hoverCandidate = null; wake() }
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
    pointerPos = null
    hovered = null
    hoverCandidate = null
    wasMoving = false
    glowKey = ''
    physics = []
  }

  return { sync, returnTo, enterFrom, tuck, resetTuck, tick, pointerDown, pointerMove, pointerUp, pointerLeave, keydown, ignoreClick, clearClickSuppress, destroy }
}
