import { mobileSheet } from './mobile-interaction.ts'
import { preloadCover } from '../utils/image.ts'

import { desktopMotionTiming as motion, reducedMotion } from './motion-tokens.ts'
export { motion, reducedMotion }

/** Solve a CSS cubic-bezier(x1, y1, x2, y2) into a JS easing function for Svelte transitions. */
export function bezierEasing(x1: number, y1: number, x2: number, y2: number): (x: number) => number {
  const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
  const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
  const sampleX = (t: number) => ((ax * t + bx) * t + cx) * t
  const sampleY = (t: number) => ((ay * t + by) * t + cy) * t
  const sampleDX = (t: number) => (3 * ax * t + 2 * bx) * t + cx
  return (x: number) => {
    let t = Math.max(0, Math.min(1, x))
    for (let i = 0; i < 6; i++) {
      const dx = sampleX(t) - x
      if (Math.abs(dx) < 1e-5) break
      const d = sampleDX(t)
      if (Math.abs(d) < 1e-6) break
      t -= dx / d
    }
    if (t < 0 || t > 1 || Number.isNaN(t)) {
      let lo = 0, hi = 1
      t = Math.max(0, Math.min(1, x))
      for (let i = 0; i < 14; i++) {
        const v = sampleX(t)
        if (Math.abs(v - x) < 1e-5) break
        if (v < x) lo = t; else hi = t
        t = (lo + hi) / 2
      }
    }
    return sampleY(Math.max(0, Math.min(1, t)))
  }
}

// Mobile player curves reused on PC: quick settle in, soft accelerate out.
const panelEnterEase = bezierEasing(.2, 0, 0, 1)
const panelExitEase = bezierEasing(.32, 0, .2, 1)

export function desktopPanel(node: Element, options: { duration?: number } = {}, context: { direction?: 'in' | 'out' | 'both' } = {}) {
  if (document.documentElement.classList.contains('mobile-runtime') && node.matches('.am-more-menu, .am-secondary-sheet, .login-card[data-bottom-panel]')) return mobileSheet(node as HTMLElement, options, context)
  if (document.documentElement.classList.contains('mobile-runtime') || reducedMotion()) return { duration: 0 }
  const isMenu = node.getAttribute('role') === 'menu' || node.classList.contains('am-more-menu')
  const leaving = context.direction === 'out'
  const duration = options.duration ?? (isMenu ? (leaving ? 180 : motion.menu) : (leaving ? 220 : motion.panel))
  const offset = isMenu ? 6 : 12
  // Individual translate/scale properties compose with any transform-based centering.
  return {
    duration,
    easing: leaving ? panelExitEase : panelEnterEase,
    css: (t: number) => `opacity:${t};translate:0 ${(1 - t) * offset}px;scale:${0.97 + 0.03 * t};`,
  }
}

export function replaceAnimation() {
  let current: Animation | null = null
  let generation = 0
  return {
    run(node: HTMLElement, frames: Keyframe[], options: KeyframeAnimationOptions, complete?: () => void) {
      const version = ++generation
      current?.cancel()
      const animation = node.animate(frames, options)
      current = animation
      animation.finished.then(() => {
        if (version !== generation) return
        if (options.fill !== 'forwards') { animation.cancel(); current = null }
        complete?.()
      }).catch(() => {})
    },
    cancel() { generation++; current?.cancel(); current = null },
  }
}

