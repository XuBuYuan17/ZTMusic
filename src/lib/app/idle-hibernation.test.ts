import assert from 'node:assert/strict'
import { installIdleHibernation, shouldHibernate, syncPlaybackActivity } from './idle-hibernation.ts'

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
cleanup()
assert.equal(listeners.size, 0, 'visibility listener is removed on cleanup')
assert.equal(classes.has('is-idle'), false, 'cleanup clears idle class')

console.log('idle hibernation: visibility and playback states passed')
