import { lerp } from '../app/morph-geometry.ts'
import { clampProgress, type SurfaceRect } from './geometry.ts'

export function navMorphFrame(progress: number, source: SurfaceRect, target: SurfaceRect, viewport: { width: number; height: number }, sourceRadius: number, targetRadius: number, floating: boolean) {
  const p = clampProgress(progress)
  const left = lerp(source.left, target.left, p)
  const top = lerp(source.top, target.top, p)
  const right = lerp(source.left + source.width, target.left + target.width, p)
  const bottom = lerp(source.top + source.height, target.top + target.height, p)
  const radius = lerp(sourceRadius, targetRadius, p)
  const bottomRadius = floating ? radius : lerp(sourceRadius, 0, p)
  return {
    clipPath: `inset(${Math.max(0, top)}px ${Math.max(0, viewport.width - right)}px ${Math.max(0, viewport.height - bottom)}px ${Math.max(0, left)}px round ${radius}px ${radius}px ${bottomRadius}px ${bottomRadius}px)`,
    bodyOpacity: clampProgress((p - .18) / .55),
    labelOpacity: 1 - clampProgress(p / .24),
    scrimOpacity: p,
  }
}

export function navIconFrame(progress: number, source: SurfaceRect, target: SurfaceRect) {
  const p = clampProgress(progress)
  return {
    x: lerp(source.left, target.left, p),
    y: lerp(source.top, target.top, p),
    scale: lerp(source.width, target.width, p) / Math.max(1, target.width),
  }
}
