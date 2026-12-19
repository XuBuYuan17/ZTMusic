/**
 * Zero-frame idle hibernation: when the page is hidden or playback is stopped
 * (and not loading), pause decorative infinite CSS animations.
 */
export function shouldHibernate(hidden: boolean, playing: boolean, loading: boolean): boolean {
  return hidden || (!playing && !loading)
}

let root: HTMLElement | null = null
let hidden = false
let playing = true
let loading = false

function apply(): void {
  if (!root) return
  root.classList.toggle('is-idle', shouldHibernate(hidden, playing, loading))
}

export function syncPlaybackActivity(isPlaying: boolean, isLoading = false): void {
  playing = !!isPlaying
  loading = !!isLoading
  apply()
}

export function installIdleHibernation(doc: Document = document): () => void {
  const target = doc.documentElement
  root = target
  const sync = () => {
    hidden = doc.visibilityState === 'hidden'
    apply()
  }
  sync()
  doc.addEventListener('visibilitychange', sync)
  return () => {
    doc.removeEventListener('visibilitychange', sync)
    target.classList.remove('is-idle')
    if (root === target) root = null
  }
}
