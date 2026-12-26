import { cubicIn } from 'svelte/easing'
import { isAndroidRuntime } from '../utils/runtime.ts'
import { hapticTap } from '../utils/haptics.ts'

export type SwipeDirection = 'horizontal' | 'vertical' | null

import { reducedMotion as reduced, mobileSheetTiming, gestureReturnTiming } from './motion-tokens.ts'
export { mobileSheetTiming }

export function dampedOut(t: number): number {
  const c = 0.55
  return 1 + (c + 1) * Math.pow(t - 1, 3) + c * Math.pow(t - 1, 2)
}

export function createMobileSwipe(horizontal = false) {
  let start: { x: number; y: number } | null = null
  let direction: SwipeDirection = null
  let dx = 0
  let dy = 0
  return {
    start(x: number, y: number) { start = { x, y }; direction = null; dx = 0; dy = 0 },
    move(x: number, y: number) {
      if (!start) return { x: 0, y: 0, direction: null }
      dx = x - start.x; dy = y - start.y
      if (!direction && Math.max(Math.abs(dx), Math.abs(dy)) >= 10) {
        direction = Math.abs(dx) > Math.abs(dy) * 1.25 ? 'horizontal' : 'vertical'
      }
      return { x: horizontal && direction === 'horizontal' ? dx : 0, y: direction === 'vertical' ? Math.max(0, dy) : 0, direction }
    },
    end(): 'next' | 'previous' | 'dismiss' | null {
      if (!start) return null
      start = null
      if (horizontal && direction === 'horizontal' && Math.abs(dx) >= 64) return dx < 0 ? 'next' : 'previous'
      if (direction === 'vertical' && dy >= 100) return 'dismiss'
      return null
    },
    cancel() { start = null; direction = null; dx = 0; dy = 0 },
  }
}

/** A handle owns dismissal; the cover also owns horizontal track changes. */
export function mobileDrag(node: HTMLElement, options: { close: () => void; next?: () => void; previous?: () => void; target?: () => HTMLElement | null; blocked?: () => boolean; panel?: boolean }) {
  const swipe = createMobileSwipe(!!options.next)
  let pointer: number | null = null
  let moved = false
  let target: HTMLElement | null = null
  let animation: Animation | undefined
  let clickTimer: ReturnType<typeof setTimeout> | undefined
  let dismissing = false
  let generation = 0
  let dragX = 0
  let dragY = 0
  function reset() {
    if (target) { clearTranslate(target); target.style.removeProperty('transition') }
    dragX = 0
    dragY = 0
  }
  function down(event: PointerEvent) {
    if (!document.documentElement.classList.contains('mobile-runtime') || dismissing || pointer !== null || options.blocked?.() || !event.isPrimary || event.button !== 0) return
    const control = (event.target as Element).closest('button, a, input, textarea, select, [role="slider"], [contenteditable="true"]')
    if (control && control !== node) return
    clearTimeout(clickTimer)
    generation++; animation?.cancel(); reset()
    pointer = event.pointerId; moved = false
    target = null
    swipe.start(event.clientX, event.clientY)
    node.setPointerCapture(event.pointerId)
  }
  function move(event: PointerEvent) {
    if (event.pointerId !== pointer) return
    const delta = swipe.move(event.clientX, event.clientY)
    moved ||= delta.direction !== null
    if (!moved) return
    target = delta.direction === 'horizontal' ? node : (options.target?.() ?? (options.panel ? node.parentElement : node))
    if (target) { target.style.transition = 'none'; dragX = delta.x * 0.4; dragY = delta.y; setTranslate(target, dragX, dragY) }
  }
  function finish(event: PointerEvent) {
    if (event.pointerId !== pointer) return
    const cancelled = event.type !== 'pointerup'
    if (!cancelled) move(event)
    const result = cancelled ? (swipe.cancel(), null) : swipe.end()
    pointer = null
    if (node.hasPointerCapture(event.pointerId)) node.releasePointerCapture(event.pointerId)
    if (moved) clickTimer = setTimeout(() => { moved = false }, 350)
    if (result === 'dismiss') {
      dismissing = true
      if (options.panel && target && !reduced()) {
        animation = target.animate([translateFrame(dragX, dragY), translateFrame(0, target.getBoundingClientRect().height)], { duration: mobileSheetTiming.exit, easing: 'cubic-bezier(.4,0,.2,1)', fill: 'forwards' })
        const version = generation, panel = target
        animation.finished.then(() => {
          if (version !== generation) return
          panel.dataset.sheetDismissed = 'true'
          options.close()
        }).catch(() => {
          if (version !== generation) return
          dismissing = false; reset()
        })
      } else options.close()
      return
    }
    reset()
    if (result === 'next') options.next?.()
    if (result === 'previous') options.previous?.()
    if (target && moved && !reduced()) {
      animation = target.animate([translateFrame(dragX, dragY), translateFrame(0, 0)], gestureReturnTiming)
    }
  }
  function click(event: MouseEvent) { if (moved) { event.preventDefault(); event.stopImmediatePropagation(); moved = false } }
  node.addEventListener('pointerdown', down)
  node.addEventListener('pointermove', move)
  node.addEventListener('pointerup', finish)
  node.addEventListener('pointercancel', finish)
  node.addEventListener('lostpointercapture', finish)
  node.addEventListener('click', click, true)
  return { destroy() {
    generation++; clearTimeout(clickTimer)
    animation?.cancel(); swipe.cancel(); reset()
    if (pointer !== null && node.hasPointerCapture(pointer)) node.releasePointerCapture(pointer)
    node.removeEventListener('pointerdown', down); node.removeEventListener('pointermove', move)
    node.removeEventListener('pointerup', finish); node.removeEventListener('pointercancel', finish)
    node.removeEventListener('lostpointercapture', finish); node.removeEventListener('click', click, true)
  } }
}

