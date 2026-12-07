import { lerp } from '../app/morph-geometry.ts'

export interface SurfaceRect { left: number; top: number; width: number; height: number }
export const clampProgress = (value: number) => Math.max(0, Math.min(1, value))

export function surfaceFrame(progress: number, source: SurfaceRect, viewport: { width: number; height: number }, sourceRadius = 0) {
  const p = clampProgress(progress)
  return {
    clipPath: `inset(${Math.max(0, source.top) * (1 - p)}px ${Math.max(0, viewport.width - source.left - source.width) * (1 - p)}px ${Math.max(0, viewport.height - source.top - source.height) * (1 - p)}px ${Math.max(0, source.left) * (1 - p)}px round ${Math.max(0, sourceRadius) * (1 - p) + 48 * p * (1 - p)}px)`,
    navTransform: `translateY(${p * 100}%)`,
    backdropOpacity: p,
    backgroundOpacity: clampProgress(p / .72),
    miniOpacity: 1 - clampProgress(p / .3),
    contentOpacity: clampProgress((p - .3) / .55),
  }
}

/** A measured rectangle may briefly be non-square during layout changes.
 * Inscribe a centered square rather than passing a distorted bitmap to motion.
 */
export function squareCoverRect(rect: SurfaceRect): SurfaceRect {
  const side = Math.max(0, Math.min(rect.width, rect.height))
  return { left: rect.left + (rect.width - side) / 2, top: rect.top + (rect.height - side) / 2, width: side, height: side }
}

export function coverFrame(progress: number, source: SurfaceRect, target: SurfaceRect, sourceRadius = 0, targetRadius = 0, horizontalProgress = progress) {
  const p = clampProgress(progress)
  const from = squareCoverRect(source), to = squareCoverRect(target)
  const side = lerp(from.width, to.width, p)
  const scale = to.width > 0 ? side / to.width : 1
  return {
    left: lerp(from.left, to.left, clampProgress(horizontalProgress)),
    top: lerp(from.top, to.top, p),
    baseSide: to.width,
    side,
    scale,
    radius: scale > 0 ? lerp(Math.min(sourceRadius, from.width / 2), Math.min(targetRadius, to.width / 2), p) / scale : 0,
  }
}
