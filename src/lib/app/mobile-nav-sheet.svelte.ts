/**
 * 移动端底部导航卡片的状态。
 *
 * 放在模块级：App（返回链路）、MobileApp（底栏上拉手势）、卡片组件共用同一份进度。
 * 拖拽/吸附复用播放器那套 controller，底栏上拉和迷你播放器上拉手感一致。
 */
import { createPlayerSurfaceController } from '../player-motion/controller.ts'

const controller = createPlayerSurfaceController({ spring: { stiffness: 180, damping: 25, mass: 1 } })

let open = $state(false)
controller.subscribe(({ phase }) => { open = phase !== 'closed' })

export const mobileNavSheet = {
  controller,
  get open() { return open },
  close(): void { controller.close() },
}