export function mobileLongPress(node: HTMLElement, options: { enabled: () => boolean; open: (event: PointerEvent) => void }) {
  let pointer: number | null = null
  let timer: ReturnType<typeof setTimeout> | undefined
  let start = { x: 0, y: 0 }
  let suppressClick = false
  function cancel() { clearTimeout(timer); timer = undefined; pointer = null }
  function down(event: PointerEvent) {
    if (!options.enabled() || !event.isPrimary || event.button !== 0 || pointer !== null) return
    const control = (event.target as Element).closest('button, a, input, textarea, select')
    if (control && control !== node) return
    suppressClick = false
    pointer = event.pointerId
    start = { x: event.clientX, y: event.clientY }
    timer = setTimeout(() => {
      timer = undefined
      if (pointer !== null && options.enabled()) { suppressClick = true; hapticTap(12); options.open(event) }
    }, 500)
  }
  function move(event: PointerEvent) {
    if (event.pointerId === pointer && Math.hypot(event.clientX - start.x, event.clientY - start.y) >= 10) { suppressClick = true; cancel() }
  }
  function up(event: PointerEvent) {
    if (event.pointerId !== pointer) return
    move(event)
    cancel()
  }
  function click(event: MouseEvent) {
    if (suppressClick && event.detail !== 0) { event.preventDefault(); event.stopImmediatePropagation(); suppressClick = false }
  }
  node.addEventListener('pointerdown', down)
  node.addEventListener('click', click, true)
  window.addEventListener('pointermove', move, true)
  window.addEventListener('pointerup', up, true)
  window.addEventListener('pointercancel', up, true)
  window.addEventListener('blur', cancel)
  window.addEventListener('scroll', cancel, true)
  return { destroy() {
    cancel()
    node.removeEventListener('pointerdown', down)
    node.removeEventListener('click', click, true)
    window.removeEventListener('pointermove', move, true)
    window.removeEventListener('pointerup', up, true)
    window.removeEventListener('pointercancel', up, true)
    window.removeEventListener('blur', cancel)
    window.removeEventListener('scroll', cancel, true)
  } }
}