export function pageMotion(node: HTMLElement, value: { identity: string; direction: string }) {
  const animation = replaceAnimation()
  let identity = ''
  function update(next: typeof value) {
    if (next.identity === identity) return
    identity = next.identity
    if (document.documentElement.classList.contains('mobile-runtime')) { animation.cancel(); return }
    // 侧边栏切页是同级瞬切：不做透明度淡入，避免内容已就绪却看起来仍在加载
    if (next.direction === 'soft') { animation.cancel(); return }
    // 有待飞入的封面时不横移，否则目标 rect 会被 16px 带偏
    const x = freshOrigin() ? 0 : next.direction === 'back' ? -16 : next.direction === 'forward' ? 16 : 0
    animation.run(node, [{ opacity: .3, transform: `translate(${reducedMotion() ? 0 : x}px, 0)` }, { opacity: 1, transform: 'none' }], { duration: reducedMotion() ? 100 : motion.page, easing: 'cubic-bezier(.2,.8,.2,1)' })
  }
  update(value)
  return { update, destroy: () => animation.cancel() }
}

const handledPresses = new WeakSet<Event>()
export function desktopFeedback(node: HTMLElement) {
  let active: HTMLElement | null = null
  let pointer: number | null = null
  const animation = replaceAnimation()
  const targetSelector = 'button:not([disabled]):not(.artist-link):not(.artist-name):not(.nav-item), [data-motion="card"]'
  function down(event: PointerEvent) {
    if (handledPresses.has(event)) return
    if (pointer !== null || !event.isPrimary || event.button !== 0 || reducedMotion() || document.documentElement.classList.contains('mobile-runtime')) return
    const target = (event.target as Element).closest<HTMLElement>(targetSelector)
    if (!target || target.closest('[role="slider"], input, .track-table tbody, .queue-item, .profile-home__track-list') || target.getAttribute('aria-disabled') === 'true') return
    if (active && active !== target) animation.cancel()
    handledPresses.add(event)
    active = target
    pointer = event.pointerId
    animation.run(target, [{ scale: getComputedStyle(target).scale }, { scale: target.dataset.motion === 'card' ? '.98' : '.96' }], { duration: motion.press, fill: 'forwards', easing: 'ease-out' })
  }
  function up(event: PointerEvent) {
    if (pointer !== event.pointerId) return
    const target = active
    active = null; pointer = null
    if (!target || !target.isConnected || reducedMotion()) { animation.cancel(); return }
    animation.run(target, [{ scale: getComputedStyle(target).scale }, { scale: event.type === 'pointercancel' ? '1' : '1.015', offset: .55 }, { scale: '1' }], { duration: motion.release, easing: 'ease-out' })
  }
  function reset() { active = null; pointer = null; animation.cancel() }
  node.addEventListener('pointerdown', down)
  node.addEventListener('click', rememberCardOrigin, true)
  window.addEventListener('pointerup', up)
  window.addEventListener('pointercancel', up)
  window.addEventListener('blur', reset)
  return { destroy() { reset(); window.removeEventListener('blur', reset); node.removeEventListener('pointerdown', down); node.removeEventListener('click', rememberCardOrigin, true); window.removeEventListener('pointerup', up); window.removeEventListener('pointercancel', up) } }
}

// 卡片 → 详情页封面的共享元素飞入：点击时（捕获阶段，源页面卸载前）记下卡片封面的位置，
// 详情页封面挂载后用 fixed 克隆从源位置飞到目标位置。源 img 保留 data 标记，
// 移动端返回详情时会重新测它的当前位置，把封面反向飞回去。
interface CoverOrigin { rect: DOMRect; src: string; radius: string; at: number; source: HTMLImageElement }
let coverOrigin: CoverOrigin | null = null
let returnCover: { rect: DOMRect; src: string; radius: string } | null = null
/** 点进详情页那张卡的封面地址与卡片 id，返回时用它把封面认回去 */
let cardCoverSrc = ''
let cardId = ''

export function captureReturnCover(hero: HTMLImageElement | null): void {
  returnCover = null
  if (!hero || reducedMotion() || !hero.complete || !hero.naturalWidth) return
  const rect = hero.getBoundingClientRect()
  if (rect.width && rect.height) returnCover = { rect, src: hero.currentSrc || hero.src, radius: getComputedStyle(hero).borderRadius }
}

