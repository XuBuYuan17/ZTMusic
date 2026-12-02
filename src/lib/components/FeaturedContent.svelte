<script lang="ts" generics="T extends { id?: unknown; title?: unknown; pic?: unknown }">
  import { coverRectUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let { banners = [], editorials = [], loading = false, layout = 'hero', onSelect }: {
    banners?: T[]
    editorials?: T[]
    loading?: boolean
    layout?: 'hero' | 'rail'
    onSelect?: (item: T) => void
  } = $props()

  const items = $derived(layout === 'rail' ? banners : [...banners, ...editorials])

  function hideBrokenImage(event: Event): void {
    const image = event.currentTarget
    if (image instanceof HTMLElement) image.style.visibility = 'hidden'
  }
</script>

{#if loading || items.length}
  <div class="editorial-rail" class:mobile={layout === 'rail'} aria-label="精选推荐">
    {#if loading && !items.length}
      {#each Array(2) as _, index (index)}
        <div class="editorial-card"><span class="skeleton-line"></span><span class="editorial-art skeleton-block"></span></div>
      {/each}
    {:else}
      {#each items as item, index (`${String(item.id)}:${index}`)}
        <button class="editorial-card" type="button" onclick={() => onSelect?.(item)}>
          <strong>{String(item.title ?? '') || '今日推荐'}</strong>
          <span class="editorial-art">{#if item.pic}<img src={coverRectUrl(String(item.pic), 1200, 680)} alt="" onerror={hideBrokenImage} referrerpolicy="no-referrer" loading={index ? 'lazy' : 'eager'} />{:else}<Icon name="music" size={36} />{/if}</span>
        </button>
      {/each}
    {/if}
  </div>
{/if}

<style>
  .editorial-rail { display: grid; grid-auto-flow: column; grid-auto-columns: calc((100% - 18px) / 2); gap: 18px; min-width: 0; overflow-x: auto; overscroll-behavior-x: contain; scroll-snap-type: x proximity; scrollbar-width: none; touch-action: auto; padding: 2px 0 8px; }
  .editorial-rail::-webkit-scrollbar { display: none; }
  .editorial-card { display: grid; align-content: start; gap: 5px; min-width: 0; padding: 0; border: 0; background: transparent; color: var(--text); text-align: left; scroll-snap-align: start; }
  .editorial-card:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; border-radius: var(--radius-md); }
  .editorial-card strong { overflow: hidden; color: var(--text); font-size: 19px; line-height: 1.35; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .editorial-art { display: grid; place-items: center; width: 100%; aspect-ratio: 16 / 9; margin-top: 7px; overflow: hidden; border-radius: var(--radius-lg); background: var(--bg-surface); color: var(--text-secondary); }
  .editorial-art img { width: 100%; height: 100%; object-fit: cover; }
  .editorial-rail.mobile { grid-auto-columns: 88%; gap: 14px; }
  .editorial-rail.mobile .editorial-card strong { font-size: 17px; }
  @media (max-width: 760px) { .editorial-rail:not(.mobile) { grid-auto-columns: 86%; } }
</style>
