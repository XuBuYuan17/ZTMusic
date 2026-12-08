import { orbColors, orbDimensions, paintOrbFrame } from './orb-field.js'
import type { CoverPalette } from './palette.ts'
import type { BackgroundMotion } from './presets.ts'

interface OrbOptions { palette: CoverPalette; moving: boolean; motion: BackgroundMotion }

/** One small raster per crossfade layer. Only the current visible layer animates. */
export function orbCanvas(canvas: HTMLCanvasElement, initial: OrbOptions) {
  const ctx = canvas.getContext('2d', { alpha: false })
  if (!ctx) return {}
  let options = initial
  let colors = orbColors(options.palette.colors)
  let image: ImageData | null = null
  let visible = true
  let destroyed = false
  let timer: ReturnType<typeof setTimeout> | undefined
  let frame: number | undefined
  let time = 0
  let last = 0
  let slowFrames = 0
  let quality = 0
  let dirty = true

  const transitionSelector = '.surface-transitioning, [data-player-mode-moving]'
  function running() {
    return !destroyed && options.moving && visible && !document.hidden &&
      !canvas.closest(transitionSelector) && quality < 2
  }
  function cancel() {
    if (timer !== undefined) clearTimeout(timer)
    if (frame !== undefined) cancelAnimationFrame(frame)
    timer = undefined; frame = undefined; last = 0
    canvas.dataset.orbRunning = 'false'
  }
  function draw() {
    const bounds = canvas.getBoundingClientRect()
    if (!bounds.width || !bounds.height) return
    const longSide = quality > 0 ? 96 : options.motion === 'full' ? 192 : 144
    const [w, h] = orbDimensions(bounds.width, bounds.height, longSide)
    if (!image || canvas.width !== w || canvas.height !== h) {
      canvas.width = w; canvas.height = h
      image = ctx!.createImageData(w, h)
    }
    const start = performance.now()
    paintOrbFrame(image.data, w, h, time, colors)
    ctx!.putImageData(image, 0, 0)
    dirty = false
    canvas.dataset.orbFrame = String(Number(canvas.dataset.orbFrame || 0) + 1)
    // A conservative CPU paint-time guard, not a measurement of GPU load.
    if (running()) {
      slowFrames = performance.now() - start > 8 ? slowFrames + 1 : Math.max(0, slowFrames - 1)
      if (slowFrames >= 4) { quality++; slowFrames = 0; dirty = true }
    }
  }
  function schedule() {
    if (!running()) { cancel(); return }
    if (timer !== undefined || frame !== undefined) return
    canvas.dataset.orbRunning = 'true'
    const fps = quality > 0 ? 10 : options.motion === 'full' ? 20 : 15
    timer = setTimeout(() => {
      timer = undefined
      frame = requestAnimationFrame(now => {
        frame = undefined
        if (!running()) { cancel(); return }
        if (last) time += Math.min(.15, (now-last)/1000) * (options.motion === 'full' ? 1.35 : .85)
        last = now
        draw()
        schedule()
      })
    }, 1000/fps)
  }
  function sync() {
    if (destroyed) return
    if (!running()) cancel()
    if (dirty && visible && !document.hidden) draw()
    schedule()
  }
  const resize = new ResizeObserver(() => { dirty = true; sync() })
  resize.observe(canvas)
  const intersection = new IntersectionObserver(entries => { visible = entries[0]?.isIntersecting ?? false; sync() })
  intersection.observe(canvas)
  const mutations = new MutationObserver(sync)
  // Observe only the existing motion ancestors, never the application subtree.
  for (let node = canvas.parentElement; node; node = node.parentElement) {
    mutations.observe(node, { attributes: true, attributeFilter: ['class', 'data-player-mode-moving'] })
  }
  document.addEventListener('visibilitychange', sync)
  sync()
  return {
    update(next: OrbOptions) {
      if (next.palette !== options.palette) { colors = orbColors(next.palette.colors); dirty = true }
      if (next.motion !== options.motion) { dirty = true; cancel() }
      options = next
      sync()
    },
    destroy() {
      destroyed = true; cancel()
      resize.disconnect(); intersection.disconnect(); mutations.disconnect()
      document.removeEventListener('visibilitychange', sync)
      canvas.width = 1; canvas.height = 1; image = null
    },
  }
}
