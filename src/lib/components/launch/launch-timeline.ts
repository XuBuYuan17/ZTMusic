export type LaunchStage = 1 | 2 | 3 | 4

/** 01 拉弦 / 02 折纸 / 03 音刃 / 04 落位 的切换时刻（毫秒，相对挂载）。 */
export const LAUNCH_STAGES = [
  { stage: 1, at: 0 },
  { stage: 2, at: 520 },
  { stage: 3, at: 1250 },
  { stage: 4, at: 1880 },
] as const

/** 动画结束、准备交给父级执行淡出卸载的时刻。 */
export const LAUNCH_TOTAL_MS = 2700
/** 卸载时覆盖层淡出时长；与 LAUNCH_TOTAL_MS 相加为整段启动动画总时长。 */
export const LAUNCH_OUTRO_MS = 240
/** 同一页面会话内二次挂载 / 热启动的秒进时长。 */
export const LAUNCH_QUICK_MS = 260

let played = false

/** 只有同一个 JS 会话内再次挂载才秒进；刷新页面会重新完整播放，方便预览和冷启动。 */
export function hasPlayedLaunch(): boolean { return played }
export function markLaunchPlayed(): void { played = true }
