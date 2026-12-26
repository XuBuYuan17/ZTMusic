/** 用容器宽度切换类名，替代 Chrome 105 才支持的 @container 查询。 */
export function containerClasses(node: HTMLElement, thresholds: Record<string, number>) {
  const entries = Object.entries(thresholds)
  const sync = () => {
    const width = node.clientWidth
    for (const [name, min] of entries) node.classList.toggle(name, width >= min)
  }
  const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(sync)
  observer?.observe(node)
  sync()
  return { destroy() { observer?.disconnect() } }
}
