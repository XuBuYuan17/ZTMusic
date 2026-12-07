/** Request ownership and play intent are separate: pausing invalidates a play promise,
 * but does not cancel preparation of the current track. Never retain a media URL here. */
export function createPlaybackSession() {
  let revision = 0
  let controller = new AbortController()
  let wantsPlay = false
  let playRevision = 0
  function setIntent(value: boolean): void {
    if (wantsPlay !== value) { wantsPlay = value; playRevision++ }
  }
  function begin(): { requestId: number; signal: AbortSignal } {
    const previous = controller
    controller = new AbortController()
    const requestId = ++revision
    playRevision++
    previous.abort()
    return { requestId, signal: controller.signal }
  }
  function cancel(): void {
    revision++
    setIntent(false)
    playRevision++
    controller.abort()
  }
  async function play(engine: { src: string; play(): Promise<void> }, requestId: number): Promise<boolean> {
    if (requestId !== revision || controller.signal.aborted || !wantsPlay) return false
    const source = engine.src
    const attempt = ++playRevision
    const current = () => requestId === revision && attempt === playRevision && wantsPlay && !controller.signal.aborted && source === engine.src
    try { await engine.play() } catch (error) {
      if (!current()) return false
      throw error
    }
    return current()
  }
  return {
    get revision() { return revision },
    get signal() { return controller.signal },
    get wantsPlay() { return wantsPlay },
    setIntent, begin, cancel, play,
  }
}
