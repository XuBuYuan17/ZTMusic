/** Run after two frames so conditional DOM and its layout can settle.
 * Cleanup invalidates even a callback already dispatched by the host. */
export function afterLayout(run: () => void, host = {
  request: (callback: FrameRequestCallback) => requestAnimationFrame(callback),
  cancel: (id: number) => cancelAnimationFrame(id),
}): () => void {
  let active = true
  let frame = host.request(() => {
    if (!active) return
    frame = host.request(() => {
      if (!active) return
      active = false
      run()
    })
  })
  return () => {
    if (!active) return
    active = false
    host.cancel(frame)
  }
}
