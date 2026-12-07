import { ncm } from '../api/client.ts'
import { biliCall, biliPreviewAvailable } from './bilibili-transport.ts'
import { searchBilibili } from './bilibili-search.ts'
import { biliTrack } from './bilibili-track.ts'
import { compactTrack, type CompactTrack, type CompactTrackInput } from './queue.ts'
import { rankSourceMatches, type MatchDecision } from './source-match.ts'
import { getOriginalPlayableUrls, type AuthHooks, type PlayableUrlsResult } from './url-resolver.ts'
import { isCrossSourceFor, trackSourceKey, readTrackSourceBinding, type CrossSourceChoice } from './track-source-binding.ts'

export interface CrossCandidate {
  choice: CrossSourceChoice; title: string; artist: string; durationMs: number; score: number; decision: MatchDecision
}
export { biliPreviewAvailable }
export async function searchCrossSources(track: CompactTrack, keyword: string): Promise<CrossCandidate[]> {
  const key = trackSourceKey(track)
  const text = keyword.trim().slice(0, 100)
  if (!key || !text) return []
  const target = key.startsWith('netease:') ? 'bilibili' : 'netease'
  let raw: CompactTrackInput[]
  if (target === 'bilibili') {
    raw = (await searchBilibili(text)).slice(0, 30).map(biliTrack).filter((item): item is CompactTrackInput => !!item)
  } else {
    const response = await ncm.cloudsearch(text, 30, 0) as { result?: { songs?: CompactTrackInput[] } }
    raw = Array.isArray(response.result?.songs) ? response.result.songs.slice(0, 30) : []
  }
  const seen = new Set<string>()
  const candidates = raw.flatMap(item => {
    const compacted = compactTrack(item)
    const choice = target + ':' + String(compacted?.id)
    if (!compacted || !isCrossSourceFor(track, choice) || seen.has(choice)) return []
    seen.add(choice)
    return [{ id: choice, title: compacted.name.slice(0, 180), artists: compacted.ar.map(a => a.name).slice(0, 8), durationMs: compacted.dt, trusted: false }]
  })
  return rankSourceMatches({ title: track.name, artists: track.ar.map(a => a.name), durationMs: track.dt }, candidates)
    .slice(0, 12).map(({ candidate, score, decision }) => ({
      choice: candidate.id as CrossSourceChoice, title: candidate.title, artist: candidate.artists.join(' / '), durationMs: candidate.durationMs ?? 0, score, decision,
    }))
}

export async function resolveCrossSource(track: CompactTrack, choice: string, level: string, auth: AuthHooks | undefined, signal: AbortSignal): Promise<PlayableUrlsResult | null> {
  if (!isCrossSourceFor(track, choice)) return null
  const target = choice.split(':')[1]!
  if (choice.startsWith('netease:')) {
    const result = await getOriginalPlayableUrls(target, level, auth, signal)
    signal.throwIfAborted()
    return result?.urls.length && !result.isTrial ? { ...result, firstUrlLevel: 'cross:' + choice } : null
  }
  const result = await biliCall<{ url: string }>('bili_resolve', { bvid: target })
  signal.throwIfAborted()
  const url = new URL(result.url, window.location.origin)
  const viaPreview = url.origin === window.location.origin && url.pathname.startsWith('/__bili_preview/stream/')
  const viaDesktop = url.pathname.startsWith('/audio/') && (url.protocol === 'biliaudio:' || url.hostname === 'biliaudio.localhost')
  if (!viaPreview && !viaDesktop) throw new Error('B 站播放地址无效')
  return { urls: [url.href], firstUrlLevel: 'cross:' + choice, isTrial: false }
}

/** A saved match is an explicit user preference, not an automatic search result. */
export async function resolveBoundSource(track: CompactTrack | null, auth: AuthHooks | undefined, signal: AbortSignal): Promise<PlayableUrlsResult | null> {
  const binding = readTrackSourceBinding(track)
  if (!track || !binding) return null
  try { return await resolveCrossSource(track, binding.choice, binding.quality, auth, signal) }
  catch { signal.throwIfAborted(); return null }
}
