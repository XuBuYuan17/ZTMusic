/**
 * PC 歌词舞台的 DOM 写入层：集中缓存节点、测量槽位并写 transform / opacity。
 * 不持有 Svelte 状态，帧循环中只做样式赋值。
 */
import {
  PC_LYRICS_TIMING,
  flyerScale,
  measureLocalRect,
  type Rect,
  type StageFrame,
  type Viewport,
} from './pc-lyrics-transition.ts'

export type AnimatedEl = HTMLElement | null

export interface StageEls {
  shell: AnimatedEl
  barWrap: AnimatedEl
  source: AnimatedEl
  targetCover: AnimatedEl
  meta: AnimatedEl
  controls: AnimatedEl
  lyrics: AnimatedEl
  close: AnimatedEl
  flyer: AnimatedEl
  bg: AnimatedEl
}

export interface Geometry {
  viewport: Viewport
  full: Rect
  mini: Rect
  hasCover: boolean
}

export function rectOf(el: Element): Rect {
  const r = el.getBoundingClientRect()
  return { left: r.left, top: r.top, width: r.width, height: r.height }
}

export function queryStageEls(
  closeEl: HTMLElement | null,
  flyerEl: HTMLElement | null,
  bgEl: HTMLElement | null,
): StageEls {
  return {
    shell: document.querySelector<HTMLElement>('.app-shell'),
    barWrap: document.querySelector<HTMLElement>('.player-bar-wrap'),
    source: document.querySelector<HTMLElement>('.player-bar-wrap .mini-player-artwork'),
    targetCover: document.querySelector<HTMLElement>('.player-morph .ly-cover-wrap'),
    meta: document.querySelector<HTMLElement>('.player-morph .ly-track-wrap'),
    controls: document.querySelector<HTMLElement>('.player-morph .ly-left-controls'),
    lyrics: document.querySelector<HTMLElement>('.player-morph .ly-right'),
    close: closeEl ?? document.querySelector<HTMLElement>('.player-morph .pm-close'),
    flyer: flyerEl ?? document.querySelector<HTMLElement>('.player-morph .pm-flip-flyer'),
    bg: bgEl ?? document.querySelector<HTMLElement>('.player-morph .pm-bg'),
  }
}

export function measureGeometry(els: StageEls | null, hasSourceCover: boolean, shellScale: number): Geometry {
  const viewport: Viewport = { width: window.innerWidth, height: window.innerHeight }
  const full = els?.targetCover ? rectOf(els.targetCover) : { left: 0, top: 0, width: 0, height: 0 }
  const miniRaw = els?.source ? rectOf(els.source) : null
  const mini = miniRaw ? measureLocalRect(miniRaw, viewport, true, shellScale) : { left: 0, top: 0, width: 0, height: 0 }
  const hasCover = Boolean(hasSourceCover && full.width > 0 && full.height > 0 && mini.width > 0 && mini.height > 0)
  return { viewport, full, mini, hasCover }
}

export function setWillChange(els: StageEls | null, active: boolean): void {
  if (!els) return
  const animated: Array<[AnimatedEl, string]> = [
    [els.shell, 'transform, opacity'],
    [els.barWrap, 'transform, opacity'],
    [els.bg, 'transform, opacity'],
    [els.meta, 'transform, opacity'],
    [els.controls, 'transform, opacity'],
    [els.lyrics, 'transform, opacity'],
    [els.flyer, 'transform, opacity'],
    [els.source, 'opacity'],
    [els.targetCover, 'opacity'],
  ]
  for (const [el, value] of animated) {
    if (el) el.style.willChange = active ? value : ''
  }
}

export function prepareStage(els: StageEls | null, geom: Geometry): void {
  if (els?.flyer) {
    els.flyer.style.width = `${Math.max(1, geom.full.width)}px`
    els.flyer.style.height = `${Math.max(1, geom.full.height)}px`
    els.flyer.style.transformOrigin = '0 0'
    els.flyer.style.opacity = '0'
    els.flyer.style.visibility = geom.hasCover ? 'visible' : 'hidden'
  }
  if (els?.barWrap) {
    els.barWrap.style.visibility = 'visible'
    els.barWrap.style.pointerEvents = 'none'
  }
  setWillChange(els, true)
}

