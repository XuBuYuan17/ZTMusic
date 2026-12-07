/** Ephemeral per-endpoint circuit breaker; no track IDs, logs or persistent storage. */
export const SOURCE_FAILURE_LIMIT = 3
export const SOURCE_COOLDOWN_MS = 30_000
const MAX_SOURCES = 64
export type SourceOutcome = 'reachable' | 'failure' | 'cancelled'
interface HealthEntry { failures: number; until: number; probe: boolean }

export function createSourceHealth(now = () => performance.now()) {
  const entries = new Map<string, HealthEntry>()
  function begin(key: string, manual = false): ((outcome: SourceOutcome) => void) | null {
    let entry = entries.get(key)
    if (!entry) {
      entry = { failures: 0, until: 0, probe: false }
      if (entries.size >= MAX_SOURCES) entries.delete(entries.keys().next().value!)
      entries.set(key, entry)
    }
    if (!manual && (entry.until > now() || entry.probe)) return null
    const probing = !manual && entry.failures >= SOURCE_FAILURE_LIMIT
    if (probing) entry.probe = true
    const current = entry
    let finished = false
    return outcome => {
      if (finished) return
      finished = true
      if (entries.get(key) !== current) return
      if (probing) current.probe = false
      if (outcome === 'cancelled') return
      if (outcome === 'reachable') {
        entries.delete(key)
        return
      }
      current.failures = Math.min(SOURCE_FAILURE_LIMIT, current.failures + 1)
      if (current.failures >= SOURCE_FAILURE_LIMIT) current.until = now() + SOURCE_COOLDOWN_MS
    }
  }
  return { begin }
}
export const sourceHealth = createSourceHealth()
