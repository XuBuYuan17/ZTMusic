import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL('../' + path, import.meta.url), 'utf8')
const [app, mini, sheet, playerSurface, rendererSource, gestureSource, controllerSource, mobileCss, controls, loading] = await Promise.all([
  read('src/App.svelte'),
  read('src/lib/components/MobileMiniPlayer.svelte'),
  read('src/lib/components/MobilePlayerSurface.svelte'),
  read('src/lib/components/PlayerSurface.svelte'),
  read('src/lib/player-motion/renderer.ts'),
  read('src/lib/player-motion/gesture.ts'),
  read('src/lib/player-motion/controller.ts'),
  read('src/styles/mobile/lyrics.css'),
  read('src/lib/components/PlaybackControls.svelte'),
  read('src/lib/components/LoadingIndicator.svelte'),
])

assert.doesNotMatch(app, /StartupSplash|startupActive|startupShellReady|startupPending/, 'app shell must not depend on branded splash state')
assert.doesNotMatch(mini, /startupPending|data-startup-cover/, 'mini player must not carry splash handoff state')
assert.doesNotMatch(sheet, /startupPending|playerFocus/, 'fullscreen player must use its normal enter/focus lifecycle only')
assert.match(sheet, /use:enter use:focusWhileOpen=\{show\}/, 'player sheet enter motion and focus lifecycle mount together')
assert.match(sheet, /inert=\{!show\}/, 'warm hidden player surface stays inert until opened')
assert.match(sheet, /:global\(\.ly-fullscreen\[data-controlled\]:not\(\.surface-ready\) \*\) \{ visibility: hidden !important; \}/, 'warm surface hides descendants that override visibility')
assert.match(sheet, /dialogFocus\(node, close\)/, 'focus lifecycle still uses the shared dialog focus trap')
assert.match(playerSurface, /requestIdleCallback\(start, \{ timeout: 1800 \}\)/, 'mobile player surface warms during idle after first track is available')
assert.ok(app.includes('class:floating-dock=') && mini.includes('use:playerSurfaceGesture'), 'floating layout reuses the classic mini player and its drag-to-open gesture')
assert.ok(app.includes('<MobileMiniPlayer controller={mobileSurface}'), 'the mini player in the floating row shares the same surface controller')
assert.ok(mini.includes('preloadCover(source, 400)'), 'mini player warms the fullscreen cover bitmap before the pull-up transition')

