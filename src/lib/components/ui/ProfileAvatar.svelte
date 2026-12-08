<script lang="ts">
  import Icon from './Icon.svelte'
  import { coverUrl } from '../../utils/image.ts'

  let { source = '', class: className = '', variant = 'surface', imageSize = 192, iconSize = 28 }: {
    source?: string
    class?: string
    variant?: 'surface' | 'hero'
    imageSize?: number
    iconSize?: number
  } = $props()
  const portrait = $derived(coverUrl(source, imageSize))
  let failedPortrait = $state('')
</script>

<!-- The adjacent profile name provides the identity; the portrait is decorative. -->
<span class={`profile-avatar ${className}`} class:hero={variant === 'hero'} aria-hidden="true">
  <Icon name="user" size={iconSize} />
  {#if portrait && portrait !== failedPortrait}
    {#key portrait}
      <img src={portrait} alt="" decoding="async" referrerpolicy="no-referrer"
        onerror={() => { failedPortrait = portrait }} />
    {/key}
  {/if}
</span>

<style>
  .profile-avatar {
    position: relative; display: grid; place-items: center; flex: none;
    width: var(--profile-avatar-size, 60px); aspect-ratio: 1; min-width: 0;
    overflow: hidden; border-radius: 50%; border: 1px solid var(--border);
    background: var(--bg-elevated); color: var(--text-secondary);
  }
  img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .hero { border-color: rgb(255 255 255 / .68); border-width: 2px; background: rgb(255 255 255 / .12); color: white; }
</style>
