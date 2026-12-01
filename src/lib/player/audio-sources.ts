import type { Song } from '../types/music.ts'

export interface AudioSourceReference {
  provider: string
  resourceId: string
}

export interface AudioSourceProvider {
  readonly id: string
  readonly name: string
  readonly capabilities: readonly string[]
  resolve(track: Song, reference: AudioSourceReference | undefined, signal: AbortSignal): Promise<{ url: string } | null>
}

export interface SourceFailure { provider: string; reason: 'unavailable' | 'failed' }

export async function resolveAudioSources(
  track: Song,
  providers: readonly AudioSourceProvider[],
  references: readonly AudioSourceReference[],
  signal: AbortSignal,
): Promise<{ provider: string; url: string; failures: SourceFailure[] } | { failures: SourceFailure[] }> {
  const failures: SourceFailure[] = []
  const attempted = new Set<string>()
  for (const provider of providers) {
    signal.throwIfAborted()
    if (attempted.has(provider.id)) continue
    attempted.add(provider.id)
    try {
      const resource = await provider.resolve(track, references.find(reference => reference.provider === provider.id), signal)
      signal.throwIfAborted()
      if (resource?.url) {
        const url = new URL(resource.url)
        if (url.protocol !== 'https:' || url.username || url.password) throw new Error('Invalid media URL')
        return { provider: provider.id, url: url.href, failures }
      }
      failures.push({ provider: provider.id, reason: 'unavailable' })
    } catch {
      signal.throwIfAborted()
      failures.push({ provider: provider.id, reason: 'failed' })
    }
  }
  return { failures }
}
