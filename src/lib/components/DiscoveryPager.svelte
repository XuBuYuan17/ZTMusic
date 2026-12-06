<script lang="ts" generics="Item">
  import type { Snippet } from 'svelte'
  import DiscoveryRail from './DiscoveryRail.svelte'

  let { items, pageSize, title, label, children }: {
    items: Item[]
    pageSize: number
    title: string
    label: string
    children: Snippet<[Item[]]>
  } = $props()
</script>

<section class="music-discovery-section" aria-label={label}>
  <div class="music-section-head"><h2>{title}</h2></div>

  <div class="music-discovery-body">
    <DiscoveryRail {items} {pageSize} {label}>
      {#snippet children(page)}
        {@render children(page)}
      {/snippet}
    </DiscoveryRail>
  </div>
</section>