export function flyReturnCover(target: HTMLElement | null): void {
  const origin = returnCover
  returnCover = null
  if (!origin || !target || !target.isConnected || reducedMotion()) return
  const to = target.getBoundingClientRect()
  if (!to.width || !to.height) return
  const clone = document.createElement('img')
  clone.className = 'shared-cover-flight'
  clone.src = origin.src
  clone.alt = ''
  clone.referrerPolicy = 'no-referrer'
  clone.setAttribute('aria-hidden', 'true')
  Object.assign(clone.style, { position: 'fixed', left: `${to.left}px`, top: `${to.top}px`, width: `${to.width}px`, height: `${to.height}px`, objectFit: 'cover', zIndex: '1100', pointerEvents: 'none', transformOrigin: '0 0', borderRadius: getComputedStyle(target.parentElement!).borderRadius })
  const opacity = target.style.opacity
  target.style.opacity = '0'
  document.body.append(clone)
  const sx = origin.rect.width / to.width, sy = origin.rect.height / to.height
  const animation = clone.animate([
    { transform: `translate3d(${origin.rect.left - to.left}px, ${origin.rect.top - to.top}px, 0) scale(${sx}, ${sy})` },
    { transform: 'translate3d(0, 0, 0) scale(1)' },
  ], { duration: 420, easing: 'cubic-bezier(0.22, 1, 0.36, 1)' })
  animation.finished.catch(() => {}).finally(() => { target.style.opacity = opacity; clone.remove() })
}

function freshOrigin(): CoverOrigin | null {
  return coverOrigin && performance.now() - coverOrigin.at < 800 ? coverOrigin : null
}

/** 详情页返回：等来源卡片重新渲染出来，再把封面飞回它身上（哪来的回哪去） */
export function flyBackToOrigin(): void {
  if (!returnCover || reducedMotion() || document.documentElement.classList.contains('mobile-runtime')) return
  let frames = 0
  const step = () => {
    const target = returnTarget()
    if (target) { flyReturnCover(target); return }
    if (++frames > 45 || !returnCover) { returnCover = null; return }
    requestAnimationFrame(step)
  }
  requestAnimationFrame(step)
}

// 返回页是重新挂载的，点进来时打的那张卡可能已经不在了：
// 依次按「返回标记 → 卡片 id → 封面地址」找回同一张，别退化成漂到别的卡上
function returnTarget(): HTMLElement | null {
  const usable = (node: HTMLElement | null | undefined): node is HTMLElement =>
    !!node?.isConnected && node.getBoundingClientRect().width > 0
  const marked = document.querySelector<HTMLElement>('[data-shared-cover-return="true"]')
  if (usable(marked)) return marked
  if (cardId) {
    const byId = document.querySelector<HTMLElement>(`[data-card-id="${CSS.escape(cardId)}"] img`)
    if (usable(byId)) return byId
  }
  if (!cardCoverSrc) return null
  const want = cardCoverSrc.split('?')[0]
  for (const img of document.querySelectorAll<HTMLImageElement>('#main-content img')) {
    const candidates = [img.currentSrc, img.src, img.dataset.coverSource ?? '']
    if (!candidates.some(src => src && src.split('?')[0] === want)) continue
    if (!usable(img)) continue
    return img
  }
  return null
}

export function hasCoverOrigin(): boolean { return !!freshOrigin() }

export function takeCoverOrigin(): CoverOrigin | null {
  const origin = freshOrigin()
  coverOrigin = null
  return origin
}

