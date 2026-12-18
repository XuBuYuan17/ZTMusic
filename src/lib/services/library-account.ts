import { formatPlayCount } from '../format.ts'

export interface LibraryAccountSource {
  stats: { follow: number | null; fans: number | null }
  profile: {
    nickname: string
    avatarUrl: string
    identityLabel: string
    signature: string
    level: number | null
    listenSongs: number | null
  }
  likedPlaylist: { id?: unknown; trackCount?: number | null } | null
  createdPlaylists: readonly unknown[]
  savedPlaylists: readonly unknown[]
}

export interface LibraryAccountSummary {
  userId: string
  profile: LibraryAccountSource['profile']
  follow: string
  fans: string
  stats: { label: string; value: string; icon?: string }[]
  bilibiliConnected: boolean | null
}

export interface LibraryAccountExtras {
  cloudCount?: number | null
  biliPlaylistCount?: number
}

function displayCount(value: number | null | undefined): string {
  return value == null ? '—' : formatPlayCount(value) || '0'
}

export function summarizeLibraryAccount(
  userId: string,
  library: LibraryAccountSource | null,
  fallback: { nickname?: string; avatarUrl?: string },
  extras: LibraryAccountExtras = {},
): LibraryAccountSummary {
  const profile = library?.profile
  const liked = library?.likedPlaylist
  const playlistCount = library
    ? library.createdPlaylists.length + library.savedPlaylists.filter(item => {
      const playlist = item as { id?: unknown } | null
      return !liked || playlist?.id !== liked.id
    }).length
    : null
  const crossSourcePlaylists = playlistCount == null
    ? null
    : playlistCount + Math.max(0, extras.biliPlaylistCount ?? 0)

  return {
    userId,
    profile: {
      nickname: profile?.nickname || fallback.nickname || '我的资料库',
      avatarUrl: profile?.avatarUrl || fallback.avatarUrl || '',
      identityLabel: profile?.identityLabel ?? '',
      signature: profile?.signature ?? '',
      level: profile?.level ?? null,
      listenSongs: profile?.listenSongs ?? null,
    },
    follow: displayCount(library?.stats.follow),
    fans: displayCount(library?.stats.fans),
    stats: [
      { label: '累计听歌', value: displayCount(profile?.listenSongs), icon: 'music' },
      { label: '云盘曲目', value: displayCount(extras.cloudCount), icon: 'cloud' },
      { label: '跨源歌单', value: displayCount(crossSourcePlaylists), icon: 'folder' },
    ],
    bilibiliConnected: null,
  }
}
