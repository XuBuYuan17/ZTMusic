<script lang="ts">
  // Same star geometry as Icon.svelte / LikedCoverFalls, with a tighter viewBox so the glyph fills the control without looking oversized.
  const STAR_PATH = 'M12 2.6l2.95 6.01 6.62.94-4.8 4.65 1.15 6.57L12 17.68l-5.92 3.09 1.15-6.57-4.8-4.65 6.62-.94z'
  let { size = 28, filled = false, class: className = '' }: {
    size?: number
    filled?: boolean
    class?: string
  } = $props()
</script>

<span class={`bili-star ${className}`} style={`width:${size}px;height:${size}px`} aria-hidden="true">
  <svg viewBox="1.8 1.5 20.4 20.4" width={size} height={size} focusable="false">
    {#if filled}
      <path d={STAR_PATH} fill="currentColor" stroke="currentColor" stroke-width=".4" stroke-linejoin="round" />
    {:else}
      <path d={STAR_PATH} fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" />
    {/if}
  </svg>
</span>

<style>
  .bili-star {
    display: inline-grid;
    place-items: center;
    flex: none;
    pointer-events: none;
  }
  .bili-star svg {
    display: block;
    width: 100%;
    height: 100%;
    overflow: visible;
  }
</style>
