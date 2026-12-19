export interface HandCardInfo {
  id: string
  kind: string
}

export interface HandPose {
  x: number
  y: number
  rot: number
  scale: number
  op: number
  br: number
  z: number
  absD: number
}

export interface StageRect {
  left: number
  top: number
  width: number
  height: number
}

export const HAND_SPRING_OMEGA = 13.5
export const HAND_DAMP_SPEED = 9
export const HAND_INERTIA_LIMIT = 2.4
export const HAND_DEADZONE_PC = 18
export const HAND_DEADZONE_TOUCH = 8
export const HAND_CARD_SIZE = { desktop: 224, mobile: 184 } as const

/** 临界阻尼弹簧解析解：落位干脆、无过冲回弹，60/144fps 结果一致 */
export function stepCriticalSpring(val: number, vel: number, target: number, omega: number, dt: number): readonly [number, number] {
  const diff = val - target
  const exp = Math.exp(-omega * dt)
  const nextVal = target + (diff + (vel + omega * diff) * dt) * exp
  const nextVel = (vel - (vel + omega * diff) * omega * dt) * exp
  return [nextVal, nextVel] as const
}

/** 帧率无关指数阻尼 */
export function damp(cur: number, target: number, speed: number, dt: number): number {
  return cur + (target - cur) * (1 - Math.exp(-speed * dt))
}

/** 静态基准位姿：渲染与命中检测共用，悬停不改布局基准 */
export function getRestingPose(index: number, deckPos: number, isMobile: boolean): HandPose {
  const d = index - deckPos
  const absD = Math.abs(d)
  const x = d * (isMobile ? 54 : 78)
  const centerLift = absD < 0.7 ? (1 - absD / 0.7) * 10 : 0
  const y = absD * absD * (isMobile ? 4.8 : 5.4) - centerLift
  const rot = Math.max(-16, Math.min(16, d * (isMobile ? 4.4 : 4.6)))
  const scale = absD < 0.5 ? 1.06 - absD * 0.12 : Math.max(0.78, 1 - (absD - 0.5) * 0.055)
  const op = absD > 4.4 ? 0 : Math.max(0.32, 1 - Math.max(0, absD - 2.6) * 0.40)
  const br = absD < 0.2 ? 1 : Math.max(0.54, 0.84 - absD * 0.08)
  const z = Math.round(50 - absD * 6)
  return { x, y, rot, scale, op, br, z, absD }
}

/** 按静态槽位与 z-index 从前到后命中，避免单卡 hover 事件造成抽搐 */
export function hitTestRestingSlots(
  clientX: number,
  clientY: number,
  rect: StageRect,
  count: number,
  deckPos: number,
  isMobile: boolean,
): number | null {
  const size = isMobile ? HAND_CARD_SIZE.mobile : HAND_CARD_SIZE.desktop
  const cx = rect.left + rect.width / 2
  const cy = rect.top + rect.height / 2
  const order: Array<{ i: number; pose: HandPose }> = []
  for (let i = 0; i < count; i++) {
    const pose = getRestingPose(i, deckPos, isMobile)
    if (pose.op <= 0.05) continue
    order.push({ i, pose })
  }
  order.sort((a, b) => b.pose.z - a.pose.z)
  for (const { i, pose } of order) {
    const half = (size * pose.scale) / 2
    const cardCx = cx + pose.x
    const cardCy = cy + pose.y
    if (clientX >= cardCx - half && clientX <= cardCx + half && clientY >= cardCy - half && clientY <= cardCy + half) return i
  }
  return null
}

export function inertiaFromVelocity(velocity: number): number {
  return Math.max(-HAND_INERTIA_LIMIT, Math.min(HAND_INERTIA_LIMIT, velocity * 0.13))
}

/** 保留拖拽释放速度，同时限制在临界阻尼不回弹的范围内 */
export function releaseDeckVelocity(value: number, velocity: number, target: number, omega: number): number {
  const diff = target - value
  if (!diff || !velocity || Math.sign(diff) !== Math.sign(velocity)) return 0
  return Math.sign(velocity) * Math.min(Math.abs(velocity), Math.abs(omega * diff) * 0.72)
}

function stringHash(value: string): number {
  let hash = 2166136261
  for (let i = 0; i < value.length; i++) hash = Math.imul(hash ^ value.charCodeAt(i), 16777619)
  return hash >>> 0
}