export function mobileViewport(_node: HTMLElement) {
  const root = document.documentElement
  const viewport = window.visualViewport
  let baseline = window.innerHeight
  let scheduled = 0
  let active = true
  let lastKeyboard: boolean | null = null
  let lastHeight = ''
  let lastTop = ''
  function sync() {
    scheduled = 0
    if (!active) return
    const editing = !!document.activeElement?.matches('input:not([type="range"]), textarea, [contenteditable="true"]')
    if (!editing) baseline = window.innerHeight
    const height = viewport?.height ?? window.innerHeight
    const keyboard = editing && (viewport?.scale ?? 1) < 1.1 && Math.max(baseline, window.innerHeight) - height > 120
    if (keyboard !== lastKeyboard) { lastKeyboard = keyboard; root.classList.toggle('mobile-keyboard-open', keyboard) }
    const nextHeight = `${keyboard ? height : window.innerHeight}px`
    if (nextHeight !== lastHeight) { lastHeight = nextHeight; root.style.setProperty('--mobile-viewport-height', nextHeight) }
    const nextTop = `${viewport?.offsetTop ?? 0}px`
    if (nextTop !== lastTop) { lastTop = nextTop; root.style.setProperty('--mobile-viewport-top', nextTop) }
  }
  // visualViewport 在键盘动画期间逐帧派发；合并到下一帧并跳过未变化的值，避免整页反复重排。
  function update() { if (active && !scheduled) scheduled = requestAnimationFrame(sync) }
  viewport?.addEventListener('resize', update)
  viewport?.addEventListener('scroll', update)
  window.addEventListener('resize', update)
  document.addEventListener('focusin', update); document.addEventListener('focusout', update)
  sync()
  return { destroy() {
    active = false
    if (scheduled) cancelAnimationFrame(scheduled)
    scheduled = 0
    viewport?.removeEventListener('resize', update); viewport?.removeEventListener('scroll', update)
    window.removeEventListener('resize', update)
    document.removeEventListener('focusin', update); document.removeEventListener('focusout', update)
    root.classList.remove('mobile-keyboard-open')
    root.style.removeProperty('--mobile-viewport-height'); root.style.removeProperty('--mobile-viewport-top')
  } }
}

const individualTranslate = typeof CSS === 'undefined' || typeof CSS.supports !== 'function' || CSS.supports('translate', '0px 0px')

export function setTranslate(node: HTMLElement, x: number, y: number): void {
  if (individualTranslate) node.style.translate = `${x}px ${y}px`
  else node.style.transform = `translate3d(${x}px, ${y}px, 0)`
}

export function clearTranslate(node: HTMLElement): void {
  node.style.removeProperty(individualTranslate ? 'translate' : 'transform')
}

export function translateFrame(x: number, y: number): Keyframe {
  return individualTranslate ? { translate: `${x}px ${y}px` } : { transform: `translate3d(${x}px, ${y}px, 0)` }
}

function sheetTransformCss(x: string, yPercent: number): string {
  return individualTranslate ? `translate: ${x} ${yPercent}%` : `transform: translate(${x}, ${yPercent}%)`
}

/**
 * 移动端面板从底部进入，与把手向下关闭保持同一方向。
 * 桌面端与 reduced-motion 下返回 duration: 0，桌面那套 CSS slideIn 照常跑。
 *
 * 用独立属性 `translate` 而非 `transform`：mobileDrag 也用 translate 拖同一个面板，同属性下
 * WAAPI 的 fill:'forwards' 能盖住这里的补间；换成 transform 两个位移会叠加，面板会飞出屏幕。
 * 旧版 WebView 不认识独立 translate 时退回 transform，保证面板仍能动。
 *
 * 行程为面板自身高度；拖动已完成退出时跳过补间，避免重复下落。
 */
export function mobileSheet(node: HTMLElement, options: { duration?: number; desktopCentered?: boolean } = {}, context: { direction?: 'in' | 'out' | 'both' } = {}) {
  const mobile = document.documentElement.classList.contains('mobile-runtime')
  if (reduced() || (!mobile && !options.desktopCentered)) return { duration: 0 }
  if (node.dataset?.sheetDismissed === 'true') return { duration: 0 }
  return {
    duration: options.duration ?? (context.direction === 'out' ? mobileSheetTiming.exit : mobileSheetTiming.enter),
    easing: context.direction === 'out' ? cubicIn : dampedOut,
    css: (t: number) => sheetTransformCss(!mobile && options.desktopCentered ? '-50%' : '0', (1 - t) * 100),
  }
}

/** 边缘返回手势的起点宽度（px） */
export const EDGE_BACK_WIDTH = 24

/**
 * 边缘返回是否可以从这次按下开始。
 *
 * 单独抽成纯函数是为了能把「短滑 / 纵向 / 取消 / 多指 / 输入框 / 滑块 / 横向列表 / 弹层 / 平台」这些
 * 拒绝条件写成可跑的断言；真正的指针生命周期仍复用 mobileDrag 那一套（isPrimary、button 0、capture、click 抑制）。
 */
export interface EdgeBackStartInput {
  /** 当前页面是否还有可返回的目标 */
  enabled: boolean
  /** 只有移动布局才有边缘手势 */
  mobile: boolean
  /** Android 有自己的系统边缘返回，不叠加自定义手势 */
  android: boolean
  clientX: number
  isPrimary: boolean
  button: number
  /** 起点落在输入框/滑块/横向列表/弹层等冲突区域 */
  blocked: boolean
}

