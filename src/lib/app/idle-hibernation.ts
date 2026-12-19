/**
 * Zero-frame idle hibernation: when the page is hidden, the window is minimized,
 * or playback is stopped (and not loading), pause decorative infinite CSS
 * animations and let JS frame loops park themselves.
 *
 * ponytail: WebView2 does not raise visibilitychange for a minimized window, so
 * `document.hidden` alone never covers the "minimized while playing" case — the
 * native window state has to be fed in through installWindowOcclusion().
 */
export function shouldHibernate(hidden: boolean, playing: boolean, loading: boolean): boolean {
  return hidden || (!playing && !loading)
}

let root: HTMLElement | null = null
let hidden = false
let occluded = false
let playing = true
let loading = false
const listeners = new Set<() => void>()

function apply(): void {
  root?.classList.toggle('is-idle', shouldHibernate(hidden || occluded, playing, loading))
  for (const notify of listeners) notify()
}

/** Single source of truth for rAF loops, so JS stops on the same gate CSS does. */
export function isHibernated(): boolean {
  return shouldHibernate(hidden || occluded, playing, loading)
}

/**
 * 只看窗口是否不再呈现（隐藏/最小化），不看播放状态。
 * 交互型循环（拖拽卡堆）和暂停后仍要更新的对外桥接用这个，
 * 否则用户暂停就再也拖不动、外部面板也停在最后一句。
 */
export function isWindowHidden(): boolean {
  return hidden || occluded
}

/** 停机/唤醒的唯一入口：循环靠它挂起与恢复，不必各自监听 visibilitychange。 */
export function onHibernationChange(listener: () => void): () => void {
  listeners.add(listener)
  return () => { listeners.delete(listener) }
}

export function syncPlaybackActivity(isPlaying: boolean, isLoading = false): void {
  playing = !!isPlaying
  loading = !!isLoading
  apply()
}

interface OcclusionWindow {
  onFocusChanged(handler: (event: { payload: boolean }) => void): Promise<() => void>
  isMinimized(): Promise<boolean>
}

/**
 * 最小化时窗口不再呈现，但 WebView2 仍按刷新率合成整屏。失焦后查一次原生最小化
 * 状态来补上 visibilitychange 漏掉的那一段；恢复焦点即解除。
 */
export function installWindowOcclusion(win: OcclusionWindow, delayMs = 150): () => void {
  let disposed = false
  let unlisten: (() => void) | null = null
  let timer: ReturnType<typeof setTimeout> | null = null
  const mark = (value: boolean) => {
    if (disposed) return
    occluded = value
    apply()
  }
  const probe = (retry: number) => {
    void win.isMinimized().then(value => {
      mark(value)
      // 系统可能还没写完最小化状态，补一次延迟复查，避免漏掉 Win+D / 任务栏最小化
      if (!value && retry > 0) {
        if (timer !== null) clearTimeout(timer)
        timer = setTimeout(() => { timer = null; probe(retry - 1) }, delayMs * 4)
      }
    }).catch(() => {})
  }
  void win.onFocusChanged(({ payload }) => {
    if (timer !== null) { clearTimeout(timer); timer = null }
    if (payload) { mark(false); return }
    // 失焦不等于最小化（切到别的窗口仍在呈现），等系统完成状态切换再判定
    timer = setTimeout(() => { timer = null; probe(1) }, delayMs)
  }).then(fn => {
    if (disposed) fn()
    else unlisten = fn
  }).catch(() => {})
  probe(0)
  return () => {
    disposed = true
    if (timer !== null) clearTimeout(timer)
    unlisten?.()
    occluded = false
    apply()
  }
}

/** 标题栏最小化按钮可直接调用，省掉一次失焦探测的延迟。 */
export function setWindowOccluded(value: boolean): void {
  occluded = !!value
  apply()
}

export function installIdleHibernation(doc: Document = document): () => void {
  const target = doc.documentElement
  root = target
  const sync = () => {
    hidden = doc.visibilityState === 'hidden'
    apply()
  }
  sync()
  doc.addEventListener('visibilitychange', sync)
  return () => {
    doc.removeEventListener('visibilitychange', sync)
    target.classList.remove('is-idle')
    occluded = false
    if (root === target) root = null
  }
}
