<script lang="ts">
  import type { Snippet } from 'svelte'
  import { dialogFocus } from '../app/desktop-motion.ts'
  import { mobileSheet } from '../app/mobile-interaction.ts'
  import SheetHandle from './ui/SheetHandle.svelte'

  let { title, onBack, fill = false, bare = false, children }: {
    title: string
    onBack: () => void
    fill?: boolean
    bare?: boolean
    children: Snippet
  } = $props()
</script>

<button class="nested-action-backdrop" type="button" aria-label="返回上一级菜单" tabindex="-1" onclick={onBack}></button>
<div class="nested-action-sheet" class:fill class:bare role="dialog" aria-modal="true" aria-label={title} tabindex="-1"
  use:dialogFocus={onBack} in:mobileSheet out:mobileSheet>
  <SheetHandle label="返回上一级" onClose={onBack} />
  {#if !bare}
    <header>
      <button type="button" aria-label="返回" onclick={onBack}>返回</button>
      <h2>{title}</h2>
    </header>
  {/if}
  <div class="nested-action-body">{@render children()}</div>
</div>

<style>
  .nested-action-backdrop { position: absolute; inset: 0; z-index: 2; background: rgb(0 0 0 / .19); }
  .nested-action-sheet {
    position: absolute; inset: auto 0 0; z-index: 3; display: flex; flex-direction: column;
    max-height: calc(100% - 28px); overflow: hidden;
    padding-bottom: max(8px, env(safe-area-inset-bottom));
    border-radius: var(--radius-lg) var(--radius-lg) 0 0;
    color: var(--text);
  }
  .nested-action-sheet.fill { height: calc(100% - 28px); }
  .nested-action-sheet.bare {
    height: auto;
    max-height: min(76vh, calc(100% - 28px));
    border: 1px solid rgba(255, 255, 255, .12);
    border-bottom: none;
    border-radius: var(--radius-xl) var(--radius-xl) 0 0;
    background: rgba(28, 28, 32, .78);
    color: rgba(255, 255, 255, .92);
    box-shadow: 0 -20px 50px rgba(0, 0, 0, .42);
    backdrop-filter: blur(28px) saturate(160%);
    -webkit-backdrop-filter: blur(28px) saturate(160%);
  }
  .nested-action-sheet.bare .nested-action-body { padding: 0; }
  .nested-action-sheet.bare :global(.m-sheet-handle) { color: rgba(255, 255, 255, .48); }
  header { display: grid; flex: none; grid-template-columns: auto minmax(0, 1fr); align-items: center; gap: 8px; margin: 0 14px; border-bottom: 1px solid var(--border); }
  header button { min-width: 44px; height: 44px; padding: 0 8px; display: grid; place-items: center; color: var(--text-secondary); font-size: 13px; }
  h2 { font-size: 16px; line-height: 22px; font-weight: 700; }
  .nested-action-body { display: flex; flex: 1 1 auto; flex-direction: column; min-height: 0; overflow: hidden; padding: 4px 10px 0; }
  .nested-action-body :global(.am-secondary-list) { min-height: 0; padding: 0; }
  .nested-action-body :global(.am-secondary-context) { padding-bottom: 0; }
  .nested-action-body :global(.song-menu__playlists) { overflow-y: auto; }
  .nested-action-body :global(.nested-action-form) { min-height: 0; overflow-y: auto; padding: 8px 8px 4px; }
</style>
