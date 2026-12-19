/**
 * useLyrics — shared lyrics state & fetching
 *
 * 歌词来源与播放音源解耦：解析交给服务层（services/lyrics/resolver.ts），
 * 这里只管「当前曲目的歌词状态 + 时间轴偏移 + 切歌隔离」，
 * 移动端（AppleMusicPlayer）与 PC（PCPlayer / PlayerLyrics）共用。
 */
import { untrack } from 'svelte'
import { findActiveLyricIndex } from '../utils/lyrics.ts'
import type { DisplayLyricLine, LyricCandidate, LyricSourceId, LyricTrack } from '../services/lyrics/lyrics-types.ts'
import { LYRIC_SOURCE_LABELS } from '../services/lyrics/lyrics-types.ts'
import { resolveLyrics, getLyricOffset, setLyricOffset, adoptLyrics, resetLyrics, importLyricsFile, lyricTrackKey } from '../services/lyrics/resolver.ts'
import { player } from '../stores/player.svelte.ts'
import { debugLog } from '../utils/error.ts'

/** 偏移直接烘进时间轴：高亮、点击跳转、逐字动画都不用各自再算一遍 */
function applyOffset(lines: DisplayLyricLine[], offset: number): DisplayLyricLine[] {
  if (!offset) return lines
  return lines.map(line => ({
    ...line,
    time: Number(line.time) + offset,
    ...(line.words?.length ? { words: line.words.map(word => ({ ...word, time: word.time + offset })) } : {}),
  }))
}

function currentTrack(): LyricTrack | null {
  const track = player.currentTrack
  const id = player.id
  if (!id) return null
  return {
    source: String(track?.source ?? 'online'),
    id,
    title: player.title || String(track?.name ?? ''),
    artist: player.artist,
    durationMs: Number(track?.dt) || player.duration * 1000,
  }
}

export function useLyrics(options: { enabled?: () => boolean } = {}) {
  let rawLyrics = $state<DisplayLyricLine[]>([])
  let source = $state<LyricSourceId | null>(null)
  let manual = $state(false)
  let instrumental = $state(false)
  let loading = $state(false)
  let offset = $state(0)
  let requestId = 0
  let controller: AbortController | null = null
  let applyingChange = false

  const lyrics = $derived(applyOffset(rawLyrics, offset))
  const sourceLabel = $derived(source ? LYRIC_SOURCE_LABELS[source] : '')
  const track = $derived(currentTrack())
  const trackKey = $derived(`${player.currentTrack?.source ?? ''}:${player.id ?? ''}`)

  const timestamps = $derived(lyrics.map(line => Number(line.time)))
  const highlightIndex = $derived(findActiveLyricIndex(timestamps, player.currentTime))

  async function loadOffset(target: LyricTrack | null, reqId: number): Promise<void> {
    const value = target ? await getLyricOffset(target) : 0
    if (reqId === requestId) offset = value
  }

  async function refresh(options: { force?: boolean; preserve?: boolean } = {}): Promise<void> {
    controller?.abort()
    controller = new AbortController()
    const signal = controller.signal
    const reqId = ++requestId
    const target = currentTrack()
    if (!options.preserve) {
      rawLyrics = []
      source = null
      manual = false
      instrumental = false
    }
    if (!target) {
      rawLyrics = []
      source = null
      manual = false
      instrumental = false
      loading = false
      offset = 0
      return
    }

    if (!options.preserve) loading = true
    if (!options.preserve) offset = 0
    void loadOffset(target, reqId)

    try {
      const result = await resolveLyrics(target, { force: options.force, signal })
      if (reqId !== requestId || player.id !== target.id || currentTrack()?.source !== target.source) return
      rawLyrics = result.lines
      source = result.source
      manual = result.manual
      instrumental = result.instrumental
    } catch (error) {
      if ((error as { name?: string } | null)?.name === 'AbortError') return
      debugLog('useLyrics', 'fetch-error', { id: String(target.id), error: error instanceof Error ? error.message : String(error) })
    } finally {
      if (reqId === requestId) loading = false
    }
  }

  function applyResult(lines: DisplayLyricLine[], nextSource: LyricSourceId | null, isManual: boolean): void {
    rawLyrics = lines
    source = nextSource
    manual = isManual
    instrumental = false
    loading = false
  }

  async function setOffset(seconds: number): Promise<void> {
    const target = currentTrack()
    if (!target) return
    const value = Math.max(-30, Math.min(30, Math.round(seconds * 10) / 10))
    offset = value
    applyingChange = true
    try { await setLyricOffset(target, value) } finally { applyingChange = false }
  }

  async function adopt(candidate: LyricCandidate): Promise<void> {
    const target = currentTrack()
    if (!target) throw new Error('当前没有播放中的歌曲')
    const version = requestId
    applyingChange = true
    try {
      const result = await adoptLyrics(target, candidate)
      if (version !== requestId || currentTrack()?.id !== target.id || currentTrack()?.source !== target.source) throw new Error('曲目已切换')
      controller?.abort()
      requestId++
      applyResult(result.lines, result.source, true)
    } finally { applyingChange = false }
  }

  async function importText(text: string): Promise<void> {
    const target = currentTrack()
    if (!target) throw new Error('当前没有播放中的歌曲')
    const version = requestId
    applyingChange = true
    try {
      const result = await importLyricsFile(target, text)
      if (version !== requestId || currentTrack()?.id !== target.id || currentTrack()?.source !== target.source) throw new Error('曲目已切换')
      controller?.abort()
      requestId++
      applyResult(result.lines, result.source, true)
    } finally { applyingChange = false }
  }

  async function reset(): Promise<void> {
    const target = currentTrack()
    if (!target) return
    applyingChange = true
    try {
      await resetLyrics(target)
      if (currentTrack()?.id === target.id && currentTrack()?.source === target.source) await refresh({ force: true })
    } finally { applyingChange = false }
  }

  function clear(): void {
    controller?.abort()
    requestId++
    rawLyrics = []
    source = null
    manual = false
    instrumental = false
    loading = false
    offset = 0
  }

  // 切歌自动刷新；同一首歌的其它字段变化（标题回填）不重复请求
  $effect(() => {
    void trackKey
    if (options.enabled && !options.enabled()) return
    untrack(() => { void refresh() })
    return () => { controller?.abort(); requestId++ }
  })

  // 歌词页手动换源/偏移后，小播放条等其它歌词实例要同步刷新
  $effect(() => {
    if (typeof window === 'undefined') return
    const onChange = (event: Event) => {
      if (applyingChange) return
      const target = currentTrack()
      if (!target || (event as CustomEvent<string>).detail !== lyricTrackKey(target)) return
      if (options.enabled && !options.enabled()) return
      void refresh({ preserve: true })
    }
    window.addEventListener('ztmusic:lyrics-changed', onChange)
    return () => window.removeEventListener('ztmusic:lyrics-changed', onChange)
  })

  return {
    get lyrics() { return lyrics },
    get loading() { return loading },
    get highlightIndex() { return highlightIndex },
    get source() { return source },
    get sourceLabel() { return sourceLabel },
    get manual() { return manual },
    get instrumental() { return instrumental },
    get offset() { return offset },
    get track() { return track },
    refresh,
    clear,
    setOffset,
    adopt,
    importText,
    reset,
  }
}
