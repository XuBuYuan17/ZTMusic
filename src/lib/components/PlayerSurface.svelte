<script lang="ts">
  import MobilePlayerSurface from '../../../apps/mobile/src/components/MobilePlayerSurface.svelte'
  import PlayerMorph from './PlayerMorph.svelte'
  import type { PlayerSurfaceController } from '../player-motion/controller.ts'
  import { playerMorph } from '../stores/player-morph.svelte.ts'
  import { provideSurfaceLyrics } from '../composables/surface-lyrics.svelte.ts'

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
</script>

<!-- Mobile and desktop surfaces own independent presentation and motion lifecycles. -->
<MobilePlayerSurface show={mobile && show} {controller} {onClose} onOpenArtist={onOpenMobileArtist} {onOpenAlbum} {onOpenPlaylist} {onToggleTheme} />
{#if !mobile}
  <PlayerMorph {onOpenArtist} {onOpenAlbum} {onOpenPlaylist} {showLocalQueue} {toggleLocalQueue} />
{/if}
