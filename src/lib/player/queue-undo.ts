/** Preserve the selected occurrence when putting a removed row back. */
export function restoreRemovedRow<T>(queue: readonly T[], currentIndex: number, item: T, originalIndex: number): { queue: T[]; index: number } {
  const at = Math.min(Math.max(0, originalIndex), queue.length)
  const index = currentIndex < 0 ? 0 : currentIndex + (at <= currentIndex ? 1 : 0)
  return { queue: [...queue.slice(0, at), item, ...queue.slice(at)], index }
}