export function rememberCardOrigin(event: Event) {
  coverOrigin = null
  if (reducedMotion()) return
  if ((event.target as Element).closest('.library-card-play-btn, .library-card-actions, .library-favorite__play')) return
  const card = (event.target as Element).closest<HTMLElement>('[data-motion="card"], .search-playlist-grid > button')
  if (!card) return
  const composite = Boolean(card.classList?.contains?.('library-favorite'))
  const img = composite
    ? [...(card.querySelectorAll?.<HTMLImageElement>('img') ?? [])].find(node => node.complete && node.naturalWidth > 0 && node.getBoundingClientRect().width > 0) ?? null
    : card.querySelector<HTMLImageElement>('img')
  if (!img?.complete || !img.naturalWidth) return
  const marker = composite ? card.querySelector<HTMLElement>('.library-mosaic') ?? card : img
  const rect = marker.getBoundingClientRect()
  if (!rect.width) return
  const previous = document.querySelector<HTMLElement>('[data-shared-cover-return="true"]')
  if (previous && previous !== marker) previous.removeAttribute('data-shared-cover-return')
  marker.dataset.sharedCoverReturn = 'true'
  const own = composite ? getComputedStyle(card).borderRadius : getComputedStyle(img).borderRadius
  const radius = own && own !== '0px' ? own : getComputedStyle(marker.parentElement!).borderRadius
  void preloadCover(img.dataset?.coverSource || img.currentSrc || img.src, 640)
  coverOrigin = { rect, src: img.currentSrc || img.src, radius, at: performance.now(), source: img }
  cardCoverSrc = img.dataset?.coverSource || img.currentSrc || img.src
  cardId = card.dataset?.cardId ?? ''
}

export function flyCover(target: HTMLElement) {
  // Mobile navigation owns both directions, including already-mounted cached pages.
  if (document.documentElement.classList.contains('mobile-runtime')) return {}
  const origin = freshOrigin()
  if (!origin) return {}
  target.style.opacity = '0'
  document.documentElement.classList.add?.('cover-flight-reveal')
  const clone = document.createElement('img')
  clone.className = 'shared-cover-flight'
  clone.src = origin.src
  clone.alt = ''
  clone.setAttribute('aria-hidden', 'true')
  let animation: Animation | null = null
  let done = false
  const finish = () => {
    if (done) return
    done = true
    target.style.opacity = ''
    clone.remove()
    document.documentElement.classList.remove?.('cover-flight-reveal')
  }
  // 等一帧让详情页完成布局（含滚回顶部）再测目标位置
  const frame = requestAnimationFrame(() => {
    if (coverOrigin === origin) coverOrigin = null
    const to = target.getBoundingClientRect()
    if (!to.width) { finish(); return }
    const from = origin.rect
    const targetRadius = getComputedStyle(target).borderRadius
    Object.assign(clone.style, { position: 'fixed', left: `${to.left}px`, top: `${to.top}px`, width: `${to.width}px`, height: `${to.height}px`, objectFit: 'cover', opacity: '1', visibility: 'visible', zIndex: '1100', pointerEvents: 'none', transformOrigin: '0 0', boxShadow: 'var(--shadow-lg)', borderRadius: targetRadius })
    document.body.append(clone)
    const sx = from.width / to.width, sy = from.height / to.height
    const mobile = document.documentElement.classList.contains('mobile-runtime')
    animation = clone.animate([
      { transform: `translate3d(${from.left - to.left}px, ${from.top - to.top}px, 0) scale(${sx}, ${sy})` },
      { transform: 'translate3d(0, 0, 0) scale(1)' },
    ], { duration: mobile ? 520 : 420, easing: mobile ? 'cubic-bezier(.16,1,.3,1)' : 'cubic-bezier(0.22, 1, 0.36, 1)' })
    animation.finished.then(() => {
      document.documentElement.classList.remove?.('cover-flight-reveal')
      // 真封面未解码完时稍等，避免落位瞬间闪空
      const img = target instanceof HTMLImageElement ? target : null
      Promise.race([img && !img.complete ? img.decode() : Promise.resolve(), new Promise(r => setTimeout(r, 400))]).catch(() => {}).finally(finish)
    }).catch(finish)
  })
  return { destroy() { cancelAnimationFrame(frame); animation?.cancel(); finish() } }
}

