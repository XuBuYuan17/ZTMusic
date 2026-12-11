import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL(`../${path}`, import.meta.url), 'utf8')
const [app, mini, sheet, mobile, rendererSource, mobileCss, controls, loading] = await Promise.all([
  read('src/App.svelte'),
  read('src/lib/components/MobileMiniPlayer.svelte'),
  read('src/lib/components/MobilePlayerSurface.svelte'),
  read('src/lib/components/MobileApp.svelte'),
  read('src/lib/player-motion/renderer.ts'),
  read('src/styles/mobile/lyrics.css'),
  read('src/lib/components/PlaybackControls.svelte'),
  read('src/lib/components/LoadingIndicator.svelte'),
])

// The branded startup overlay is gone; normal player interactions must no longer carry
// startup-only gating or metadata.
assert.doesNotMatch(app, /StartupSplash|startupActive|startupShellReady|startupPending/, 'app shell must not depend on branded splash state')
assert.doesNotMatch(mini, /startupPending|data-startup-cover/, 'mini player must not carry splash handoff state')
assert.doesNotMatch(sheet, /startupPending|playerFocus/, 'fullscreen player must use its normal enter/focus lifecycle only')
assert.match(sheet, /use:enter use:dialogFocus=\{close\}/, 'player sheet enter motion and focus lifecycle mount together')
assert.ok(app.includes('class:floating-dock=') && mini.includes('use:playerSurfaceGesture'), 'floating layout reuses the classic mini player and its drag-to-open gesture')
assert.ok(app.includes('<MobileMiniPlayer controller={mobileSurface}'), 'the mini player in the floating row shares the same surface controller')
assert.match(rendererSource, /set\(sheet, 'transform', `translate3d\(0, \$\{visual\.panelTranslateY\}px, 0\)`\)/, 'mobile reveal is a single translated panel')
assert.doesNotMatch(rendererSource, /set\(sheet, 'clip-path'/, 'mobile reveal does not rasterize a changing clip path')
assert.match(mobileCss, /background: var\(--bg\)/, 'the translated surface has an opaque theme background')
assert.match(controls, /<LoadingIndicator/, 'full player uses the shared loading indicator')
assert.match(mini, /<LoadingIndicator/, 'mini player uses the shared loading indicator')
assert.match(loading, /disc-orbit/)
assert.match(loading, /prefers-reduced-motion/)

// Protect the visual contract with the real renderer, without locking its animation API.
const { createPlayerSurfaceController } = await import('../src/lib/player-motion/controller.ts')
const { renderPlayerSurface } = await import('../src/lib/player-motion/renderer.ts')
const { MotionGlobalConfig, processFrame } = await import('motion')
MotionGlobalConfig.useManualTiming = true
class Styles {
  values = new Map()
  removed = []
  getPropertyValue(name) { return this.values.get(name)?.value || '' }
  getPropertyPriority(name) { return this.values.get(name)?.priority || '' }
  setProperty(name, value, priority = '') { this.values.set(name, { value, priority }) }
  removeProperty(name) { this.removed.push(name); this.values.delete(name) }
}
class Node extends EventTarget {
  style = new Styles()
  className = ''
  classes = new Set()
  classList = { add: name => this.classes.add(name), remove: name => this.classes.delete(name) }
  children = []
  nodes = new Map()
  constructor(rect = { left: 24, top: 120, width: 320, height: 320 }) { super(); this.rect = rect }
  getBoundingClientRect() { return this.rect }
  closest() { return null }
  querySelector(selector) { return this.nodes.get(selector) || null }
  querySelectorAll(selector) { return selector.startsWith('.am-track-info') ? [this.nodes.get('.content')].filter(Boolean) : [] }
  cloneNode() { return new Node(this.rect) }
  setAttribute() {}
  removeAttribute() {}
  append(node) { this.children.push(node) }
  remove() { this.removed = true }
}
const classes = new Set()
const html = { classList: { add: name => classes.add(name), remove: name => classes.delete(name) } }
const media = new EventTarget()
globalThis.window = Object.assign(new EventTarget(), { matchMedia: () => media })
globalThis.document = Object.assign(new EventTarget(), { documentElement: html, hidden: false })
globalThis.innerWidth = 390
globalThis.innerHeight = 844
globalThis.getComputedStyle = () => ({ opacity: '.8', transform: 'none', borderRadius: '12px', padding: '8px' })
const root = new Node(), player = new Node(), container = new Node(), nav = new Node(), artwork = new Node()
const backdrop = new Node(), content = new Node()
// The destination cover's screen rect follows the sheet's transform. Remeasurement
// must temporarily remove that presentation offset or the target drifts down by it.
artwork.getBoundingClientRect = () => {
  const match = container.style.getPropertyValue('transform').match(/-?[0-9.]+px/)
  return { ...artwork.rect, top: artwork.rect.top + (match ? Number.parseFloat(match[0]) : 0) }
}
const miniNode = new Node({ left: 16, top: 700, width: 358, height: 64 })
miniNode.nodes.set('.mini-player-artwork', new Node({ left: 24, top: 710, width: 44, height: 44 }))
root.nodes = new Map([['.ly-container', container], ['.apple-music-player', player], ['.am-flying-cover', artwork], ['.m-player-backdrop', backdrop], ['.content', content]])
document.querySelector = selector => selector === '.mobile-mini-player' ? miniNode : selector === '.mobile-tab-bar' ? nav : null
const runs = []
const surface = createPlayerSurfaceController({ reducedMotion: () => false, animate(_value, target, options) {
  runs.push({ target, complete: options.onComplete }); return { stop() {} }
} })
let suspended = 0
player.addEventListener('mobile-player-suspend', () => suspended++)
const renderer = renderPlayerSurface(root, surface)
surface.open()
assert.equal(suspended, 1)
assert.ok(root.classes.has('surface-ready'), 'first visible frame has already been composed')
await new Promise(resolve => setImmediate(resolve))
assert.equal(container.style.getPropertyValue('transform'), 'translate3d(0, 844px, 0)', 'remeasure reapplies the translated fullscreen panel before returning')
assert.ok(!backdrop.style.removed.includes('opacity'), 'remeasure never resets the scrim')
assert.ok(!artwork.style.removed.includes('visibility'), 'remeasure does not reveal duplicate artwork')
assert.equal(artwork.style.getPropertyValue('visibility'), 'hidden')
assert.equal(root.children.length, 2, 'shared artwork and mini text have independent visual layers')
assert.equal(nav.style.getPropertyValue('transform'), 'translateY(0%)')
surface.sheetProgress.set(.5)
processFrame(16)
assert.equal(nav.style.getPropertyValue('transform'), 'translateY(50%)')
assert.equal(backdrop.style.getPropertyValue('opacity'), '0.5')
assert.equal(container.style.getPropertyValue('background-color'), 'var(--bg)', 'the player follows the current theme throughout the transition')
assert.ok(Math.abs(Number(content.style.getPropertyValue('opacity')) - .8 * (.2 / .55)) < .0001)
assert.equal(container.style.getPropertyValue('transform'), 'translate3d(0, 422px, 0)')
const shared = root.children[1]
assert.equal(shared.style.transform, 'translate(24px, 415px) scale(0.56875)')
const midpoint = shared.style.transform
surface.close()
assert.equal(shared.style.transform, midpoint, 'reversal keeps exactly the current shared-cover geometry')
assert.equal(root.children.length, 2, 'reversal reuses the visual layers')
runs[0].complete()
assert.equal(surface.phase, 'animating', 'stale callbacks cannot end the active closing transition')
surface.open()
runs.at(-1).complete()
assert.equal(artwork.style.getPropertyValue('visibility'), '')
assert.ok(root.children.every(node => node.removed), 'endpoint handoff removes shared visual layers')
assert.equal(nav.style.getPropertyValue('transform'), '')
assert.ok(classes.has('mobile-player-expanded'))
nav.getBoundingClientRect = () => ({ ...nav.rect, top: nav.rect.top + (classes.has('mobile-player-expanded') ? 72 : 0) })
root.children = []
surface.close()
assert.equal(nav.style.getPropertyValue('transform'), 'translateY(72px)', 'closing starts at the current offscreen dock position')
assert.equal(root.children.length, 2, 'closing uses the same mini and artwork layers as opening')
assert.equal(root.children[0].style.opacity, '0')
surface.sheetProgress.set(.09)
processFrame(24)
assert.ok(Number(root.children[0].style.opacity) > 0, 'the mini player visual appears before the endpoint')
assert.equal(miniNode.nodes.get('.mini-player-artwork').style.getPropertyValue('visibility'), 'hidden', 'the in-flight cover has a single visual owner')
assert.equal(container.style.getPropertyValue('background-color'), 'var(--bg)', 'the closing player retains the current theme')
runs.at(-1).complete()
assert.ok(!classes.has('mobile-player-expanded'))
assert.ok(!root.classes.has('surface-ready'), 'closed surface is hidden before clip overrides are restored')
assert.equal(nav.style.getPropertyValue('transform'), '')
assert.equal(miniNode.style.getPropertyValue('opacity'), '')
assert.equal(miniNode.nodes.get('.mini-player-artwork').style.getPropertyValue('visibility'), '')
renderer.destroy()
surface.destroy()

// No source artwork: the shell still follows the progress, without invalid cover math.
root.children = []
root.nodes.delete('.am-flying-cover')
const fallback = createPlayerSurfaceController({ reducedMotion: () => false, animate() { return { stop() {} } } })
const fallbackRenderer = renderPlayerSurface(root, fallback)
fallback.open()
assert.equal(root.children.length, 1)
fallback.sheetProgress.set(.7)
processFrame(32)
assert.equal(nav.style.getPropertyValue('transform'), 'translateY(70%)')
fallbackRenderer.destroy()
fallback.destroy()
assert.equal(nav.style.getPropertyValue('transform'), '', 'unmount restores the navigation style')
assert.equal(container.style.getPropertyValue('transform'), '')

root.children = []
root.nodes.set('.am-flying-cover', artwork)
miniNode.closest = selector => selector === '.floating-dock' ? {} : null
const floating = createPlayerSurfaceController({ reducedMotion: () => false, animate() { return { stop() {} } } })
const floatingRenderer = renderPlayerSurface(root, floating)
floating.beginDrag(700)
floating.sheetProgress.set(.15)
processFrame(40)
assert.equal(container.style.getPropertyValue('opacity'), '', 'floating sheet stays fully opaque during the handoff')
floating.sheetProgress.set(.5)
processFrame(44)
assert.equal(container.style.getPropertyValue('background-color'), 'var(--bg)', 'floating sheet keeps its opaque theme surface')
floatingRenderer.destroy()
floating.destroy()
assert.equal(container.style.getPropertyValue('transform'), '', 'floating handoff restores the panel transform on teardown')
miniNode.closest = () => null

root.children = []
root.nodes.set('.am-flying-cover', artwork)
nav.rect = { left: 4, top: 760, width: 382, height: 60 }
const integrated = new Node({ left: 150, top: 770, width: 84, height: 48 })
integrated.nodes.set('.mini-player-artwork', new Node({ left: 154, top: 776, width: 36, height: 36 }))
nav.contains = node => node === integrated
nav.getBoundingClientRect = () => ({ ...nav.rect, top: nav.rect.top + (classes.has('mobile-player-expanded') && !nav.style.getPropertyValue('transform') ? 84 : 0) })
integrated.getBoundingClientRect = () => ({ ...integrated.rect, top: integrated.rect.top + (classes.has('mobile-player-expanded') && !nav.style.getPropertyValue('transform') ? 84 : 0) })
const integratedCover = integrated.nodes.get('.mini-player-artwork')
integratedCover.getBoundingClientRect = () => ({ ...integratedCover.rect, top: integratedCover.rect.top + (classes.has('mobile-player-expanded') && !nav.style.getPropertyValue('transform') ? 84 : 0) })
globalThis.getComputedStyle = () => ({ opacity: '.8', transform: 'none', borderRadius: '999px', borderTopLeftRadius: '999px', padding: '8px' })
document.querySelector = selector => selector === '.mobile-integrated-player' ? integrated : selector === '.mobile-tab-bar' ? nav : null
const integratedRuns = []
const integratedSurface = createPlayerSurfaceController({ reducedMotion: () => false, animate(_value, target, options) { integratedRuns.push({ target, complete: options.onComplete }); return { stop() {} } } })
const integratedRenderer = renderPlayerSurface(root, integratedSurface)
integratedSurface.open()
assert.equal(root.children.length, 1, 'the floating bar animates as one layer; only the shared artwork is cloned')
assert.equal(container.style.getPropertyValue('transform'), 'translate3d(0, 844px, 0)', 'player starts below the viewport as a solid panel')
assert.equal(root.children[0].style.left, '0', 'the shared layer is the player artwork, not a copy of the dock bar')
assert.equal(integratedCover.style.getPropertyValue('visibility'), 'hidden', 'the moving artwork does not duplicate the dock cover')
await new Promise(resolve => setImmediate(resolve))
assert.equal(container.style.getPropertyValue('transform'), 'translate3d(0, 844px, 0)', 'remeasure retains the solid panel start position')
integratedSurface.sheetProgress.set(.5)
processFrame(48)
assert.equal(nav.style.getPropertyValue('transform'), 'translateY(42px)', 'floating bar travels completely below the viewport')
assert.equal(container.style.getPropertyValue('transform'), 'translate3d(0, 422px, 0)')
assert.equal(root.children[0].style.transform, 'translate(89px, 448px) scale(0.55625)', 'cover moves from its own position, not the whole bar')
const integratedMidpoint = root.children[0].style.transform
integratedSurface.close()
assert.equal(root.children[0].style.transform, integratedMidpoint, 'a quick reversal retains the floating-cover position')
integratedSurface.open()
integratedRuns.at(-1).complete()
assert.equal(integratedCover.style.getPropertyValue('visibility'), '', 'opening restores the original artwork')
integratedSurface.close()
await new Promise(resolve => setImmediate(resolve))
integratedSurface.sheetProgress.set(.5)
processFrame(64)
assert.equal(nav.style.getPropertyValue('transform'), 'translateY(42px)', 'closing measures the visible dock position even while it is hidden')
integratedRuns.at(-1).complete()
assert.equal(integratedCover.style.getPropertyValue('visibility'), '', 'closing restores the original artwork')
integratedRenderer.destroy()
integratedSurface.destroy()
MotionGlobalConfig.useManualTiming = false
console.log('mobile player sheet: continuous geometry, shared cover, navigation, reversal, ownership and cleanup passed')
