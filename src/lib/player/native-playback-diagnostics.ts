import { playbackDiagnostics } from './playback-diagnostics.ts'
import type { SongId } from '../types/music.ts'
import type { CompactTrack } from './queue.ts'

export interface NativeDiagnosticTarget { request: number; id: SongId; source: CompactTrack['source']; accepted: boolean }
export function observeNativeDiagnostics(target: NativeDiagnosticTarget | null, request: number, track: CompactTrack | null, loading: boolean, playing: boolean): NativeDiagnosticTarget | null {
  if (!target?.accepted || target.request !== request) return target
  if (!playbackDiagnostics.isEnabled()) return null
  if (!track || track.id !== target.id || track.source !== target.source) {
    playbackDiagnostics.mark(target.request, 'superseded')
    return null
  }
  if (loading) playbackDiagnostics.mark(target.request, 'native-buffering')
  else if (playing) {
    playbackDiagnostics.mark(target.request, 'native-ready')
    playbackDiagnostics.mark(target.request, 'native-playing')
    return null
  }
  return target
}
