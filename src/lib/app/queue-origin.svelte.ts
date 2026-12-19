import type { BiliFolder } from '../player/bilibili-library.ts'
import { discoveryPlaylists, type DiscoveryPlaylistKey } from './discovery-playlists.ts'

type QueuePlaylistOrigin =
  | { view: 'playlist'; id: number }
  | { view: 'bili'; folder: BiliFolder }
  | { view: 'recommendation'; id: number }

let origin = $state<QueuePlaylistOrigin | null>(null)

export const queueOrigin = {
  get canReturn(): boolean { return origin !== null },
  rememberCurrent(view: string, selectedId: number | null, biliFolder: { folder: BiliFolder } | null): void {
    if (view === 'playlist' && typeof selectedId === 'number' && selectedId > 0) {
      if (biliFolder && biliFolder.folder.id === selectedId) origin = { view: 'bili', folder: biliFolder.folder }
      else origin = { view: 'playlist', id: selectedId }
    } else if (view === 'recommendation' && typeof selectedId === 'number') {
      origin = { view: 'recommendation', id: selectedId }
    }
  },
  rememberPlaylist(id: number | string | null | undefined): void {
    const numeric = Number(id)
    if (Number.isFinite(numeric) && numeric > 0) origin = { view: 'playlist', id: numeric }
  },
  rememberRecommendation(key: DiscoveryPlaylistKey): void {
    const entry = discoveryPlaylists.find(item => item.key === key)
    if (entry) origin = { view: 'recommendation', id: entry.routeId }
  },
  resolve(actions: {
    playlist: (id: number) => void
    bili: (folder: BiliFolder) => void
    recommendation: (key: DiscoveryPlaylistKey) => void
  }): boolean {
    const target = origin
    if (!target) return false
    if (target.view === 'bili') { actions.bili(target.folder); return true }
    if (target.view === 'recommendation') {
      const entry = discoveryPlaylists.find(item => item.routeId === target.id)
      if (!entry) return false
      actions.recommendation(entry.key)
      return true
    }
    actions.playlist(target.id)
    return true
  },
}