export function applyStageFrame(els: StageEls | null, geom: Geometry | null, frame: StageFrame): void {
  if (!els) return
  if (els.shell) {
    els.shell.style.transform = `scale(${frame.shellScale.toFixed(4)})`
    els.shell.style.opacity = frame.shellOpacity.toFixed(3)
  }
  if (els.barWrap) {
    els.barWrap.style.transform = `translate3d(0, ${frame.miniY.toFixed(2)}px, 0) scale(${frame.miniScale.toFixed(4)})`
    els.barWrap.style.opacity = frame.miniOpacity.toFixed(3)
  }
  if (els.bg) {
    els.bg.style.opacity = frame.bgOpacity.toFixed(3)
    els.bg.style.transform = `scale(${frame.bgScale.toFixed(4)})`
  }
  if (els.meta) {
    els.meta.style.opacity = frame.metaOpacity.toFixed(3)
    els.meta.style.transform = `translate3d(0, ${frame.metaY.toFixed(2)}px, 0)`
  }
  if (els.controls) {
    els.controls.style.opacity = frame.metaOpacity.toFixed(3)
    els.controls.style.transform = `translate3d(0, ${frame.metaY.toFixed(2)}px, 0)`
  }
  if (els.lyrics) {
    els.lyrics.style.opacity = frame.lyricsOpacity.toFixed(3)
    els.lyrics.style.transform = `translate3d(0, ${frame.lyricsY.toFixed(2)}px, 0)`
  }
  if (els.close) {
    els.close.style.opacity = frame.topOpacity.toFixed(3)
    els.close.style.transform = `translate3d(-50%, ${frame.topY.toFixed(2)}px, 0)`
  }
  if (els.flyer && geom?.hasCover) {
    const { sx, sy } = flyerScale(frame, geom.full)
    els.flyer.style.transform = `translate3d(${frame.flyerRect.left.toFixed(2)}px, ${frame.flyerRect.top.toFixed(2)}px, 0) scale(${sx.toFixed(4)}, ${sy.toFixed(4)})`
    els.flyer.style.opacity = frame.flyerOpacity.toFixed(3)
  }
  if (els.source) els.source.style.opacity = frame.sourceOpacity.toFixed(3)
  if (els.targetCover) els.targetCover.style.opacity = frame.targetOpacity.toFixed(3)
}

export function applyOpenStyles(
  els: StageEls | null,
  geom: Geometry | null,
  frame: StageFrame | null,
  reduced: boolean,
): void {
  if (els && geom && frame) applyStageFrame(els, geom, frame)
  if (!els) return
  if (els.shell) {
    els.shell.style.transform = `scale(${reduced ? 1 : PC_LYRICS_TIMING.shellScale})`
    els.shell.style.opacity = String(reduced ? 1 : PC_LYRICS_TIMING.shellOpacity)
  }
  if (els.barWrap) {
    els.barWrap.style.transform = 'translate3d(0, 0, 0) scale(1)'
    els.barWrap.style.opacity = '0'
    els.barWrap.style.visibility = 'hidden'
    els.barWrap.style.pointerEvents = 'none'
  }
  if (els.source) els.source.style.opacity = '0'
  if (els.targetCover) els.targetCover.style.opacity = '1'
  for (const el of [els.meta, els.controls, els.lyrics]) {
    if (!el) continue
    el.style.opacity = '1'
    el.style.transform = 'translate3d(0, 0, 0)'
  }
  if (els.close) {
    els.close.style.opacity = '1'
    els.close.style.transform = 'translate3d(-50%, 0, 0)'
  }
  if (els.bg) {
    els.bg.style.opacity = '1'
    els.bg.style.transform = 'scale(1)'
  }
  if (els.flyer) {
    els.flyer.style.opacity = '0'
    els.flyer.style.visibility = 'hidden'
  }
  setWillChange(els, false)
}

export function clearStageStyles(els: StageEls | null): void {
  if (!els) return
  if (els.shell) {
    els.shell.style.transform = ''
    els.shell.style.opacity = ''
    els.shell.style.willChange = ''
  }
  if (els.barWrap) {
    els.barWrap.style.transform = ''
    els.barWrap.style.opacity = ''
    els.barWrap.style.visibility = ''
    els.barWrap.style.pointerEvents = ''
    els.barWrap.style.willChange = ''
  }
  if (els.source) {
    els.source.style.opacity = ''
    els.source.style.willChange = ''
  }
  if (els.targetCover) {
    els.targetCover.style.opacity = ''
    els.targetCover.style.willChange = ''
  }
  for (const el of [els.meta, els.controls, els.lyrics, els.close, els.flyer, els.bg]) {
    if (!el) continue
    el.style.opacity = ''
    el.style.transform = ''
    el.style.willChange = ''
  }
  if (els.flyer) els.flyer.style.visibility = ''
}
