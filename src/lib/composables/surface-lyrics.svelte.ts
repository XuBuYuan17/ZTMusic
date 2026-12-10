import { getContext, setContext } from 'svelte'
import { useLyrics } from './useLyrics.svelte.ts'

const key = Symbol('player-surface-lyrics')

/** Fullscreen lyric state belongs to the persistent page host, not a layout. */
export function provideSurfaceLyrics(enabled: () => boolean) {
  const state = useLyrics({ enabled })
  setContext(key, state)
  return state
}

export function useSurfaceLyrics() {
  return getContext<ReturnType<typeof useLyrics> | undefined>(key) ?? useLyrics()
}
