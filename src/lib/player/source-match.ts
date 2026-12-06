export interface MatchTrack {
  title: string
  artists: string[]
  durationMs?: number
}

export interface MatchCandidate extends MatchTrack {
  id: string
  trusted?: boolean
}

export type MatchDecision = 'automatic' | 'candidate' | 'confirm' | 'reject'

const versions = [
  ['cover', /翻唱|cover/i], ['instrumental', /伴奏|纯音乐|instrumental/i],
  ['live', /现场|演唱会|live/i], ['remix', /混音|remix/i], ['speed', /加速|sped\s*up/i],
] as const

function normalize(value: string): string {
  return value.normalize('NFKC').toLocaleLowerCase().replace(/[\p{P}\p{S}\s]+/gu, '')
}

function version(value: string): string[] {
  return versions.filter(([, pattern]) => pattern.test(value)).map(([name]) => name)
}

function similarity(a: string, b: string): number {
  const left = Array.from(normalize(a)), right = Array.from(normalize(b))
  if (!left.length || !right.length) return 0
  if (left.join('') === right.join('')) return 1
  const previous = Array.from({ length: right.length + 1 }, (_, i) => i)
  for (let i = 1; i <= left.length; i++) {
    let diagonal = previous[0]!
    previous[0] = i
    for (let j = 1; j <= right.length; j++) {
      const old = previous[j]!
      previous[j] = Math.min(old + 1, previous[j - 1]! + 1, diagonal + Number(left[i - 1] !== right[j - 1]))
      diagonal = old
    }
  }
  return 1 - previous[right.length]! / Math.max(left.length, right.length)
}

export function scoreSourceMatch(track: MatchTrack, candidate: MatchCandidate): { score: number; decision: MatchDecision } {
  const title = similarity(track.title, candidate.title)
  const artist = track.artists.length && candidate.artists.length
    ? track.artists.reduce((sum, name) => sum + Math.max(...candidate.artists.map(other => similarity(name, other))), 0) / track.artists.length : 0
  const bothDurations = Number.isFinite(track.durationMs) && Number.isFinite(candidate.durationMs) && (track.durationMs ?? 0) > 0 && (candidate.durationMs ?? 0) > 0
  const duration = bothDurations ? Math.max(0, 1 - Math.abs(track.durationMs! - candidate.durationMs!) / 30000) : 0
  const sameVersion = version(track.title).join(',') === version(candidate.title).join(',')
  const score = Math.round(35 * title + 30 * artist + 15 * duration + 15 * Number(sameVersion) + 5 * Number(candidate.trusted === true))
  // ponytail: lexical similarity cannot prove performer identity; require exact artists and duration for automatic selection until validated metadata is available.
  const exactArtists = track.artists.length === candidate.artists.length && track.artists.length > 0 &&
    track.artists.every(name => candidate.artists.some(other => normalize(name) === normalize(other)))
  const auto = candidate.trusted === true && score >= 90 && sameVersion && exactArtists && bothDurations && duration >= 0.9 && normalize(track.title) === normalize(candidate.title)
  return { score, decision: auto ? 'automatic' : score >= 75 ? 'candidate' : score >= 60 ? 'confirm' : 'reject' }
}

export function rankSourceMatches(track: MatchTrack, candidates: MatchCandidate[]) {
  return candidates.map(candidate => ({ candidate, ...scoreSourceMatch(track, candidate) })).sort((a, b) => b.score - a.score)
}
