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
  <div class="cab-head__left">
    <div class="cab-title">
      <h2>{title}</h2>
      {#if total > 0}<small>{String(total).padStart(2, '0')}</small>{/if}
    </div>
    {#if filters}{@render filters()}{/if}
  </div>
  <div class="cab-tools">
    {#if total > 1}
    <div class="cab-modes" role="group" aria-label="歌单视图">
      <button type="button" class:active={mode === 'browse'} title="扇形 CoverFlow" aria-label="扇形 CoverFlow" aria-pressed={mode === 'browse'} onclick={() => onMode('browse')}><Icon name="list" size={16} /></button>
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
  .cab-head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 8px 12px; }
  .cab-head__left { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 12px; min-width: 0; }
  .cab-title { display: flex; align-items: baseline; gap: 8px; min-width: 0; }
  .cab-title h2 { margin: 0; font-size: 21px; line-height: 1.3; }
  .cab-title small { color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .cab-tools { position: relative; display: flex; align-items: center; gap: 8px; }
  .cab-modes { display: flex; gap: 2px; padding: 2px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface); }
  .cab-modes button { width: 32px; height: 28px; display: grid; place-items: center; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; transition: background-color 140ms ease, color 140ms ease; }
  .cab-modes button:hover { color: var(--text); }
  .cab-modes button.active { background: var(--bg-elevated); color: var(--text); }
  .cab-create { width: 34px; height: 34px; display: grid; place-items: center; border: 0; border-radius: 50%; background: var(--accent-bg); color: var(--accent); cursor: pointer; }
  .cab-create:hover { background: color-mix(in srgb, var(--accent) 18%, var(--bg-surface)); }
  .cab-create-menu { position: absolute; top: calc(100% + 6px); right: 0; z-index: 30; display: grid; gap: 2px; min-width: 156px; padding: 6px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-elevated); box-shadow: var(--shadow-lg); }
  .cab-create-menu button { min-height: 34px; padding: 0 10px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text); font-size: 13px; text-align: left; cursor: pointer; }
  .cab-create-menu button:hover { background: var(--bg-hover); }
</style>
