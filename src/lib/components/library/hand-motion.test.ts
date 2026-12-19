import assert from 'node:assert/strict'
import {
  HAND_DAMP_SPEED,
  HAND_SPRING_OMEGA,
  buildEnterPhysics,
  damp,
  formatUpdated,
  getRestingPose,
  glowForCard,
  hitTestRestingSlots,
  hoverPose,
  inertiaFromVelocity,
  morphPoseForRect,
  releaseDeckVelocity,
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

// 悬停姿态：居中微呼吸零位移，侧边抬升 9px / 回正 15%，中间距离平滑过渡
const centerHover = hoverPose(desktopCenter, true)
assert.ok(Math.abs(centerHover.y - desktopCenter.y) < 1e-9, 'center hover has no vertical shift')
assert.ok(Math.abs(centerHover.scale - (desktopCenter.scale + 0.015)) < 1e-9, 'center hover scales +0.015')
const sideHover = hoverPose(desktopSide, true)
assert.ok(Math.abs(sideHover.y - (desktopSide.y - 9)) < 1e-9, 'side hover lifts 9px')
assert.ok(Math.abs(sideHover.rot - desktopSide.rot * 0.85) < 1e-9, 'side hover unrotates 15%')
assert.ok(Math.abs(sideHover.br - 1.02) < 1e-9, 'side hover brightens to 1.02')
const neighborYield = hoverPose(desktopSide, false, -1)
assert.equal(neighborYield.x, desktopSide.x - 3, 'adjacent card yields 3px')
const midHover = hoverPose({ ...desktopSide, absD: 0.35 }, true)
assert.ok(midHover.y < desktopSide.y && midHover.y > centerHover.y - 10, 'hover lift blends by distance')
assert.ok(midHover.scale > desktopSide.scale && midHover.scale < desktopSide.scale + 0.02, 'hover scale blends continuously')
const farHover = hoverPose({ ...desktopSide, absD: 0.7 }, true)
assert.ok(Math.abs(farHover.y - (desktopSide.y - 9)) < 1e-9, 'side hover weight reaches full outside center zone')

// 网格→手牌初始位姿：从旧矩形中心与宽度换算，缺失矩形回落到发牌初始态
const enterPose = morphPoseForRect({ left: 100, top: 50, width: 180, height: 180 }, { x: 400, y: 200 }, 224)
assert.deepEqual(enterPose, { x: -210, y: -60, scale: 180 / 224 })
const enterPhysics = buildEnterPhysics([{ id: 'a', kind: 'owned' }, { id: 'b', kind: 'owned' }], { a: { left: 100, top: 50, width: 180, height: 180 } }, { x: 400, y: 200 }, 0, false, 1000)
assert.ok(Math.abs(enterPhysics[0]!.x + 210) < 1e-9 && enterPhysics[0]!.op === 1 && enterPhysics[0]!.dealAt === 0, 'known rect starts at grid pose')
assert.ok(enterPhysics[1]!.op === 0 && enterPhysics[1]!.dealAt === 1000 + 26, 'missing rect falls back to deal pose')

// 惯性限幅与时间格式化
assert.equal(inertiaFromVelocity(1000), 2.4)
assert.equal(inertiaFromVelocity(-1000), -2.4)
assert.equal(inertiaFromVelocity(0), 0)
assert.equal(releaseDeckVelocity(0, 6, 1, HAND_SPRING_OMEGA), 6, 'release velocity preserved within overshoot limit')
assert.ok(Math.abs(releaseDeckVelocity(0, 60, 1, HAND_SPRING_OMEGA) - 9.72) < 1e-9, 'release velocity capped by critical spring budget')
assert.equal(releaseDeckVelocity(0, -6, 1, HAND_SPRING_OMEGA), 0, 'release velocity away from target is dropped')
assert.equal(releaseDeckVelocity(1, 6, 1, HAND_SPRING_OMEGA), 0, 'release on target has no residual velocity')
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
