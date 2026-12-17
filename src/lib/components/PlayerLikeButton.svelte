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

<!-- Shared heart control: same icon geometry and state feedback on both layouts. -->
<button type="button" class:am-mobile-like={mobile} class:ly-star-btn={!mobile} class:active={liked} class:like-pop={mutating && liked}
  aria-label={label} aria-pressed={bili ? undefined : liked}
  disabled={disabled || busy} onclick={onToggle}>
  <Icon name={bili ? 'folder' : liked ? 'heart-filled' : 'heart'} size={22}
    strokeWidth={mobile ? 1.8 : 2.2}
    fill={liked ? 'currentColor' : 'none'} />
</button>

<style>
  .like-pop :global(svg) { animation: like-pop 260ms cubic-bezier(.2,.85,.35,1); }
  @keyframes like-pop { 0% { scale: .85; } 48% { scale: 1.18; } 100% { scale: 1; } }
  @media (prefers-reduced-motion: reduce) { .like-pop :global(svg) { animation: none; } }
</style>