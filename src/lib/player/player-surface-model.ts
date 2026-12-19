import type { CompactTrack, CompactAlbum } from './queue.ts'
import type { SongId } from '../types/music.ts'

export function surfaceTrackInfo(track: CompactTrack | null | undefined) {
  const artists = track?.ar || []
  return {
    artists,
    album: track?.al || (track as (CompactTrack & { album?: CompactAlbum }) | null)?.album || null,
    firstArtist: artists.find(artist => artist?.id),
  }
}

/** NetEase playlist mutations must never receive Bilibili/local/WebDAV ids. */
export function canEditOnlinePlaylist(track: CompactTrack | null | undefined, id: SongId | null | undefined): boolean {
  return Boolean(track && (!track.source || track.source === 'online') && /^[1-9]\d*$/.test(String(id)))
}

export type SurfaceMenuItem = {
  label: string
  icon: string
  action?: () => void
  disabled?: boolean
  keepOpen?: boolean
  checked?: boolean
  group?: string
}
type MenuAction = 'like' | 'dislike' | 'queue' | 'share' | 'add' | 'remove' | 'album' | 'artist' | 'quality' | 'translation' | 'comments' | 'songs' | 'playlists' | 'appearance'
type MenuOptions = {
  layout: 'desktop' | 'mobile'
  nested: boolean
  hasTrack: boolean
  liked: boolean
  likeBusy: boolean
  biliFavorite?: boolean
  disliked?: boolean
  shareBusy: boolean
  canEditPlaylist: boolean
  hasAlbum: boolean
  hasArtist: boolean
  hasTranslation: boolean
  showTranslation: boolean
  actions: Partial<Record<MenuAction, () => void>>
}

/** One catalog; ordering, icon variants and panel presentation are layout policies. */
export function buildSurfaceMenu(o: MenuOptions): SurfaceMenuItem[] {
  const mobile = o.layout === 'mobile'
  const item = (key: MenuAction, label: string, icon: string, extra: Partial<SurfaceMenuItem> = {}): SurfaceMenuItem =>
    ({ label, icon, action: o.actions[key], ...extra })
  const context = { disabled: !o.hasTrack, keepOpen: mobile && o.nested }
  const entries: Record<MenuAction, SurfaceMenuItem> = {
    like: item('like', o.biliFavorite ? '管理 B 站收藏' : o.liked ? '取消收藏' : '收藏', o.biliFavorite ? (o.liked ? 'star' : 'star-outline') : o.liked ? 'heart-filled' : 'heart', { disabled: !o.hasTrack || o.likeBusy, group: mobile ? '播放与收藏' : undefined }),
    dislike: item('dislike', o.disliked ? '撤销不喜欢' : '不喜欢（仅本机推荐）', 'heart-off', { disabled: !o.hasTrack }),
    queue: item('queue', '播放队列', mobile ? 'queue-music' : 'list', { disabled: !o.hasTrack }),
    share: item('share', '分享', 'share', { disabled: !o.hasTrack || o.shareBusy, keepOpen: !mobile }),
    add: item('add', '添加到歌单', 'add', { disabled: !o.canEditPlaylist, keepOpen: true }),
    remove: item('remove', '从歌单移除', 'trash', { disabled: !o.canEditPlaylist, keepOpen: true }),
    album: item('album', '专辑', mobile ? 'disc' : 'music', { disabled: !o.hasAlbum, group: mobile ? '歌曲内容' : undefined }),
    artist: item('artist', '歌手', 'user', { disabled: !o.hasArtist }),
    quality: item('quality', '音源与词源', mobile ? 'audio-quality' : 'settings', { disabled: !o.hasTrack, keepOpen: !mobile || o.nested, group: mobile ? '播放与外观' : undefined }),
    translation: item('translation', '显示译文', 'lyrics', { keepOpen: true, checked: o.showTranslation }),
    comments: item('comments', '热评', 'messages', context),
    songs: item('songs', '相似歌曲', 'music', context),
    playlists: item('playlists', '相似歌单', mobile ? 'library-music' : 'list', context),
    appearance: item('appearance', '切换应用外观', 'moon'),
  }
  const order: MenuAction[] = mobile
    ? ['like', 'dislike', 'add', 'remove', 'queue', 'share', 'album', 'artist', 'comments', 'songs', 'playlists', 'quality', 'translation', 'appearance']
    : ['like', 'dislike', 'queue', 'share', 'add', 'remove', 'album', 'artist', 'quality', 'translation', 'comments', 'songs', 'playlists']
  const biliHidden: MenuAction[] = ['add', 'remove', 'album', 'artist', 'comments', 'playlists']
  return order.filter(key => (key !== 'translation' || o.hasTranslation) && (!o.biliFavorite || !biliHidden.includes(key)) && !!o.actions[key]).map(key => entries[key])
}
