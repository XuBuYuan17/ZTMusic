export const LONG_AUDIO_MS = 15 * 60 * 1000

export function isLongAudio(ms: number | undefined): boolean {
  return Number(ms || 0) > LONG_AUDIO_MS
}

export function formatSearchDuration(ms: number | undefined): string {
  const total = Math.floor(Number(ms || 0) / 1000)
  if (!Number.isFinite(total) || total <= 0) return '—'
  const hours = Math.floor(total / 3600)
  const minutes = Math.floor((total % 3600) / 60)
  const seconds = total % 60
  const pad = (value: number) => String(value).padStart(2, '0')
  return hours > 0 ? `${hours}:${pad(minutes)}:${pad(seconds)}` : `${minutes}:${pad(seconds)}`
}
