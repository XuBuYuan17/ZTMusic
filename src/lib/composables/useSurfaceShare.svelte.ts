import { player } from '../stores/player.svelte.ts'
import { shareSong } from '../share/song-share.ts'
import { surfaceTrackInfo } from '../player/player-surface-model.ts'

export function useSurfaceShare(onMessage: (text: string) => void) {
  let busy = $state(false)
  async function share(poster: boolean, beforeShare?: () => void): Promise<void> {
    if (!player.id || busy) return
    busy = true
    try {
      beforeShare?.()
      const input = {
        id: player.id, title: player.title || '哲听歌曲', artist: player.artist || '',
        album: surfaceTrackInfo(player.currentTrack).album?.name || '', cover: player.cover || '',
      }
      if (poster) {
        const result = await shareSong(input)
        onMessage(result === 'clipboard' ? '链接已复制' : '已打开分享')
        return
      }
      const url = 'https://music.163.com/song?id=' + encodeURIComponent(String(input.id))
      if (typeof navigator.share === 'function') {
        await navigator.share({ title: input.title, text: [input.title, input.artist].filter(Boolean).join(' - '), url })
        onMessage('已打开分享')
      } else {
        if (!navigator.clipboard?.writeText) throw new Error('Clipboard unavailable')
        await navigator.clipboard.writeText(url)
        onMessage('链接已复制')
      }
    } catch (error) {
      if ((error as { name?: string } | null | undefined)?.name !== 'AbortError') onMessage('分享失败')
    } finally { busy = false }
  }
  return { get busy() { return busy }, share }
}
