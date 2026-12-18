import assert from 'node:assert/strict'
import {
  HAND_DAMP_SPEED,
  HAND_SPRING_OMEGA,
  damp,
  formatUpdated,
  getRestingPose,
  glowForCard,
  hitTestRestingSlots,
  inertiaFromVelocity,
  stepCriticalSpring,
} from './hand-motion.ts'

// 临界阻尼弹簧：从偏移位置收敛且不越过目标
let value = 100
let velocity = 0
let maxOvershoot = 0
for (let frame = 0; frame < 60; frame++) {
  ;[value, velocity] = stepCriticalSpring(value, velocity, 0, HAND_SPRING_OMEGA, 1 / 60)
  maxOvershoot = Math.min(maxOvershoot, value)
}
assert.ok(Math.abs(value) < 0.01 && Math.abs(velocity) < 0.05, 'critical spring settles within one second')
assert.ok(maxOvershoot >= -1e-9, 'critical spring never overshoots the target')

// 帧率无关：60fps 与 144fps 在同样 1/6 秒后位置接近
let a = 10, av = 0, b = 10, bv = 0
for (let i = 0; i < 10; i++) [a, av] = stepCriticalSpring(a, av, 0, HAND_SPRING_OMEGA, 1 / 60)
for (let i = 0; i < 24; i++) [b, bv] = stepCriticalSpring(b, bv, 0, HAND_SPRING_OMEGA, 1 / 144)
assert.ok(Math.abs(a - b) < 0.05, `critical spring frame-rate independent (${a} vs ${b})`)

// 指数阻尼
assert.equal(damp(0, 100, HAND_DAMP_SPEED, 0), 0)
assert.ok(Math.abs(damp(0, 100, 9, 1 / 60) - 100 * (1 - Math.exp(-9 / 60))) < 1e-9, 'damp uses 1 - exp(-speed * dt)')
assert.ok(damp(0, 100, 9, 1 / 60) > 0 && damp(0, 100, 9, 1 / 60) < 100)

// 静态基准位姿
const desktopCenter = getRestingPose(0, 0, false)
assert.equal(desktopCenter.x, 0)
assert.ok(Math.abs(desktopCenter.y + 10) < 1e-9, 'focused card lifts 10px')
assert.ok(Math.abs(desktopCenter.scale - 1.06) < 1e-9, 'focused card scales to 1.06')
assert.equal(desktopCenter.z, 50)
assert.equal(desktopCenter.op, 1)
const desktopSide = getRestingPose(1, 0, false)
assert.equal(desktopSide.x, 78)
assert.ok(desktopSide.rot > 0 && desktopSide.scale < 1 && desktopSide.z < desktopCenter.z)
const mobileSide = getRestingPose(1, 0, true)
assert.equal(mobileSide.x, 54)
assert.ok(Math.abs(getRestingPose(0, 0, true).y + 10) < 1e-9)
assert.equal(getRestingPose(5, 0, false).op, 0, 'far cards fade out')

// 静态槽位命中：z 更高的中心牌优先
const stage = { left: 0, top: 0, width: 800, height: 420 }
assert.equal(hitTestRestingSlots(400, 200, stage, 6, 0, false), 0, 'center hit returns focused card')
const sideHit = hitTestRestingSlots(550, 215, stage, 6, 0, false)
assert.equal(sideHit, 1, 'clicking side slot hits the side card')
assert.equal(hitTestRestingSlots(5, 5, stage, 3, 0, false), null, 'empty area misses')

// 惯性限幅与时间格式化
assert.equal(inertiaFromVelocity(1000), 2.4)
assert.equal(inertiaFromVelocity(-1000), -2.4)
assert.equal(inertiaFromVelocity(0), 0)
const now = Date.UTC(2026, 11, 19, 12, 0, 0)
assert.equal(formatUpdated(undefined, now), '已同步')
assert.equal(formatUpdated(now - 3600_000, now), '更新于今天')
assert.equal(formatUpdated(now - 26 * 3600_000, now), '更新于昨天')
assert.equal(formatUpdated(now - 5 * 86400_000, now), '更新于 5 天前')

// 氛围光晕颜色确定且合法
const glowA = glowForCard({ id: 'pl-1', kind: 'owned' })
const glowB = glowForCard({ id: 'pl-1', kind: 'owned' })
assert.deepEqual(glowA, glowB)
for (const channel of [...glowA.primary, ...glowA.secondary]) assert.ok(channel >= 0 && channel <= 255)
console.log('hand motion: critical spring, damping, resting slots, hit test, inertia, formatting and glow passed')
