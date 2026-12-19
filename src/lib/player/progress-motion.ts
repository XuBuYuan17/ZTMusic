/** Pure helpers shared by progress UI: local rAF interpolation keeps 60/120/144/240Hz smooth without per-frame Svelte state. */
export function progressPercent(timeSeconds: number, durationSeconds: number): number {
  if (!Number.isFinite(timeSeconds) || !Number.isFinite(durationSeconds) || durationSeconds <= 0) return 0
  return Math.max(0, Math.min(100, timeSeconds / durationSeconds * 100))
}

export function interpolatePlaybackTime(
  anchorSeconds: number,
  elapsedMs: number,
  playing: boolean,
  durationSeconds: number,
): number {
  const anchor = Number.isFinite(anchorSeconds) ? Math.max(0, anchorSeconds) : 0
  const duration = Number.isFinite(durationSeconds) && durationSeconds > 0 ? durationSeconds : 0
  if (!playing) return duration ? Math.min(anchor, duration) : anchor
  const elapsed = Number.isFinite(elapsedMs) ? Math.max(0, elapsedMs) / 1000 : 0
  const next = anchor + elapsed
  return duration ? Math.min(next, duration) : next
}
