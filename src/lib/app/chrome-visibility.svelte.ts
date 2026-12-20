/**
 * 顶部浮层（窗户控制按钮、歌词页音量条）共用的一套显隐时钟。
 *
 * 之前两边各有一套独立定时与热区（5000ms vs 2600ms，且音量弹窗打开时完全拒绝隐藏），
 * 所以它们在同一个角落里从不同时出现、也不同时消失。这里收敛成单一状态：
 * 任一热区被鼠标进入就整组唤醒，离开后同一个延时整组隐去，hover 或焦点落在
 * 其中任何一个浮层内都会挂起隐藏。
 */
export const CHROME_HIDE_DELAY = 5000

// $state 只能作变量声明初始化或类字段，不能塞进导出的对象字面量（同 player.svelte.ts 的写法）
class ChromeVisibility {
  visible = $state(true)
}

export const chrome = new ChromeVisibility()

type Zone = (event: PointerEvent) => boolean

const zones = new Set<Zone>()
const holds = new Map<string, Element | undefined>()
let timer: ReturnType<typeof setTimeout> | null = null
let listening = false

function clearTimer(): void {
  if (timer === null) return
  clearTimeout(timer)
  timer = null
}

export function scheduleChromeHide(): void {
  clearTimer()
  if (!chrome.visible) return
  timer = setTimeout(() => {
    timer = null
    if (holds.size === 0) chrome.visible = false
  }, CHROME_HIDE_DELAY)
}

export function wakeChrome(): void {
  chrome.visible = true
  scheduleChromeHide()
}

/** 转场动画期间强制收起，避免浮层跟着舞台一起被拖着走。 */
export function hideChromeNow(): void {
  clearTimer()
  chrome.visible = false
}

/** hover 或焦点落在某个浮层内部时挂起隐藏；root 用于在"组外按下"时自动解除。
 *  点击页面空白处不会触发 focusout，焦点会一直留在浮层里，
 *  没有这条解除路径整组浮层就永不隐藏（真机实测复现过）。 */
export function holdChrome(reason: string, root?: Element): void {
  holds.set(reason, root)
  clearTimer()
}

export function releaseChrome(reason: string): void {
  holds.delete(reason)
  scheduleChromeHide()
}

function onPointerDown(event: PointerEvent): void {
  const target = event.target
  if (!(target instanceof Element)) return
  for (const [reason, root] of [...holds]) {
    if (root && !root.contains(target)) releaseChrome(reason)
  }
}

function onPointerMove(event: PointerEvent): void {
  for (const zone of zones) {
    if (zone(event)) {
      wakeChrome()
      return
    }
  }
}

function onPointerLeave(): void {
  scheduleChromeHide()
}

/** 返回注销函数；热区为空时自动摘掉全局监听。 */
export function registerChromeZone(zone: Zone): () => void {
  zones.add(zone)
  if (!listening) {
    listening = true
    window.addEventListener('pointermove', onPointerMove, { passive: true })
    window.addEventListener('pointerdown', onPointerDown, { passive: true, capture: true })
    document.documentElement.addEventListener('pointerleave', onPointerLeave)
  }
  return () => {
    zones.delete(zone)
    if (zones.size === 0 && listening) {
      listening = false
      window.removeEventListener('pointermove', onPointerMove)
      window.removeEventListener('pointerdown', onPointerDown, { capture: true } as EventListenerOptions)
      document.documentElement.removeEventListener('pointerleave', onPointerLeave)
      clearTimer()
    }
  }
}
