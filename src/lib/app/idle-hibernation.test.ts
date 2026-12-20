import assert from 'node:assert/strict'
import { installIdleHibernation, installWindowOcclusion, isHibernated, isWindowHidden, onHibernationChange, setWindowOccluded, shouldHibernate, syncPlaybackActivity } from './idle-hibernation.ts'

assert.equal(shouldHibernate(true, true, false), true, 'hidden pages sleep even while playing')
assert.equal(shouldHibernate(false, false, false), true, 'stopped playback sleeps')
assert.equal(shouldHibernate(false, true, false), false, 'playing keeps decorative motion')
assert.equal(shouldHibernate(false, false, true), false, 'loading keeps spinners alive')

const classes = new Set<string>()
const listeners = new Map<string, () => void>()
let visibility: 'visible' | 'hidden' = 'visible'
const fakeDoc = {
  documentElement: {
    classList: {
      toggle(name: string, force?: boolean) { if (force) classes.add(name); else classes.delete(name) },
      remove(name: string) { classes.delete(name) },
    },
  },
  get visibilityState() { return visibility },
  addEventListener(name: string, listener: () => void) { listeners.set(name, listener) },
  removeEventListener(name: string) { listeners.delete(name) },
} as unknown as Document
const cleanup = installIdleHibernation(fakeDoc)
syncPlaybackActivity(false, false)
assert.equal(classes.has('is-idle'), true, 'idle class appears when playback stops')
syncPlaybackActivity(false, true)
assert.equal(classes.has('is-idle'), false, 'loading keeps interface animations active')
syncPlaybackActivity(true, false)
assert.equal(classes.has('is-idle'), false, 'playing clears idle class')
visibility = 'hidden'
listeners.get('visibilitychange')?.()
assert.equal(classes.has('is-idle'), true, 'hidden page hibernates even while playing')
visibility = 'visible'
listeners.get('visibilitychange')?.()
assert.equal(classes.has('is-idle'), false, 'visible again while playing clears idle')

// WebView2 最小化不触发 visibilitychange，只能由原生窗口状态补上这一段
let notified = 0
const offNotify = onHibernationChange(() => { notified++ })
setWindowOccluded(true)
assert.equal(classes.has('is-idle'), true, 'minimized window hibernates even while playing')
assert.equal(isHibernated(), true, 'frame loops read the same gate as CSS')
assert.ok(notified > 0, 'gate change notifies subscribers so loops can wake')
setWindowOccluded(false)
assert.equal(classes.has('is-idle'), false, 'restoring the window clears idle')
offNotify()
notified = 0
setWindowOccluded(true)
assert.equal(notified, 0, 'unsubscribed listeners stop receiving notices')
setWindowOccluded(false)

// 交互型循环只跟"窗口不再呈现"走：暂停时必须还能拖卡堆、外部歌词面板还要能刷新
syncPlaybackActivity(false, false)
assert.equal(isHibernated(), true, 'paused counts as hibernated for decorative loops')
assert.equal(isWindowHidden(), false, 'paused alone does not hide the window')
setWindowOccluded(true)
assert.equal(isWindowHidden(), true, 'minimizing hides the window regardless of playback')
setWindowOccluded(false)
syncPlaybackActivity(true, false)

const win = {
  handler: null as ((event: { payload: boolean }) => void) | null,
  minimized: false,
  onFocusChanged(handler: (event: { payload: boolean }) => void) {
    win.handler = handler
    return Promise.resolve(() => { win.handler = null })
  },
  isMinimized() { return Promise.resolve(win.minimized) },
}
const detach = installWindowOcclusion(win, 20)
await new Promise(resolve => setTimeout(resolve, 60))
assert.equal(classes.has('is-idle'), false, 'a non-minimized window is not occluded')
win.minimized = true
await new Promise(resolve => setTimeout(resolve, 80))
assert.equal(classes.has('is-idle'), true, 'polling catches minimize that never fired visibilitychange')
win.minimized = false
await new Promise(resolve => setTimeout(resolve, 80))
assert.equal(classes.has('is-idle'), false, 'restoring the window clears idle')
win.minimized = true
await new Promise(resolve => setTimeout(resolve, 80))
win.handler?.({ payload: true })
assert.equal(classes.has('is-idle'), false, 'regaining focus wakes the gate without waiting for a poll')
detach()
await new Promise(resolve => setTimeout(resolve, 80))
assert.equal(classes.has('is-idle'), false, 'detach stops polling and clears occlusion')

cleanup()
assert.equal(listeners.size, 0, 'visibility listener is removed on cleanup')
assert.equal(classes.has('is-idle'), false, 'cleanup clears idle class')
assert.equal(isHibernated(), false, 'cleanup leaves no stale occlusion state')

console.log('idle hibernation: visibility and playback states passed')
