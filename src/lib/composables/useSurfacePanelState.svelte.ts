// Shared player panel identity, not its WebView-specific presentation or gestures.
export type SurfaceContextPanel = 'songs' | 'playlists' | 'comments'
export type SurfacePanel = SurfaceContextPanel | 'quality' | 'theme' | 'lyrics'

export function isSurfaceContextPanel(panel: SurfacePanel | null): panel is SurfaceContextPanel {
  return panel === 'songs' || panel === 'playlists' || panel === 'comments'
}

export function useSurfacePanelState() {
  let panel = $state<SurfacePanel | null>(null)
  let context = $state<SurfaceContextPanel | null>(null)

  function open(next: SurfacePanel) {
    panel = next
    context = isSurfaceContextPanel(next) ? next : null
  }

  function close() {
    panel = null
    context = null
  }

  // SongContextStrip may switch its tab without dismissing the containing sheet.
  function setContext(next: SurfaceContextPanel | null) {
    context = next
  }

  return {
    get panel() { return panel },
    get context() { return context },
    open,
    close,
    setContext,
  }
}
