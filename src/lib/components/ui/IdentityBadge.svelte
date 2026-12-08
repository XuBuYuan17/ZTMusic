<script lang="ts">
  import Icon from './Icon.svelte'
  let { text, kind = 'role', variant = 'surface', class: className = '', musicIcon = false }: {
    text: string
    kind?: 'level' | 'role'
    variant?: 'surface' | 'hero'
    class?: string
    musicIcon?: boolean
  } = $props()
</script>

{#if text}
  <span class={`identity-badge ${className}`} class:level={kind === 'level'} class:hero={variant === 'hero'}>
    {#if musicIcon}<Icon name="music" size={13} />{/if}{text}
  </span>
{/if}

<style>
  .identity-badge {
    display: inline-flex; align-items: center; gap: 5px; max-width: 100%; min-width: 0;
    padding: 2px 7px; border-radius: 999px; border: 1px solid var(--border);
    background: var(--bg-layer); color: var(--text-secondary); font-size: 11px;
    line-height: 1.4; overflow-wrap: anywhere;
  }
  .identity-badge :global(svg) { flex: none; }
  .level { flex: none; background: var(--accent-bg); color: var(--accent); font-weight: 700; white-space: nowrap; }
  .hero { padding: 4px 8px; background: rgb(0 0 0 / .2); border-color: rgb(255 255 255 / .22); color: rgb(255 255 255 / .86); }
</style>
