import { getContext, setContext } from 'svelte'

export type LayoutSurface = 'mobile' | 'desktop'
type LayoutSurfaceSource = () => LayoutSurface

const KEY = Symbol('zt-layout-surface')

/** 由两个应用入口在初始化时固定布局形态：移动端只渲染移动布局，桌面端只渲染 PC 布局。 */
export function provideLayoutSurface(surface: LayoutSurface | LayoutSurfaceSource): void {
  setContext<LayoutSurfaceSource>(KEY, typeof surface === 'function' ? surface : () => surface)
}

export function useLayoutSurface(): LayoutSurfaceSource {
  return getContext<LayoutSurfaceSource | undefined>(KEY) ?? (() => 'desktop')
}
