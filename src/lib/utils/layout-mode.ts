import { getSetting, setSetting } from './settings.ts'
import { isAndroidRuntime } from './runtime.ts'

export const LAYOUT_MODE_KEY = 'layout_mode'

export function getLayoutMode(): string {
  return getSetting(LAYOUT_MODE_KEY, 'auto')
}

export function setLayoutMode(value: string): string {
  const mode = setSetting(LAYOUT_MODE_KEY, value)
  if (typeof window !== 'undefined') {
    window.dispatchEvent(new CustomEvent('layout-mode-change', { detail: mode }))
  }
  return mode
}

/** 独立移动端应用（apps/mobile）在 <html data-app="mobile"> 上打标，始终走手持端外壳 */
export function isMobileAppShell(): boolean {
  return typeof document !== 'undefined' && document.documentElement?.dataset?.app === 'mobile'
}

/** URL 带 ?mobile 时强制手持端布局（调试用），供各处统一判定 */
export function isForcedMobileParam(): boolean {
  const search = typeof window !== 'undefined' ? window.location?.search : ''
  return !!search && new URLSearchParams(search).has('mobile')
}

/** PC 外壳的物理下限：侧栏 260 + 外壳内边距 24 + 间隙 10 + 一点内容宽度 */
export const DESKTOP_MIN_WIDTH = 580

/**
 * 窗口该用哪套外壳。
 * Android 自动模式保留手持端外壳（包括横屏歌词双栏）；显式 PC 偏好在足够宽的窗口中生效。
 */
export function shouldUseMobileLayout(
  width: number,
  height: number,
  mode: string = getLayoutMode(),
  platform: 'android' | 'other' = isAndroidRuntime() ? 'android' : 'other',
): boolean {
  // 独立移动端应用没有桌面外壳可回退，任何窗口尺寸/设置都走手持端
  if (isMobileAppShell()) return true

  // URL 调试参数优先级最高，即使用户设置了 pc 也强制手持端布局
  if (isForcedMobileParam()) return true

  // 用户显式设置
  if (mode === 'mobile') return true
  // 窗口窄到 PC 外壳放不下时，固定宽侧栏会把主内容挤成 0 宽（整片黑），
  // 这时即使选了 pc 也退回移动外壳；窗口拉宽后自动恢复
  if (mode === 'pc') return width > 0 && width < DESKTOP_MIN_WIDTH

  if (platform === 'android') return true

  // auto 模式：宽 > 高就是 PC 布局，其余（竖屏 / 正方形）走移动外壳。
  // 尺寸还没就绪时按 PC 处理，避免启动闪一下移动外壳。
  if (!(width > 0) || !(height > 0)) return false
  return !(width > height)
}

// ==========================================
// 响应式布局 store — 全局唯一真相源
// ==========================================

const isBrowser = typeof window !== 'undefined'

export interface LayoutState {
  isMobile: boolean
  width: number
  height: number
  mode: string
}

type Unsubscriber = () => void

export interface LayoutModeStore {
  subscribe(fn: (state: LayoutState) => void): Unsubscriber
}

/**
 * 创建全局响应式布局状态 store
 * 唯一监听 resize/orientationchange/layout-mode-change 事件
 */
function createLayoutModeStore(): LayoutModeStore {
  if (!isBrowser) {
    return {
      subscribe: (fn) => {
        fn({ isMobile: false, width: 0, height: 0, mode: 'auto' })
        return () => {}
      }
    }
  }

  let current: LayoutState = {
    isMobile: shouldUseMobileLayout(window.innerWidth, window.innerHeight),
    width: window.innerWidth,
    height: window.innerHeight,
    mode: getLayoutMode()
  }

  const subscribers = new Set<(state: LayoutState) => void>()

  function update(): void {
    const mode = getLayoutMode()
    const isMobile = shouldUseMobileLayout(window.innerWidth, window.innerHeight, mode)
    if (mode !== current.mode || isMobile !== current.isMobile ||
        window.innerWidth !== current.width ||
        window.innerHeight !== current.height) {
      current = { isMobile, width: window.innerWidth, height: window.innerHeight, mode }
      subscribers.forEach(fn => fn(current))
    }
  }

  window.addEventListener('resize', update)
  window.addEventListener('orientationchange', update)
  window.addEventListener('layout-mode-change', update)

  // 启动时多次校验，确保窗口尺寸就绪
  const scheduleUpdate = (ms: number) => setTimeout(update, ms)
  window.addEventListener('DOMContentLoaded', () => scheduleUpdate(50))
  scheduleUpdate(200)
  scheduleUpdate(500)

  return {
    subscribe(fn) {
      fn(current)
      subscribers.add(fn)
      return () => subscribers.delete(fn)
    }
  }
}

/** 全局响应式布局状态（唯一实例） */
export const layoutMode = createLayoutModeStore()
