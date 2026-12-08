import { player } from './player.svelte.ts'
import type { CompactTrack } from '../player/queue.ts'
import { toast } from './toast.svelte.ts'
type Removal = { track: CompactTrack; index: number }
let undo = $state<(Removal & { revision: number }) | null>(null)
let confirmRevision = $state<number | null>(null)
let timer: ReturnType<typeof setTimeout> | null = null
function clearUndo() { if (timer) clearTimeout(timer); timer = null; undo = null }
export const queueEdits = {
  capture(index: number): Removal | null {
    const track = player.queue[index]
    return track ? { track: { ...track, ar: [...track.ar], al: { ...track.al } }, index } : null
  },
  remember(removal: Removal | null) {
    clearUndo(); confirmRevision = null
    if (!removal) return
    undo = { ...removal, revision: player.queueRevision }
    timer = setTimeout(clearUndo, 6000)
  },
  get canUndo() { return !!undo && undo.revision === player.queueRevision },
  undo() {
    const item = undo
    clearUndo()
    if (!item || item.revision !== player.queueRevision) { toast.info('队列已经改变，无法撤销'); return }
    const at = Math.min(item.index, player.queue.length)
    const index = player.queueIndex < 0 ? 0 : player.queueIndex + (at <= player.queueIndex ? 1 : 0)
    // Restore only the removed row; do not restart or jump away from the current song.
    player.replaceQueue([...player.queue.slice(0, at), item.track, ...player.queue.slice(at)], index)
    toast.success('已恢复歌曲')
  },
  get confirming() { return confirmRevision !== null && confirmRevision === player.queueRevision },
  askClear() { if (player.queue.length) confirmRevision = player.queueRevision },
  cancelClear() { confirmRevision = null },
  confirmClear() {
    if (confirmRevision !== player.queueRevision) { confirmRevision = null; return }
    confirmRevision = null; clearUndo(); player.clearQueue()
  },
}