function hslToRgb(h: number, s: number, l: number): [number, number, number] {
  const sat = s / 100
  const light = l / 100
  const k = (n: number) => (n + h / 30) % 12
  const a = sat * Math.min(light, 1 - light)
  const f = (n: number) => light - a * Math.max(-1, Math.min(k(n) - 3, Math.min(9 - k(n), 1)))
  return [Math.round(f(0) * 255), Math.round(f(8) * 255), Math.round(f(4) * 255)]
}

export function glowForCard(card: HandCardInfo): { primary: [number, number, number]; secondary: [number, number, number] } {
  const hash = stringHash(card.id)
  const base = hash % 360
  return { primary: hslToRgb(base, 72, 58), secondary: hslToRgb((base + 64) % 360, 68, 52) }
}

export function formatUpdated(timestamp: number | undefined, now = Date.now()): string {
  if (!timestamp || !Number.isFinite(timestamp)) return '已同步'
  const ms = timestamp < 1e11 ? timestamp * 1000 : timestamp
  const diff = Math.max(0, now - ms)
  const day = 86_400_000
  if (diff < day) return '更新于今天'
  if (diff < day * 2) return '更新于昨天'
  if (diff < day * 30) return `更新于 ${Math.floor(diff / day)} 天前`
  const date = new Date(ms)
  return `更新于 ${date.getFullYear()}/${date.getMonth() + 1}/${date.getDate()}`
}

export function handPoseTransform(pose: { x: number; y: number; rot: number; scale: number }): string {
  return `translate3d(${pose.x.toFixed(2)}px, ${pose.y.toFixed(2)}px, 0) rotate(${pose.rot.toFixed(2)}deg) scale(${pose.scale.toFixed(4)})`
}

export interface HandHoverPose {
  x: number
  y: number
  rot: number
  scale: number
  br: number
  op: number
}

export interface HandEnterRect {
  left: number
  top: number
  width: number
  height: number
  opacity?: number
}

export type HandEnterMap = Record<string, HandEnterRect>

export interface HandCardPhysics {
  x: number
  y: number
  rot: number
  scale: number
  op: number
  br: number
  dealAt: number
}

/** 从网格位姿换算成手牌坐标系的初始位姿，用于两种布局之间连续过渡 */
export function morphPoseForRect(rect: HandEnterRect | undefined, center: { x: number; y: number } | null, base: number): { x: number; y: number; scale: number } | null {
  if (!rect || !center || !rect.width) return null
  return { x: rect.left + rect.width / 2 - center.x, y: rect.top + rect.height / 2 - center.y, scale: rect.width / base }
}

export function buildEnterPhysics(list: readonly HandCardInfo[], rects: HandEnterMap, center: { x: number; y: number } | null, target: number, mobile: boolean, now: number): HandCardPhysics[] {
  const base = mobile ? HAND_CARD_SIZE.mobile : HAND_CARD_SIZE.desktop
  return list.map((card, i) => {
    const rest = getRestingPose(i, target, mobile)
    const pose = morphPoseForRect(rects[card.id], center, base)
    return pose ? { ...pose, rot: 0, op: 1, br: 1, dealAt: 0 } : { x: 0, y: rest.y + 64, rot: 0, scale: 0.88, op: 0, br: rest.br, dealAt: now + i * 26 }
  })
}

/** 悬停偏移按卡片与中心的实际距离在居中微呼吸与侧边抬升之间平滑过渡，切牌途中不跳变 */
export function hoverPose(rest: HandPose, hovered: boolean, neighbor = 0): HandHoverPose {
  const x = rest.x + neighbor * 3
  if (!hovered) return { x, y: rest.y, rot: rest.rot, scale: rest.scale, br: rest.br, op: rest.op }
  const edge = rest.absD >= 0.7 ? 0 : 1 - rest.absD / 0.7
  const centerW = edge * edge * (3 - 2 * edge)
  const sideW = 1 - centerW
  return {
    x,
    y: rest.y - 9 * sideW,
    rot: rest.rot * (1 - 0.15 * sideW),
    scale: rest.scale + 0.015 * centerW + 0.02 * sideW,
    br: rest.br + Math.max(0, 1.02 - rest.br) * sideW,
    op: Math.min(1, rest.op + 0.12 * sideW),
  }
}
