<script lang="ts">
  import type { PlaylistSortKey, PlaylistSortDir } from '../pages/playlist-sort.ts'
  import Icon from './ui/Icon.svelte'
  import MobileSheet from './ui/MobileSheet.svelte'

  let { show, sort, direction, onSort, onDirection, onClose }: {
    show: boolean
    sort: PlaylistSortKey
    direction: PlaylistSortDir
    onSort: (sort: PlaylistSortKey) => void
    onDirection: (direction: PlaylistSortDir) => void
    onClose: () => void
  } = $props()
  const choices: { value: PlaylistSortKey; label: string }[] = [
    { value: 'added', label: '加入时间' }, { value: 'title', label: '歌曲' },
    { value: 'artist', label: '歌手' }, { value: 'duration', label: '时长' },
  ]
  // 桌面端没有底部面板：窗口一变宽就按取消处理
  $effect(() => {
    if (!show) return
    const resize = () => { if (!document.documentElement.classList.contains('mobile-runtime')) onClose() }
    window.addEventListener('resize', resize)
    return () => window.removeEventListener('resize', resize)
  })
</script>

<MobileSheet show={show} title="歌曲排序" panelClass="sort-sheet" onClose={onClose}>
  {#snippet header()}
    <header><h2>歌曲排序</h2><button class="sort-sheet-done" onclick={onClose}>完成</button></header>
  {/snippet}
  <div class="sort-sheet-body">
    <div class="sort-sheet-options" role="group" aria-label="排序方式">
      {#each choices as choice}
        <button class="sort-sheet-option" class:active={sort === choice.value} aria-pressed={sort === choice.value} onclick={() => onSort(choice.value)}>
          <span>{choice.label}</span>{#if sort === choice.value}<Icon name="check" size={20} />{/if}
        </button>
      {/each}
    </div>
    <div class="sort-sheet-direction" role="group" aria-label="排序方向">
      <button class:active={direction === 'asc'} aria-pressed={direction === 'asc'} onclick={() => onDirection('asc')}>↑ 升序</button>
      <button class:active={direction === 'desc'} aria-pressed={direction === 'desc'} onclick={() => onDirection('desc')}>↓ 降序</button>
    </div>
  </div>
</MobileSheet>

<style>
  :global(html.mobile-runtime .sort-sheet header) { display: flex; align-items: center; justify-content: space-between; flex: none; min-height: 60px; padding-left: 8px; border-bottom: 1px solid var(--border); }
  :global(html.mobile-runtime .sort-sheet h2) { margin: 0; font-size: 20px; }
  :global(html.mobile-runtime .sort-sheet button) { min-height: 48px; border: 0; }
  :global(html.mobile-runtime .sort-sheet-done) { padding: 0 20px; border-radius: 999px; color: var(--md-primary); background: transparent; }
  :global(html.mobile-runtime .sort-sheet-body) { min-height: 0; overflow-y: auto; overscroll-behavior: contain; }
  :global(html.mobile-runtime .sort-sheet-options) { display: grid; gap: 4px; padding-block: 8px; }
  :global(html.mobile-runtime .sort-sheet-option) { display: flex; align-items: center; justify-content: space-between; min-height: 56px; padding: 0 14px; border-radius: var(--radius-md); text-align: left; background: transparent; color: var(--text); }
  :global(html.mobile-runtime .sort-sheet-direction) { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
  :global(html.mobile-runtime .sort-sheet-direction button) { border-radius: 999px; background: var(--md-container); color: var(--text); }
  :global(html.mobile-runtime .sort-sheet .active) { background: var(--md-primary-container); color: var(--text); }
  :global(html.mobile-runtime .sort-sheet button:active) { filter: brightness(.96); }
</style>
