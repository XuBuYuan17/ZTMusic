/** Temporarily promotes animated page surfaces to their own compositor layer. */
export function createAnimationLayers() {
  const promoted = new Map<HTMLElement, string>()
  return {
    promote(node: HTMLElement): void {
      const style = node.style
      if (!style || promoted.has(node)) return
      promoted.set(node, style.willChange)
      style.willChange = 'transform, opacity'
    },
    release(): void {
      for (const [node, value] of promoted) {
        if (!node.style) continue
        if (value) node.style.willChange = value
        else node.style.removeProperty('will-change')
      }
      promoted.clear()
    },
  }
}