// Keep the pre-unification mobile contract: clip the sheet from the mini-player
// rectangle, move the real cover with WAAPI, and scrub the same timeline by progress.
assert.match(rendererSource, /clipPath: miniClip\(\)/, 'the sheet reveals from the mini-player rectangle')
assert.match(rendererSource, /sheetCoverTransform\(coverTarget, coverSource\)/, 'the actual fullscreen cover travels from the mini cover')
assert.match(rendererSource, /animation\.currentTime = time/, 'drag progress seeks the shared WAAPI timeline')
assert.match(rendererSource, /function remeasure\(\) \{[\s\S]*?cancelAnimations\(\)[\s\S]*?measure\(\)/, 'remeasure cancels nav animations before measuring expanded travel')
assert.doesNotMatch(rendererSource, /player-surface-cover|translate3d\(0,/, 'mobile transition must not clone the cover or translate the whole panel')
assert.match(rendererSource, /controller\.phase === 'dragging' \? 'linear'/, 'gesture scrubbing remains linear and is not eased twice')
assert.match(gestureSource, /mini\?\.getBoundingClientRect\(\)\.top/, 'opening drag uses the original mini-player travel distance')
assert.match(controllerSource, /dragProgress >= \.25/, 'opening drag keeps the legacy 25% commit threshold')
assert.match(controllerSource, /distanceUp <= -100/, 'downward dismissal keeps the legacy 100px threshold')
assert.match(mobileCss, /background: var\(--bg\)/, 'the clipped sheet keeps its own opaque theme surface')
assert.match(controls, /<LoadingIndicator/, 'full player uses the shared loading indicator')
assert.match(mini, /<LoadingIndicator/, 'mini player uses the shared loading indicator')
assert.match(loading, /disc-orbit/)
assert.match(loading, /prefers-reduced-motion/)

const { createPlayerSurfaceController } = await import('../src/lib/player-motion/controller.ts')
const { renderPlayerSurface } = await import('../src/lib/player-motion/renderer.ts')
const { MotionGlobalConfig, processFrame } = await import('motion')
MotionGlobalConfig.useManualTiming = true

class Styles {
  values = new Map()
  getPropertyValue(name) { return this.values.get(name)?.value || '' }
  getPropertyPriority(name) { return this.values.get(name)?.priority || '' }
  setProperty(name, value, priority = '') { this.values.set(name, { value, priority }) }
  removeProperty(name) { this.values.delete(name) }
}

class MockAnimation {
  constructor(node, frames, options) {
    this.node = node
    this.frames = frames
    this.options = options
    this.currentTime = 0
    this.cancelled = false
    this.paused = false
  }
  pause() { this.paused = true }
  cancel() { this.cancelled = true }
}

class Node extends EventTarget {
  style = new Styles()
  classes = new Set()
  classList = {
    add: name => this.classes.add(name),
    remove: name => this.classes.delete(name),
    contains: name => this.classes.has(name),
  }
  children = []
  nodes = new Map()
  animations = []
  parent = null
  computed = {}
  constructor(rect = { left: 0, top: 0, width: 390, height: 844 }) {
    super()
    this.rect = rect
  }
  getBoundingClientRect() { return this.rect }
  closest() { return null }
  contains(node) { return this.children.includes(node) }
  querySelector(selector) { return this.nodes.get(selector) || null }
  querySelectorAll(selector) {
    return selector.includes('.am-track-info') ? [this.nodes.get('.content')].filter(Boolean) : []
  }
  cloneNode() {
    const clone = new Node(this.rect)
    clone.computed = { ...this.computed }
    for (const [selector, node] of this.nodes) clone.nodes.set(selector, node.cloneNode())
    return clone
  }
  setAttribute() {}
  removeAttribute() {}
  append(node) { node.parent = this; this.children.push(node) }
  remove() {
    this.removed = true
    if (this.parent) this.parent.children = this.parent.children.filter(child => child !== this)
  }
  animate(frames, options) {
    const animation = new MockAnimation(this, frames, options)
    this.animations.push(animation)
    return animation
  }
}

const classes = new Set()
const html = { classList: {
  add: name => classes.add(name),
  remove: name => classes.delete(name),
  contains: name => classes.has(name),
} }
const media = new EventTarget()
globalThis.window = Object.assign(new EventTarget(), { matchMedia: () => media })
globalThis.document = Object.assign(new EventTarget(), { documentElement: html, hidden: false })
globalThis.innerWidth = 390
globalThis.innerHeight = 844
globalThis.getComputedStyle = node => ({
  opacity: node?.computed?.opacity ?? '.8',
  transform: node?.computed?.transform ?? 'none',
  borderRadius: node?.computed?.borderRadius ?? '12px',
  borderTopLeftRadius: node?.computed?.borderRadius ?? '12px',
  padding: node?.computed?.padding ?? '8px',
})

const root = new Node()
const player = new Node()
const container = new Node()
const nav = new Node({ left: 4, top: 760, width: 382, height: 60 })
nav.getBoundingClientRect = () => ({
  ...nav.rect,
  top: nav.rect.top + (classes.has('mobile-player-expanded') ? 72 : 0),
})
const artwork = new Node({ left: 24, top: 120, width: 320, height: 320 })
const dismiss = new Node({ left: 147, top: 0, width: 96, height: 48 })
const backdrop = new Node()
const background = new Node()
const content = new Node()
const miniNode = new Node({ left: 16, top: 700, width: 358, height: 64 })
const miniArtwork = new Node({ left: 24, top: 710, width: 44, height: 44 })
miniNode.nodes.set('.mini-player-artwork', miniArtwork)
root.nodes = new Map([
  ['.ly-container', container],
  ['.apple-music-player', player],
  ['.am-flying-cover', artwork],
  ['.m-player-dismiss', dismiss],
  ['.m-player-backdrop', backdrop],
  ['.am-bg', background],
  ['.content', content],
])
document.querySelector = selector => {
  if (selector === '.mobile-tab-bar') return nav
  if (selector === '.mobile-mini-player') return miniNode
  if (selector === '.mobile-integrated-player') return null
  return null
}

const active = node => node.animations.filter(animation => !animation.cancelled).at(-1)
const createSurface = () => {
  const runs = []
  const controller = createPlayerSurfaceController({
    reducedMotion: () => false,
    animate(_value, target, options) {
      const run = { target, complete: options.onComplete, stopped: false }
      runs.push(run)
      return { stop() { run.stopped = true } }
    },
  })
  const renderer = renderPlayerSurface(root, controller)
  return { controller, renderer, runs }
}

let suspended = 0
let resumed = 0
player.addEventListener('mobile-player-suspend', () => suspended++)
player.addEventListener('mobile-player-resume', () => resumed++)

const surface = createSurface()
surface.controller.open()
assert.equal(suspended, 1)
assert.ok(root.classes.has('surface-ready'), 'the clipped first frame is composed before the surface is shown')
await new Promise(resolve => setImmediate(resolve))

const sheetAnimation = active(container)
const coverAnimation = active(artwork)
const navAnimation = active(nav)
const dismissAnimation = active(dismiss)
assert.ok(sheetAnimation && coverAnimation && navAnimation, 'sheet, real artwork and navigation share one WAAPI timeline')
assert.ok(dismissAnimation, 'dismiss handle shares the sheet WAAPI timeline')
assert.equal(dismissAnimation.frames[0].transform, 'translateY(700px)', 'handle starts at the collapsed sheet top edge')
assert.equal(dismissAnimation.frames[0].opacity, 0, 'handle is gone at the collapsed endpoint')
assert.equal(dismissAnimation.frames.at(-1).transform, 'translateY(0px)', 'handle rides the expanded surface top')
assert.equal(sheetAnimation.frames[0].clipPath, 'inset(700px 16px 80px 16px round 28px 28px 0px 0px)')
assert.ok(sheetAnimation.frames[1].clipPath.includes('round 28px 28px 0px 0px'), 'pull-up surface keeps large top corners until it settles')
assert.equal(sheetAnimation.frames.at(-1).clipPath, 'inset(0px 0px 0px 0px round 0px 0px 0px 0px)')
assert.equal(sheetAnimation.options.duration, 300, 'sheet transition keeps the legacy 300ms duration')
assert.equal(sheetAnimation.options.easing, 'cubic-bezier(.2,.78,.15,1)', 'tap transition keeps the legacy easing curve')
assert.match(coverAnimation.frames[0].transform, /translate\(0px, 590px\) scale\(0\.1375, 0\.1375\)/)
assert.equal(coverAnimation.frames.at(-1).transform, 'none')
assert.equal(artwork.style.getPropertyValue('visibility'), '', 'the real cover remains the only artwork layer')
assert.equal(container.style.getPropertyValue('transform'), '', 'the sheet itself is not translated')
assert.equal(container.children.length, 1, 'only the text/control ghost is layered over the clipped sheet')
assert.equal(container.children[0].style.top, '700px', 'the ghost stays pinned to the mini-player viewport slot')
assert.equal(container.children[0].nodes.get('.mini-player-artwork').style.getPropertyValue('visibility'), 'hidden')
assert.equal(navAnimation.frames[0].transform, 'none')
assert.equal(navAnimation.frames.at(-1).transform, 'translateY(72px)', 'opening uses the measured navigation exit distance')
assert.equal(active(backdrop).frames[0].opacity, 0)
assert.equal(active(background).frames.at(-1).opacity, 1)

surface.controller.sheetProgress.set(.5)
processFrame(16)
assert.equal(active(container).currentTime, 150, 'drag and spring progress seek the sheet timeline')
assert.equal(active(artwork).currentTime, 150, 'the real cover stays locked to sheet progress')
assert.equal(active(nav).currentTime, 150)
assert.equal(active(dismiss).currentTime, 150, 'dismiss handle follows drag and close progress')

const openingRun = surface.runs[0]
surface.controller.close()
assert.equal(active(container).currentTime, 150, 'reversing mid-flight does not rebuild or jump the timeline')
const closingRun = surface.runs[1]
openingRun.complete()
assert.equal(surface.controller.phase, 'animating', 'a stale spring callback cannot end a reversed transition')
surface.controller.sheetProgress.set(.4)
processFrame(24)
assert.equal(active(container).currentTime, 120)
surface.controller.open()
closingRun.complete()
assert.equal(surface.controller.phase, 'animating')
surface.controller.beginDrag(600, 100)
assert.equal(active(container).options.easing, 'linear', 'interrupting a tap transition with a drag switches scrubbing to linear')
surface.controller.cancelDrag()
surface.runs.at(-1).complete()
assert.equal(surface.controller.phase, 'open')
assert.equal(container.children.length, 0, 'the ghost is removed after the expanded endpoint')
assert.ok(classes.has('mobile-player-expanded'))
assert.ok(root.classes.has('surface-ready'))
assert.equal(resumed, 1)

surface.controller.close()
await new Promise(resolve => setImmediate(resolve))
const closingSheet = active(container)
const closingNav = active(nav)
assert.equal(closingSheet.currentTime, 300, 'closing starts at the expanded endpoint')
assert.equal(closingNav.frames.at(-1).transform, 'translateY(72px)', 'closing restores the dock from its measured expanded position')
surface.controller.sheetProgress.set(.5)
processFrame(32)
assert.equal(active(container).currentTime, 150)
surface.runs.at(-1).complete()
assert.equal(surface.controller.phase, 'closed')
assert.ok(!classes.has('mobile-player-expanded'))
assert.ok(!root.classes.has('surface-ready'), 'closed surface is hidden before WAAPI effects are released')
assert.equal(container.children.length, 0)
assert.equal(resumed, 2)
surface.renderer.destroy()
surface.controller.destroy()

// Without an artwork source, the same clipped shell still opens and cleans up.
root.nodes.delete('.am-flying-cover')
const fallback = createSurface()
fallback.controller.open()
await new Promise(resolve => setImmediate(resolve))
assert.ok(active(container), 'fallback sheet still has a clip animation')
assert.equal(active(artwork), undefined, 'missing source artwork does not create a phantom cover animation')
fallback.renderer.destroy()
fallback.controller.destroy()
assert.equal(container.children.length, 0)

// An integrated mini player uses the navigation rectangle as the sheet origin,
// but still moves the actual mini artwork rather than cloning it.
root.nodes.set('.am-flying-cover', artwork)
nav.rect = { left: 4, top: 760, width: 382, height: 60 }
const integrated = new Node({ left: 150, top: 770, width: 84, height: 48 })
const integratedCover = new Node({ left: 154, top: 776, width: 36, height: 36 })
integrated.nodes.set('.mini-player-artwork', integratedCover)
nav.contains = node => node === integrated
nav.getBoundingClientRect = () => ({
  ...nav.rect,
  top: nav.rect.top + (classes.has('mobile-player-expanded') ? 84 : 0),
})
integrated.getBoundingClientRect = () => ({
  ...integrated.rect,
  top: integrated.rect.top + (classes.has('mobile-player-expanded') ? 84 : 0),
})
integratedCover.getBoundingClientRect = () => ({
  ...integratedCover.rect,
  top: integratedCover.rect.top + (classes.has('mobile-player-expanded') ? 84 : 0),
})
document.querySelector = selector => {
  if (selector === '.mobile-tab-bar') return nav
  if (selector === '.mobile-integrated-player') return integrated
  if (selector === '.mobile-mini-player') return null
  return null
}
const integratedSurface = createSurface()
integratedSurface.controller.open()
await new Promise(resolve => setImmediate(resolve))
assert.equal(container.children.length, 0, 'integrated navigation does not need a duplicate mini ghost')
assert.equal(active(container).frames[0].clipPath, 'inset(760px 4px 24px 4px round 28px 28px 0px 0px)')
assert.equal(active(nav).frames.at(-1).transform, 'translateY(84px)')
assert.match(active(artwork).frames[0].transform, /translate\(130px, 656px\) scale\(0\.1125, 0\.1125\)/)
assert.equal(integratedCover.style.getPropertyValue('visibility'), 'hidden', 'the dock artwork is hidden while the real cover takes over')
integratedSurface.runs.at(-1).complete()
assert.equal(integratedSurface.controller.phase, 'open')
assert.equal(integratedCover.style.getPropertyValue('visibility'), '', 'the dock artwork is restored after opening')

integratedSurface.controller.close()
await new Promise(resolve => setImmediate(resolve))
assert.equal(active(nav).frames.at(-1).transform, 'translateY(84px)', 'reverse transition uses the measured navigation travel')
assert.equal(integratedCover.style.getPropertyValue('visibility'), 'hidden', 'the dock artwork stays hidden during the return handoff')
integratedSurface.runs.at(-1).complete()
assert.equal(integratedSurface.controller.phase, 'closed')
assert.equal(integratedCover.style.getPropertyValue('visibility'), '', 'the dock artwork is restored after closing')
integratedSurface.renderer.destroy()
integratedSurface.controller.destroy()

MotionGlobalConfig.useManualTiming = false
console.log('mobile player sheet: legacy clip reveal, real cover FLIP, direct seeking, reversal, navigation and cleanup passed')
