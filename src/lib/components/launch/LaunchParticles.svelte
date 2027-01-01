<script lang="ts">
  import { onDestroy, onMount } from 'svelte'

  let { burst = 0 }: { burst?: number } = $props()

  interface Particle {
    x: number; y: number; vx: number; vy: number
    size: number; rot: number; vRot: number
    life: number; decay: number; paper: boolean
  }

  let canvas = $state<HTMLCanvasElement | null>(null)
  type Palette = { paper: string; accent: string }
  let palette: Palette = { paper: '#ffffff', accent: '#c82528' }
  let ctx: CanvasRenderingContext2D | null = null
  let width = 0
  let height = 0
  let particles: Particle[] = []
  let frame = 0
  let lastBurst = 0
  let destroyed = false
  const motion = typeof window !== 'undefined' && typeof window.matchMedia === 'function' ? window.matchMedia('(prefers-reduced-motion: reduce)') : null

  function readPalette(): void {
    const host = canvas?.closest<HTMLElement>('.launch-animation') ?? canvas
    if (!host) return
    const style = getComputedStyle(host)
    palette = {
      paper: style.getPropertyValue('--launch-paper-fill').trim() || '#ffffff',
      accent: style.getPropertyValue('--launch-accent').trim() || '#c82528',
    }
  }

  function resize(): void {
    if (!canvas) return
    const dpr = Math.min(window.devicePixelRatio || 1, 2)
    const rect = canvas.getBoundingClientRect()
    width = Math.max(1, Math.round(rect.width))
    height = Math.max(1, Math.round(rect.height))
    canvas.width = Math.max(1, Math.floor(width * dpr))
    canvas.height = Math.max(1, Math.floor(height * dpr))
    ctx = canvas.getContext('2d')
    ctx?.setTransform(dpr, 0, 0, dpr, 0, 0)
  }

  function spawn(count: number): void {
    if (motion?.matches) return
    if (!ctx) resize()
    if (!ctx || !width || !height) return
    readPalette()
    const scale = Math.min(1.7, Math.max(1, Math.min(width, height) / 390))
    const cx = width / 2
    const cy = height / 2 - Math.min(28, height * 0.035)
    for (let i = 0; i < count; i++) {
      const angle = Math.random() * Math.PI * 2
      const speed = (0.6 + Math.random() * 1.9) * scale
      particles.push({
        x: cx + (Math.random() - 0.5) * 18,
        y: cy + (Math.random() - 0.5) * 18,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - 0.35,
        size: (2 + Math.random() * 3.5) * scale,
        rot: Math.random() * Math.PI,
        vRot: (Math.random() - 0.5) * 0.08,
        life: 1,
        decay: 0.008 + Math.random() * 0.01,
        paper: Math.random() > 0.45,
      })
    }
    if (!frame) frame = requestAnimationFrame(draw)
  }

  function draw(): void {
    frame = 0
    const context = ctx
    if (destroyed || !context) return
    context.clearRect(0, 0, width, height)
    for (let i = particles.length - 1; i >= 0; i--) {
      const p = particles[i]
      if (!p) continue
      p.x += p.vx
      p.y += p.vy
      p.vx *= 0.985
      p.vy = p.vy * 0.985 - 0.004
      p.rot += p.vRot
      p.life -= p.decay
      if (p.life <= 0) { particles.splice(i, 1); continue }
      context.save()
      context.translate(p.x, p.y)
      context.rotate(p.rot)
      context.globalAlpha = Math.max(0, p.life * 0.72)
      if (p.paper) {
        context.fillStyle = palette.paper
        context.strokeStyle = palette.accent
        context.lineWidth = 0.7
        context.fillRect(-p.size, -p.size * 0.45, p.size * 2, p.size * 0.9)
        context.strokeRect(-p.size, -p.size * 0.45, p.size * 2, p.size * 0.9)
      } else {
        context.fillStyle = palette.accent
        context.beginPath()
        context.arc(0, 0, p.size * 0.45, 0, Math.PI * 2)
        context.fill()
      }
      context.restore()
    }
    if (particles.length) frame = requestAnimationFrame(draw)
  }

  $effect(() => {
    if (burst <= 0 || burst === lastBurst) return
    lastBurst = burst
    spawn(24)
  })

  onMount(() => {
    resize()
    window.addEventListener('resize', resize)
    return () => window.removeEventListener('resize', resize)
  })

  onDestroy(() => {
    destroyed = true
    if (frame) cancelAnimationFrame(frame)
    frame = 0
    particles = []
    ctx?.clearRect(0, 0, width, height)
  })
</script>

<canvas class="launch-particles" bind:this={canvas} aria-hidden="true"></canvas>

<style>
  .launch-particles { position: absolute; inset: 0; z-index: 0; width: 100%; height: 100%; pointer-events: none; }
</style>