export function edgeBackStartAllowed(input: EdgeBackStartInput): boolean {
  if (!input.enabled || !input.mobile || input.android) return false
  if (!input.isPrimary || input.button !== 0) return false
  if (input.blocked) return false
  return input.clientX <= EDGE_BACK_WIDTH
}

/** 冲突区域的统一判定：输入、滑块、横向滚动容器、弹层 */
export function edgeBackBlockedTarget(target: EventTarget | null): boolean {
  const element = target instanceof Element ? target : null
  if (!element) return false
  return Boolean(element.closest(
    'button, a, [role="button"], input, textarea, select, [contenteditable="true"], [role="slider"], [role="dialog"], [data-bottom-panel], ' +
    '.mobile-cover-rail, .mobile-song-rail, .mobile-feature-rail, .daily-date-scroll, .music-card-rail, .discover-page-rail, .accent-picker',
  ))
}

/**
 * 从左侧边缘右滑返回。方向锁与阈值直接复用 createMobileSwipe：
 * 只有判定为水平、且位移超过阈值（返回 'previous'）才提交一次返回。
 */
export function mobileEdgeBack(node: HTMLElement, options: { enabled: () => boolean; onBack: () => void; blocked?: () => boolean }) {
  const swipe = createMobileSwipe(true)
  let pointer: number | null = null
  let suppressClick = false
  let committed = false

  function mobile(): boolean {
    return document.documentElement.classList.contains('mobile-runtime')
  }
  function android(): boolean {
    // Android 有自己的系统边缘返回：不叠加自定义手势，避免一次滑动退两级
    return isAndroidRuntime()
  }
  function down(event: PointerEvent): void {
    if (pointer !== null) { cancel(); return }
    if (event.isPrimary) suppressClick = false
    const allowed = edgeBackStartAllowed({
      enabled: options.enabled(),
      mobile: mobile(),
      android: android(),
      clientX: event.clientX,
      isPrimary: event.isPrimary,
      button: event.button,
      blocked: Boolean(options.blocked?.()) || document.documentElement.classList.contains('mobile-panel-open') || edgeBackBlockedTarget(event.target),
    })
    if (!allowed) return
    pointer = event.pointerId
    suppressClick = false
    committed = false
    swipe.start(event.clientX, event.clientY)
  }
  function move(event: PointerEvent): void {
    if (event.pointerId !== pointer) return
    const delta = swipe.move(event.clientX, event.clientY)
    if (delta.direction === 'horizontal') {
      suppressClick = true
      if (!node.hasPointerCapture(event.pointerId)) node.setPointerCapture(event.pointerId)
    }
  }
  function finish(event: PointerEvent): void {
    if (event.pointerId !== pointer) return
    if (event.type === 'lostpointercapture' && event.target !== node) return
    const cancelled = event.type !== 'pointerup'
    const result = cancelled ? (swipe.cancel(), null) : swipe.end()
    pointer = null
    if (node.hasPointerCapture(event.pointerId)) node.releasePointerCapture(event.pointerId)
    if (result === 'previous' && !committed) {
      committed = true
      options.onBack()
    }
    if (suppressClick) setTimeout(() => { suppressClick = false }, 350)
  }
  function click(event: MouseEvent): void {
    if (!suppressClick) return
    event.preventDefault()
    event.stopImmediatePropagation()
    suppressClick = false
  }
  function cancel(): void {
    swipe.cancel()
    const id = pointer
    pointer = null
    if (id !== null && node.hasPointerCapture(id)) node.releasePointerCapture(id)
  }
  node.addEventListener('pointerdown', down)
  node.addEventListener('pointermove', move)
  node.addEventListener('pointerup', finish)
  node.addEventListener('pointercancel', finish)
  node.addEventListener('lostpointercapture', finish)
  node.addEventListener('click', click, true)
  window.addEventListener('resize', cancel)
  window.addEventListener('orientationchange', cancel)
  return { destroy() {
    swipe.cancel()
    if (pointer !== null && node.hasPointerCapture(pointer)) node.releasePointerCapture(pointer)
    node.removeEventListener('pointerdown', down)
    node.removeEventListener('pointermove', move)
    node.removeEventListener('pointerup', finish)
    node.removeEventListener('pointercancel', finish)
    node.removeEventListener('lostpointercapture', finish)
    node.removeEventListener('click', click, true)
    window.removeEventListener('resize', cancel)
    window.removeEventListener('orientationchange', cancel)
  } }
}
