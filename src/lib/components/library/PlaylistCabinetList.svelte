<script lang="ts">
  import CoverImage from '../ui/CoverImage.svelte'
  import Icon from '../ui/Icon.svelte'
  import type { CabinetCard } from './PlaylistCabinet.svelte'

  let {
    cards,
    focus,
    returnId = '',
    coverSize = 400,
    onActivate,
    onManage,
  }: {
    cards: CabinetCard[]
    focus: number
    returnId?: string
    coverSize?: number
    onActivate: (index: number, event: MouseEvent) => void
    onManage: (event: MouseEvent, card: CabinetCard) => void
  } = $props()
</script>

<div class="cab-list" role="list">
  {#each cards as card, index (card.id)}
    <div class="cab-list-row" class:focused={index === focus} role="listitem">
      <button type="button" class="cab-list-open" data-motion="card" data-card-id={card.id}
        aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
        onclick={(event) => onActivate(index, event)}>
        <span class="cab-list-cover">
          {#if card.cover}
            <CoverImage src={card.cover} size={coverSize} slot={card.id} returnTarget={!!returnId && returnId === card.id} />
          {:else}
            <Icon name="music" size={18} />
          {/if}
        </span>
        <span class="cab-list-copy">
          <strong>{card.name}</strong>
          <small>{card.kind === 'bili' ? 'B站' : '网易云'} · {card.count} 首</small>
        </span>
      </button>
      <button type="button" class="cab-more" title="歌单操作" aria-label={`更多操作 ${card.name}`} onclick={(event) => onManage(event, card)}><Icon name="more" size={16} /></button>
    </div>
  {/each}
</div>

<style>
  .cab-list { display: grid; gap: 6px; min-width: 0; }
  .cab-list-row {
    position: relative; display: flex; align-items: center; gap: 8px; min-width: 0;
    padding: 6px 8px; border: 1px solid var(--border); border-radius: var(--radius-md);
    background: linear-gradient(180deg, color-mix(in srgb, var(--text) 2%, var(--bg-surface)), var(--bg-surface));
    box-shadow: var(--card-highlight);
  }
  .cab-list-row:hover, .cab-list-row.focused { border-color: var(--border-strong); background: var(--bg-elevated); }
  .cab-list-open { flex: 1; min-width: 0; display: flex; align-items: center; gap: 10px; padding: 0; border: 0; background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .cab-list-cover { position: relative; flex: none; width: 44px; height: 44px; display: grid; place-items: center; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-layer); color: var(--text-tertiary); }
  .cab-list-cover :global(img) { width: 100%; height: 100%; object-fit: cover; }
  .cab-list-copy { min-width: 0; display: grid; gap: 2px; }
  .cab-list-copy strong { overflow: hidden; font-size: 13px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .cab-list-copy small { color: var(--text-tertiary); font-size: 11px; }
  .cab-list-row .cab-more { position: static; flex: none; display: grid; place-items: center; width: 30px; height: 30px; border: 0; border-radius: 50%; background: transparent; color: var(--text-secondary); cursor: pointer; }
  .cab-list-row .cab-more:hover { background: var(--bg-hover); color: var(--text); }
</style>
