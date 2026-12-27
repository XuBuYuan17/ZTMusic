/** Named motion roles. Durations are milliseconds, spring values are Motion's
 * physical parameters. Preserve each calibrated role rather than forcing
 * all surfaces to use one duration or curve. No DOM work at import time. */
export const desktopMotionTiming = { press: 90, release: 280, menu: 220, panel: 320, page: 300, lyrics: 480 } as const
export const mobileSheetTiming = { enter: 420, exit: 300, backdrop: 240 } as const
export const gestureReturnTiming = { duration: 360, easing: 'cubic-bezier(.22,.8,.2,1)' } as const
export const playerSurfaceSpring = { stiffness: 480, damping: 34, mass: 1 } as const

export const mobileMotion = {
  tab: 260,
  page: 360,
  expand: 460,
  dismiss: 400,
  // Decelerating expo curve: settles softly into place instead of dead-stopping.
  enter: 'cubic-bezier(.22,1,.36,1)',
  exit: 'cubic-bezier(.4,0,.8,1)',
  // Gentle acceleration avoids finishing almost the whole flight in its first frames.
  shared: 'cubic-bezier(.3,0,.2,1)',
  standard: 'cubic-bezier(.22,1,.36,1)',
  tabEasing: 'cubic-bezier(.22,1,.36,1)',
  playlistEnter: mobileSheetTiming.enter,
  playlistExit: mobileSheetTiming.exit,
  // 采样出来的弹簧帧本身已带阻尼曲线，帧间只能线性插值，改成非线性会失真。
  playlistEasing: 'linear',
} as const

export const mobilePlayerTiming = {
  duration: 520,
  enterDuration: 520,
  exitDuration: 540,
  chromeDuration: 300,
  contentDuration: 420,
  contentDelay: 45,
  // Subtle overshoot gives the artwork/title a damped finish without a JS
  // spring loop: the compositor can interpolate transform keyframes itself.
  easing: 'cubic-bezier(.22,.82,.28,1.04)',
  contentEasing: 'cubic-bezier(.22,.82,.28,1)',
} as const

export const REDUCED_MOTION_QUERY = '(prefers-reduced-motion: reduce)'
export function reducedMotion(): boolean {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function'
    ? Boolean(window.matchMedia(REDUCED_MOTION_QUERY).matches) : false
}
