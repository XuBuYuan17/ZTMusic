let lastPulseAt = 0

export function canVibrate(): boolean {
  return typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function'
}

/** 一次轻触反馈：45ms 内重复触发只算一次，避免滚动/连点时糊成一片 */
export function hapticTap(duration: number = 8): boolean {
  if (!canVibrate()) return false
  const now = Date.now()
  if (now - lastPulseAt < 45) return false
  lastPulseAt = now
  try {
    navigator.vibrate(duration)
    return true
  } catch {
    return false
  }
}

interface HapticElement {
  closest?(selector: string): HapticElement | null
  disabled?: boolean
  getAttribute?(name: string): string | null
}

// 所有「按一下该有反馈」的东西：PC 与移动共用同一份判定
const HAPTIC_TARGETS = [
  'button', 'a', 'summary', 'label', 'input', 'select', 'textarea',
  '[role="button"]', '[role="menuitem"]', '[role="option"]', '[role="tab"]', '[role="switch"]',
  '[role="checkbox"]', '[role="radio"]', '[aria-haspopup]', '[data-haptic]',
].join(', ')

export function shouldHapticTarget(target: EventTarget | null | undefined): boolean {
  const source = target as HapticElement | null | undefined
  const el = source?.closest?.(HAPTIC_TARGETS)
  if (!el) return false
  if (el.closest?.('[data-haptic="off"]')) return false
  if (el.disabled || el.getAttribute?.('aria-disabled') === 'true') return false
  return true
}

/**
 * 挂一次全局监听，PC 与移动布局吃同一套手感。
 * 桌面鼠标不给震动：没有马达，也避免触控板点按变成噪音。
 */
export function installHapticFeedback(root: EventTarget = document): () => void {
  const onPointerDown = (event: Event) => {
    const pointer = event as PointerEvent
    if (pointer.pointerType === 'mouse') return
    if (shouldHapticTarget(pointer.target)) hapticTap()
  }
  root.addEventListener('pointerdown', onPointerDown, { passive: true })
  return () => root.removeEventListener('pointerdown', onPointerDown)
}
