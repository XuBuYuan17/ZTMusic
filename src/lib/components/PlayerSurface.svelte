<script lang="ts">
  import MobilePlayerSurface from './MobilePlayerSurface.svelte'
  import PlayerMorph from './PlayerMorph.svelte'
  import type { PlayerSurfaceController } from '../player-motion/controller.ts'
  import { playerMorph } from '../stores/player-morph.svelte.ts'
  import { provideSurfaceLyrics } from '../composables/surface-lyrics.svelte.ts'
  import { player } from '../stores/player.svelte.ts'
  import { getStartupTrack } from '../app/startup-track.ts'

  let {
    mobile, show, controller, onClose, onOpenArtist, onOpenMobileArtist, onOpenAlbum,
    onOpenPlaylist, onToggleTheme, showLocalQueue = false, toggleLocalQueue,
  }: {
    mobile: boolean
    show: boolean
    controller: PlayerSurfaceController
    onClose: () => void
    onOpenArtist?: (id: number | null) => void
    onOpenMobileArtist?: (id: number | null) => void
    onOpenAlbum?: (id: number | null) => void
    onOpenPlaylist?: (id: number | null) => void
    onToggleTheme?: (event?: MouseEvent) => void
    showLocalQueue?: boolean
    toggleLocalQueue?: () => void
  } = $props()

  provideSurfaceLyrics(() => mobile ? show : playerMorph.active)

  let warm = $state(false)
  $effect(() => {
    if (!mobile || warm) return
    if (!player.id && !getStartupTrack(player)) return
    const start = () => { warm = true }
    if (typeof requestIdleCallback === 'function') {
      const id = requestIdleCallback(start, { timeout: 1800 })
      return () => cancelIdleCallback(id)
    }
    const id = setTimeout(start, 600)
    return () => clearTimeout(id)
  })
</script>

<!-- Mobile and desktop surfaces own independent presentation and motion lifecycles. -->
<MobilePlayerSurface show={mobile && show} warm={mobile && warm} {controller} {onClose} onOpenArtist={onOpenMobileArtist} {onOpenAlbum} {onOpenPlaylist} {onToggleTheme} />
{#if !mobile}
  <PlayerMorph {onOpenArtist} {onOpenAlbum} {onOpenPlaylist} {showLocalQueue} {toggleLocalQueue} />
{/if}
