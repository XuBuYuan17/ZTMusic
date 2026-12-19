<script lang="ts">
  import Icon from './ui/Icon.svelte'
  import BiliStar from './ui/BiliStar.svelte'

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

<!-- Shared favorite control: heart for NetEase, star for Bilibili, same state feedback on both layouts. -->
<button type="button" class:am-mobile-like={mobile} class:ly-star-btn={!mobile} class:active={liked} class:bili-like={bili} class:like-pop={mutating && liked}
  style={bili && liked ? 'color: #e84b7b' : undefined}
  aria-label={label} aria-pressed={bili ? undefined : liked}
  disabled={disabled || busy} onclick={onToggle}>
  {#if bili}
    <BiliStar size={24} filled={liked} />
  {:else}
    <Icon name={liked ? 'heart-filled' : 'heart'} size={22}
      strokeWidth={1.8}
      fill={liked ? 'currentColor' : 'none'} />
  {/if}
</button>

<style>
  .like-pop :global(svg) { animation: like-pop 260ms cubic-bezier(.2,.85,.35,1); }
  @keyframes like-pop { 0% { transform: scale(.85); } 48% { transform: scale(1.18); } 100% { transform: scale(1); } }
  @media (prefers-reduced-motion: reduce) { .like-pop :global(svg) { animation: none; } }
</style>