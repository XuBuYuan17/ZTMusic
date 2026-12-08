import { isTauriRuntime, runtimePlatform } from '../utils/runtime.ts'
import { player } from '../stores/player.svelte.ts'
import { resolveLyrics, getLyricOffset } from '../services/lyrics/resolver.ts'
import type { DisplayLyricLine, LyricTrack } from '../services/lyrics/lyrics-types.ts'

// Read only known playback order. Never mutate shuffle state or predict an ungenerated shuffle round.
function upcoming(): string[] {
  const queue = player.queue
  const index = player.queueIndex
  if (index < 0 || index >= queue.length || String(queue[index]?.id) !== String(player.id)) return []
  let indices: number[]
  if (player.mode === 'repeat') indices = [index]
  else if (player.mode === 'shuffle') {
    const { order, position } = player.shuffleState
    indices = order.length === queue.length && order[position] === index ? order.slice(position + 1, position + 4) : []
  } else indices = Array.from({ length: Math.min(3, queue.length - 1) }, (_, i) => (index + i + 1) % queue.length)
  return indices.flatMap(i => {
    const track = queue[i]
    return track ? [[track.name, track.ar.map(a => a.name).filter(Boolean).join(' / ')].filter(Boolean).join(' · ')] : []
  })
}

export function installNagiBridge(): () => void {
  if (!isTauriRuntime() || !/Win/i.test(runtimePlatform()) || /Android|iPhone|iPad/i.test(runtimePlatform())) return () => {}
  let stopped = false
  let timer: ReturnType<typeof setTimeout> | undefined
  let enabled = false
  let checkedAt = 0
  let lastSentAt = 0
  let lastPayload = ''
  let key = ''
  let lines: DisplayLyricLine[] = []
  let offset = 0
  let loadedAt = 0
  let fetching = false
  let controller: AbortController | undefined
  let clear: (() => void) | undefined
  const currentKey = () => JSON.stringify([player.currentTrack?.source ?? 'online', player.id])
  void import('@tauri-apps/api/core').then(({ invoke }) => {
    if (stopped) return
    clear = () => { void invoke('nagi_bridge_publish', { snapshot: null }).catch(() => {}) }
    const refresh = (target: LyricTrack, expected: string) => {
      if (fetching) return
      const request = new AbortController()
      controller = request
      fetching = true
      loadedAt = Date.now()
      void Promise.all([resolveLyrics(target, { signal: request.signal }), getLyricOffset(target)]).then(([result, correction]) => {
        if (!stopped && !request.signal.aborted && expected === currentKey() && key === expected) {
          lines = result.lines
          offset = Number.isFinite(correction) ? correction : 0
        }
      }).catch(() => {}).finally(() => { if (controller === request) fetching = false })
    }
    const run = async () => {
      if (stopped) return
      try {
        const now = Date.now()
        if (now - checkedAt >= 2000) {
          checkedAt = now
          const active = await invoke<boolean>('nagi_bridge_enabled')
          if (stopped) return
          if (!active && enabled) {
            controller?.abort(); fetching = false; key = ''; lines = []; offset = 0; lastPayload = ''
            await invoke('nagi_bridge_publish', { snapshot: null })
          }
          enabled = active
        }
        if (!enabled || stopped) return
        if (!player.id || !player.title) {
          controller?.abort(); fetching = false; key = ''; lines = []; offset = 0
          if (lastPayload) { await invoke('nagi_bridge_publish', { snapshot: null }); lastPayload = '' }
          return
        }
        const nextKey = currentKey()
        if (nextKey !== key) {
          controller?.abort(); fetching = false; key = nextKey; lines = []; offset = 0; loadedAt = 0
        }
        const track: LyricTrack = {
          source: String(player.currentTrack?.source ?? 'online'), id: player.id,
          title: player.title, artist: player.artist,
          durationMs: Number(player.currentTrack?.dt) || player.duration * 1000,
        }
        if (now - loadedAt >= 10000) refresh(track, key)
        let lyric = ''
        if (player.playing) {
          const position = player.currentTime - offset
          for (let i = lines.length - 1; i >= 0; i--) {
            if (position >= Number(lines[i]!.time)) { lyric = lines[i]!.text; break }
          }
        }
        const snapshot = { title: player.title, artist: player.artist, lyric, next: upcoming() }
        const payload = JSON.stringify(snapshot)
        if (payload !== lastPayload || now - lastSentAt >= 5000) {
          if (await invoke<boolean>('nagi_bridge_publish', { snapshot })) {
            lastPayload = payload; lastSentAt = now
          } else { enabled = false; checkedAt = 0 }
        }
      } catch { /* Integration failure must never interrupt music playback. */ }
      finally { if (!stopped) timer = setTimeout(() => { void run() }, enabled ? 350 : 2000) }
    }
    void run()
  }).catch(() => {})
  return () => {
    stopped = true; clearTimeout(timer); controller?.abort(); clear?.()
  }
}
