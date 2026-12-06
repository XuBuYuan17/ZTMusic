import assert from 'node:assert/strict'
import { hapticTap, installHapticFeedback, shouldHapticTarget } from './haptics.ts'

// navigator.vibrate 在 Node 里不存在，用最小的假对象替身
const calls: number[] = []
Object.defineProperty(globalThis, 'navigator', {
  value: { vibrate: (ms: number) => { calls.push(ms); return true } },
  configurable: true,
})

type FakeElement = { closest: (selector: string) => FakeElement | null; disabled?: boolean; getAttribute?: (name: string) => string | null }
const el = (attrs: { disabled?: boolean; ariaDisabled?: string; hapticOff?: boolean } = {}): FakeElement => {
  const self: FakeElement = {
    disabled: attrs.disabled,
    getAttribute: (name: string) => (name === 'aria-disabled' ? attrs.ariaDisabled ?? null : null),
    closest: (selector: string) => {
      if (selector === '[data-haptic="off"]') return attrs.hapticOff ? ({} as FakeElement) : null
      return self
    },
  }
  return self
}

// 判定：可点元素触发，禁用 / 显式关闭的不触发，空白处不触发
assert.equal(shouldHapticTarget(el() as unknown as EventTarget), true)
assert.equal(shouldHapticTarget(el({ disabled: true }) as unknown as EventTarget), false)
assert.equal(shouldHapticTarget(el({ ariaDisabled: 'true' }) as unknown as EventTarget), false)
assert.equal(shouldHapticTarget(el({ hapticOff: true }) as unknown as EventTarget), false)
assert.equal(shouldHapticTarget({ closest: () => null } as unknown as EventTarget), false)
assert.equal(shouldHapticTarget(null), false)

// 触发与节流：45ms 内的第二次只算一次
calls.length = 0
assert.equal(hapticTap(), true)
assert.equal(hapticTap(), false)
assert.deepEqual(calls, [8])

// 全局监听：鼠标不震，手指/笔震
const listeners = new Map<string, (event: Event) => void>()
const root = {
  addEventListener: (type: string, handler: (event: Event) => void) => { listeners.set(type, handler) },
  removeEventListener: (type: string) => { listeners.delete(type) },
}
const dispose = installHapticFeedback(root as unknown as EventTarget)
const fire = (pointerType: string) => listeners.get('pointerdown')?.({ pointerType, target: el() } as unknown as Event)

calls.length = 0
await new Promise(resolve => setTimeout(resolve, 60))
fire('mouse')
assert.deepEqual(calls, [], '鼠标点按不震')
fire('touch')
assert.deepEqual(calls, [8], '手指点按震一次')
dispose()
assert.equal(listeners.size, 0, 'dispose 会摘掉监听')

console.log('haptics: 目标判定、节流与全局监听通过')