const layers: HTMLElement[] = []
const dialogClosers = new Map<HTMLElement, () => void>()
export function dismissTopDialog(): boolean {
  const top = layers.at(-1)
  const close = top && dialogClosers.get(top)
  if (!close) return false
  close()
  return true
}
const mobileIsolation = new Map<HTMLElement, number>()
const bottomPanels = new Map<HTMLElement, () => void>()
export function dialogFocus(node: HTMLElement, close: () => void) {
  const mobile = document.documentElement.classList.contains('mobile-runtime')
  // The secondary sheet already owns focus/isolation. A nested comment dialog
  // must not make the sheet's header and close button inert.
  if (mobile && node.matches('.ly-context-detail--mobile') && node.parentElement?.closest('.am-secondary-context')) {
    return { destroy() {} }
  }
  const previous = document.activeElement as HTMLElement | null
  const isolated: HTMLElement[] = []
  layers.push(node)
  dialogClosers.set(node, close)
  if (mobile) document.documentElement.classList.add('mobile-panel-open')
  if (mobile && node.matches('.queue-panel, .song-menu, .sort-sheet, [data-bottom-panel]')) {
    for (const [panel, dismiss] of bottomPanels) { panel.hidden = true; dismiss() }
    bottomPanels.set(node, close)
  }
  const items = () => [...node.querySelectorAll<HTMLElement>('button:not([disabled]):not([tabindex="-1"]), input:not([disabled]), textarea, select, a[href], [tabindex="0"]')].filter(el => el.getClientRects().length && !el.closest('[inert]'))
  queueMicrotask(() => {
    if (!node.isConnected || layers.at(-1) !== node) return
    if (document.documentElement.classList.contains('mobile-runtime')) {
      let branch: HTMLElement = node
      while (branch.parentElement && branch !== document.body) {
        for (const sibling of branch.parentElement.children) {
          if (!(sibling instanceof HTMLElement) || sibling === branch || (sibling.inert && !mobileIsolation.has(sibling)) || sibling.matches('script, style, [data-window-chrome], [class*="backdrop"], [class*="scrim"]')) continue
          mobileIsolation.set(sibling, (mobileIsolation.get(sibling) || 0) + 1)
          sibling.inert = true
          isolated.push(sibling)
        }
        branch = branch.parentElement
      }
    }
    const initialFocus = mobile && node.matches('.ly-context-detail--mobile') ? node : items()[0] || node
    initialFocus.focus({ preventScroll: true })
  })
  function key(event: KeyboardEvent) {
    if (layers.at(-1) !== node) return
    if (event.key === 'Escape') { event.preventDefault(); event.stopImmediatePropagation(); close() }
    if (event.key === 'Tab') {
      const list = items(), first = list[0], last = list.at(-1)
      if (!first) { event.preventDefault(); node.focus(); return }
      if (event.shiftKey && (document.activeElement === first || !node.contains(document.activeElement))) { event.preventDefault(); last?.focus() }
      else if (!event.shiftKey && (document.activeElement === last || !node.contains(document.activeElement))) { event.preventDefault(); first.focus() }
    }
  }
  window.addEventListener('keydown', key, true)
  return { destroy() {
    const top = layers.at(-1) === node
    const index = layers.indexOf(node)
    if (index >= 0) layers.splice(index, 1)
    dialogClosers.delete(node)
    if (mobile && !layers.length) document.documentElement.classList.remove('mobile-panel-open')
    bottomPanels.delete(node)
    isolated.forEach(element => {
      const owners = (mobileIsolation.get(element) || 1) - 1
      if (owners) mobileIsolation.set(element, owners)
      else { mobileIsolation.delete(element); element.inert = false }
    })
    window.removeEventListener('keydown', key, true)
    if (top && previous?.isConnected) queueMicrotask(() => {
      if (!previous.closest('[inert]')) previous.focus({ preventScroll: true })
    })
  } }
}
