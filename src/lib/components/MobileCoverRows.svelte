<script lang="ts" generics="Item extends { id?: unknown }">
  import type { Snippet } from 'svelte'

  let { items, loading = false, children }: {
    items: Item[]
    loading?: boolean
    children: Snippet<[Item]>
  } = $props()

</script>

<div class="mobile-cover-rail mobile-cover-rail--single-row">
  {#if loading}
    {#each [0, 1, 2] as card (card)}
      <div class="mobile-cover-item"><span class="mobile-cover-image skeleton-block"></span><span class="skeleton-line"></span></div>
    {/each}
  {:else}
    {#each items as item (item.id)}{@render children(item)}{/each}
  {/if}
</div>
