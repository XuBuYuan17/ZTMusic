<script lang="ts">
  import Icon from './ui/Icon.svelte'

  let { mobile = false, liked, busy, mutating, bili, label, disabled = false, onToggle }: {
    mobile?: boolean
    liked: boolean
    busy: boolean
    mutating: boolean
    bili: boolean
    label: string
    disabled?: boolean
    onToggle: () => void
  } = $props()
</script>

<!-- Shared behavior and feedback; preserve host classes for platform-specific layout/motion. -->
{#if mobile}
  <button type="button" class="am-mobile-like" class:like-pop={mutating && liked}
    aria-label={label} aria-pressed={bili ? undefined : liked}
    disabled={disabled || busy} onclick={onToggle}>
    <Icon name={bili ? 'folder' : liked ? 'heart-filled' : 'heart'} size={22}
      fill={liked ? 'currentColor' : 'none'} />
  </button>
{:else}
  <button type="button" class="ly-star-btn" class:active={liked} class:like-pop={mutating && liked}
    aria-label={label} aria-pressed={bili ? undefined : liked}
    disabled={disabled || busy} onclick={onToggle}>
    {#if bili}
      <Icon name="folder" size={16} />
    {:else if liked}
      <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true"><path d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"/></svg>
    {:else}
      <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.5" aria-hidden="true"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 1 0-7.78 7.78L12 21.23l8.84-8.84a5.5 5.5 0 0 0 0-7.78z"/></svg>
    {/if}
  </button>
{/if}

<style>
  .like-pop :global(svg) { animation: like-pop 260ms cubic-bezier(.2,.85,.35,1); }
  @keyframes like-pop { 0% { scale: .85; } 48% { scale: 1.18; } 100% { scale: 1; } }
  @media (prefers-reduced-motion: reduce) { .like-pop :global(svg) { animation: none; } }
</style>
