/** Queue preparation can outlive a user's original play intent. */
export function createNativeQueueGate() {
  let revision = 0
  let pending: { version: number; wantsPlay: boolean; dispatched: boolean } | null = null
  return {
    begin(start: boolean): number {
      const version = ++revision
      pending = start ? { version, wantsPlay: true, dispatched: false } : null
      return version
    },
    isCurrent(version: number): boolean { return version === revision },
    setIntent(value: boolean): boolean {
      if (!pending) return false
      pending.wantsPlay = value
      return !pending.dispatched
    },
    dispatch(version: number): boolean | undefined {
      if (pending?.version !== version || revision !== version) return undefined
      pending.dispatched = true
      return pending.wantsPlay
    },
    finish(version: number): void { if (pending?.version === version) pending = null },
    invalidate(): void { revision++; pending = null },
  }
}
