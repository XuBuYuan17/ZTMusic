<script lang="ts">
  import type { Snippet } from 'svelte'
  let { title, class: className = '', titleClass = '', actionsClass = '', actions, variant = 'content' }: {
    title: string
    class?: string
    titleClass?: string
    actionsClass?: string
    actions?: Snippet
    variant?: 'content' | 'shell'
  } = $props()
</script>

<header class={`page-heading ${className}`} class:content={variant === 'content'}>
  <h1 class={titleClass}>{title}</h1>
  {#if actions}<div class={`page-heading__actions ${actionsClass}`}>{@render actions()}</div>{/if}
</header>

<style>
  .content { display: flex; align-items: center; justify-content: space-between; gap: var(--space-3); min-width: 0; }
  .content h1 { margin: 0; min-width: 0; font-size: var(--page-title-size, 26px); line-height: 1.2; letter-spacing: -.02em; overflow-wrap: anywhere; }
  .content .page-heading__actions { display: flex; align-items: center; flex: none; gap: 6px; }
</style>
