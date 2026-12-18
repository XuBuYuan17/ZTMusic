<script lang="ts">
  import type { Snippet } from 'svelte'
  import Icon from '../ui/Icon.svelte'
  import type { CabinetMode } from './PlaylistCabinet.svelte'

  let {
    title,
    total,
    mode,
    createLabel = '新建歌单',
    createOptions = [],
    createOpen = $bindable(false),
    filters,
    onMode,
    onCreate,
  }: {
    title: string
    total: number
    mode: CabinetMode
    createLabel?: string
    createOptions?: Array<{ label: string; onSelect: () => void }>
    createOpen?: boolean
    filters?: Snippet
    onMode: (mode: CabinetMode) => void
    onCreate?: () => void
  } = $props()

  function pickCreate(): void {
    if (createOptions.length > 1) { createOpen = !createOpen; return }
    onCreate?.()
  }
</script>

<div class="cab-head">
  <div class="cab-title">
    <h2>{title}</h2>
    {#if total > 0}<small>{String(total).padStart(2, '0')}</small>{/if}
  </div>
  {#if filters}<div class="cab-filters">{@render filters()}</div>{/if}
  <div class="cab-tools">
    {#if total > 1}
    <div class="cab-modes" role="group" aria-label="歌单视图">
      <button type="button" class:active={mode === 'browse'} title="唱片架手牌" aria-label="唱片架手牌" aria-pressed={mode === 'browse'} onclick={() => onMode('browse')}><Icon name="list" size={16} /></button>
      <button type="button" class:active={mode === 'list'} title="列表" aria-label="列表" aria-pressed={mode === 'list'} onclick={() => onMode('list')}><Icon name="menu" size={16} /></button>
      <button type="button" class:active={mode === 'grid'} title="网格" aria-label="网格" aria-pressed={mode === 'grid'} onclick={() => onMode('grid')}><Icon name="grid" size={16} /></button>
    </div>
    {/if}
    {#if onCreate}
      <button type="button" class="cab-create" title={createOptions.length > 1 ? '新建' : createLabel} aria-label={createOptions.length > 1 ? '新建' : createLabel} aria-expanded={createOptions.length > 1 ? createOpen : undefined} onclick={pickCreate}><Icon name="add" size={17} /></button>
    {/if}
    {#if createOpen && createOptions.length > 1}
      <div class="cab-create-menu" role="menu">
        {#each createOptions as option (option.label)}
          <button type="button" role="menuitem" onclick={() => { createOpen = false; option.onSelect() }}>{option.label}</button>
        {/each}
      </div>
    {/if}
  </div>
</div>

<style>
  .cab-head { display: flex; flex-wrap: wrap; align-items: center; gap: 10px 14px; min-height: 44px; }
  .cab-title { display: flex; align-items: center; gap: 8px; min-width: 0; }
  .cab-title h2 { margin: 0; font-size: 22px; font-weight: 700; line-height: 1.2; white-space: nowrap; }
  .cab-title small { display: inline-flex; align-items: center; justify-content: center; min-width: 26px; height: 22px; padding: 0 8px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface); color: var(--text-tertiary); font-size: 12px; font-weight: 500; line-height: 1; font-variant-numeric: tabular-nums; }
  .cab-filters { display: flex; min-width: 0; }
  .cab-tools { position: relative; display: flex; align-items: center; gap: 10px; margin-left: auto; flex: none; }
  .cab-modes { display: flex; align-items: center; gap: 2px; padding: 2px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface); }
  .cab-modes button { width: 38px; height: 38px; display: grid; place-items: center; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; transition: background-color 160ms ease, color 160ms ease, scale 120ms ease; }
  .cab-modes button:hover { color: var(--text); background: var(--bg-hover); }
  .cab-modes button.active { color: var(--text); background: var(--bg-elevated); box-shadow: 0 1px 3px rgba(0, 0, 0, .12); }
  .cab-tools button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; } .cab-tools button:active { scale: .94; }
  .cab-create { width: 44px; height: 44px; display: grid; place-items: center; border: 0; border-radius: 50%; background: var(--accent); color: #fff; cursor: pointer; box-shadow: 0 2px 8px rgba(0, 0, 0, .16); transition: scale 120ms ease, filter 160ms ease; }
  .cab-create:hover { filter: brightness(1.08); }
  .cab-create-menu { position: absolute; top: calc(100% + 8px); right: 0; z-index: 30; display: grid; gap: 2px; min-width: 180px; padding: 6px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-elevated); box-shadow: var(--shadow-lg); }
  .cab-create-menu button { min-height: 40px; padding: 0 12px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text); font-size: 13px; text-align: left; cursor: pointer; } .cab-create-menu button:hover { background: var(--bg-hover); }
  :global(html.mobile-runtime) .cab-head { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; gap: 10px 12px; } :global(html.mobile-runtime) .cab-filters { grid-column: 1 / -1; grid-row: 2; } :global(html.mobile-runtime) .cab-tools { grid-column: 2; grid-row: 1; }
  @media (max-width: 640px) { .cab-head { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; } .cab-filters { grid-column: 1 / -1; grid-row: 2; } .cab-tools { grid-column: 2; grid-row: 1; } }
</style>
