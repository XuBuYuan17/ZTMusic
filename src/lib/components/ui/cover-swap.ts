/**
 * 封面换图的纯状态机：旧图先留在底图，新图 onload 后再溶解进来。
 * 抽出来是为了能跑自检（CoverImage.svelte 只负责把状态画出来）。
 */

export interface CoverSwap {
  /** 已经画完、可以当底图的地址 */
  shown: string
  /** 正在垫在下面的旧图 */
  base: string
  dissolving: boolean
}

export const initialCoverSwap: CoverSwap = { shown: '', base: '', dissolving: false }

/** 卡片身份变了（换了歌单）：直接用这个槽位上一次画出来的图，不跨卡片留底 */
export function coverOnSlot(state: CoverSwap, remembered: string): CoverSwap {
  if (state.shown === remembered && !state.base && !state.dissolving) return state
  return { shown: remembered, base: '', dissolving: false }
}

/** 地址变了：旧图挪到底层，等新图加载完再换 */
export function coverOnSource(state: CoverSwap, url: string): CoverSwap {
  if (!url || url === state.shown) return state
  // 幂等：底图已经就位就不要再造新对象，否则在 $effect 里读自己写自己会打转
  const base = state.shown || state.base
  return base === state.base ? state : { ...state, base }
}

/** 新图加载完成：有旧底图才播溶解，否则直接呈现 */
export function coverOnLoaded(state: CoverSwap, url: string): CoverSwap {
  const keep = !!state.base && state.base !== url
  return { shown: url, base: keep ? state.base : '', dissolving: keep }
}

/** 动画结束：丢掉底图 */
export function coverOnSettled(state: CoverSwap): CoverSwap {
  return state.base || state.dissolving ? { ...state, base: '', dissolving: false } : state
}
