/** Playback route policy: a dedicated source must never be recovered through the
 * default online resolver or invalidate a different provider's cached URL. */
export type PlaybackRoute = 'online' | 'bilibili' | 'lx' | 'lx-original' | 'cross-source' | 'manual' | 'local' | 'webdav'
export function playbackRoute(level: string): PlaybackRoute {
  if (level === 'local' || level === 'webdav' || level === 'bilibili') return level
  if (level.startsWith('lx-original:')) return 'lx-original'
  if (level.startsWith('lx:')) return 'lx'
  if (level.startsWith('cross:')) return 'cross-source'
  if (level.startsWith('manual:')) return 'manual'
  return 'online'
}
export function sourceRecoveryPolicy(level: string): { onlineFallback: boolean; message: string } {
  switch (playbackRoute(level)) {
    case 'online': return { onlineFallback: true, message: '' }
    case 'bilibili': return { onlineFallback: false, message: 'B 站音频无法播放，请重试' }
    case 'local': return { onlineFallback: false, message: '本地音频播放失败，请检查文件' }
    case 'webdav': return { onlineFallback: false, message: 'WebDAV 音频播放失败，请检查连接' }
    case 'lx-original': return { onlineFallback: false, message: '网易云返回的播放地址无法播放' }
    default: return { onlineFallback: false, message: '音源返回的播放地址无法播放' }
  }
}
