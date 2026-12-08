import { auth } from './auth.svelte.ts'
import { toast } from './toast.svelte.js'
import { player } from './player.svelte.ts'
import { createRecommendationQueue } from '../player/recommendation-queue.ts'
import type { CompactTrack, CompactTrackInput } from '../player/queue.ts'
import type { SongId } from '../types/music.ts'
import { getStorageJson, setStorage } from '../utils/storage.ts'
import { excludedRecommendations, normalizeExclusions } from '../player/recommendation-exclusions.ts'

export type DiscoveryMode = 'heart' | 'roaming'
let kind = $state<DiscoveryMode | null>(null)
let busy = $state(false)
let error = $state('')
const account = () => auth.isLoggedIn && auth.cookieOk ? auth.user : null
let preferenceRevision = $state(0)
const storageKey = () => account()?.userId ? 'recommendation_exclusions:' + String(account()?.userId) : null
function exclusions(): Set<string> {
  void preferenceRevision
  const key = storageKey()
  return new Set(key ? normalizeExclusions(getStorageJson<unknown>(key, [])) : [])
}
const continuation = createRecommendationQueue({
  snapshot: () => ({ account: account(), revision: player.queueRevision, queue: player.queue, index: player.queueIndex, id: player.id, mode: player.mode }),
  replace: (queue, index) => player.replaceQueue(queue, index),
  excluded: id => exclusions().has(String(id)),
  state(active, loading, message) { if (!active) kind = null; busy = loading; error = message; if (message) toast.error(message) },
})
export const discoveryPlayback = {
  get kind() { return kind },
  get busy() { return busy },
  get error() { return error },
  get canDislike() { return !!kind && !!player.id && !!storageKey() },
  get disliked() { return exclusions().has(String(player.id)) },
  async toggleDislike() {
    const key = storageKey(), id = player.id, owner = account()
    if (!key || !id || !kind || !owner) return
    const set = exclusions(), value = String(id)
    if (set.delete(value)) {
      setStorage(key, [...set]); preferenceRevision++
      toast.info('已撤销不喜欢')
      return
    }
    set.add(value); setStorage(key, [...set].slice(-500)); preferenceRevision++
    toast.info('已标记不喜欢（仅本机推荐）')
    if (player.queueIndex + 1 < player.queue.length) { player.next(); return }
    player.pause()
    await continuation.update()
    if (account() === owner && kind && player.id === id && player.queueIndex + 1 < player.queue.length) player.next()
  },
  play(mode: DiscoveryMode, tracks: CompactTrackInput[], index: number, next: (id: SongId) => Promise<CompactTrack[]>): void {
    if (!account() || !tracks.length) return
    continuation.stop()
    const excluded = exclusions()
    const selected = tracks[index]
    const allowed = excludedRecommendations(tracks, excluded)
    if (!allowed.length) { toast.info('没有符合本机推荐偏好的歌曲'); return }
    player.setMode('list')
    player.playQueue(allowed, Math.max(0, allowed.indexOf(selected!)))
    continuation.start(async id => excludedRecommendations(await next(id), exclusions()))
    kind = mode
  },
  update(): void { void continuation.update() },
}
