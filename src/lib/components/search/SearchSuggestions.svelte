<script lang="ts">
  import { musicService } from '../../music/service.ts'
  import { readSearchHistory } from '../../search/history.ts'
  import { parseMusicLink } from '../../search/links.ts'
  import Icon from '../ui/Icon.svelte'
  let { keyword, active, onSelect }: { keyword: string; active: boolean; onSelect: (term: string) => void } = $props()
  let suggestions = $state<string[]>([])
  $effect(() => {
    const query = keyword.trim()
    if (!active || !query || parseMusicLink(query) || /^https?:/i.test(query)) { suggestions = []; return }
    let current = true
    const history = readSearchHistory().filter(term => term.toLocaleLowerCase().includes(query.toLocaleLowerCase())).slice(0, 4)
    suggestions = history
    const timer = setTimeout(async () => {
      try {
        const result = await musicService.search(query, { songLimit: 6, artistLimit: 3, playlistLimit: 3 })
        if (!current) return
        suggestions = [...new Set([...history, ...result.songs.map(item => item.name), ...result.artists.map(item => item.name), ...result.playlists.map(item => item.name)].filter(Boolean))].filter(term => term !== query).slice(0, 8)
      } catch { /* History remains available offline. */ }
    }, 320)
    return () => { current = false; clearTimeout(timer) }
  })
</script>
{#if active && suggestions.length}
  <section class="suggestions" aria-label="搜索联想">
    <span>搜索联想</span>
    {#each suggestions as term (term)}
      <button type="button" onclick={() => onSelect(term)}><Icon name="search" size={16} /><span>{term}</span></button>
    {/each}
  </section>
{/if}
<style>
  .suggestions { display: grid; gap: 2px; margin: 6px 0 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); padding: 8px; background: var(--bg-surface); }
  .suggestions > span { color: var(--text-secondary); font-size: 12px; padding: 4px 10px; }
  .suggestions button { display: flex; gap: 10px; align-items: center; text-align: left; border: 0; background: transparent; color: var(--text); font: inherit; min-height: 44px; border-radius: var(--radius-sm); padding: 6px 10px; cursor: pointer; }
  .suggestions button:hover, .suggestions button:focus-visible { background: var(--bg-hover); }
  .suggestions button span { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
</style>
