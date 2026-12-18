<script lang="ts">
  import { untrack } from 'svelte'
  import type { useLyrics } from '../composables/useLyrics.svelte.ts'
  import AudioSourcePanel from './AudioSourcePanel.svelte'
  import LyricMatchPanel from './LyricMatchPanel.svelte'
  import Icon from './ui/Icon.svelte'

  type Tab = 'audio' | 'lyrics'
  let { lyricState, initialTab = 'audio', onClose, onToast }: {
    lyricState: ReturnType<typeof useLyrics>; initialTab?: Tab; onClose?: () => void; onToast?: (message: string) => void
  } = $props()
  let tab = $state<Tab>('audio')
  let audioVisited = $state(false)
  let lyricsVisited = $state(false)
  function show(next: Tab) {
    tab = next
    if (next === 'audio') audioVisited = true
    else lyricsVisited = true
  }
  $effect(() => { const next = initialTab; untrack(() => show(next)) })
</script>

<section class="source-selector" aria-label="音源与词源">
  <div class="sheet-topbar">
    <div class="segmented-tabs" role="group" aria-label="资源类型">
      <button type="button" class:active={tab === 'audio'} aria-pressed={tab === 'audio'} onclick={() => show('audio')}>音源</button>
      <button type="button" class:active={tab === 'lyrics'} aria-pressed={tab === 'lyrics'} onclick={() => show('lyrics')}>词源</button>
    </div>
    {#if onClose}
      <button class="sheet-close" type="button" aria-label="关闭" onclick={onClose}>
        <Icon name="close" size={17} />
      </button>
    {/if}
  </div>
  {#if audioVisited}<div class="pane" hidden={tab !== 'audio'}><AudioSourcePanel /></div>{/if}
  {#if lyricsVisited}<div class="pane" hidden={tab !== 'lyrics'}><LyricMatchPanel {lyricState} {onToast} /></div>{/if}
</section>

<style>
  .source-selector {
    display: flex;
    flex-direction: column;
    flex: 1 1 auto;
    min-height: 0;
    height: auto;
    padding: 0;
    gap: 0;
    overflow: hidden;
    color: rgba(255, 255, 255, .92);
  }

  .sheet-topbar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    flex: none;
    padding: 14px 14px 10px 16px;
  }

  .segmented-tabs {
    display: inline-grid;
    grid-template-columns: 1fr 1fr;
    padding: 3px;
    border-radius: var(--radius-md);
    background: rgba(255, 255, 255, .08);
  }

  .segmented-tabs button {
    min-width: 68px;
    min-height: 32px;
    padding: 0 14px;
    border: 0;
    border-radius: var(--radius-sm);
    background: transparent;
    color: rgba(255, 255, 255, .62);
    font: inherit;
    font-size: 13px;
    font-weight: 500;
    cursor: pointer;
    transition: background-color .16s ease, color .16s ease;
  }

  .segmented-tabs button:hover { color: rgba(255, 255, 255, .86); }

  .segmented-tabs button.active {
    background: rgba(255, 255, 255, .16);
    color: #fff;
    font-weight: 500;
    box-shadow: 0 1px 4px rgba(0, 0, 0, .18);
  }

  .segmented-tabs button:focus-visible,
  .sheet-close:focus-visible { outline: 2px solid rgba(255, 255, 255, .62); outline-offset: 2px; }

  .sheet-close {
    display: grid;
    place-items: center;
    flex: none;
    width: 30px;
    height: 30px;
    padding: 0;
    border: 0;
    border-radius: 50%;
    background: rgba(255, 255, 255, .08);
    color: rgba(255, 255, 255, .72);
    cursor: pointer;
    transition: background-color .16s ease, color .16s ease, transform .16s ease;
  }
  .sheet-close:hover { background: rgba(255, 255, 255, .16); color: #fff; }
  .sheet-close:active { transform: scale(.94); }

  .pane { flex: 1 1 auto; min-height: 0; overflow: hidden; display: flex; flex-direction: column; }
  .pane[hidden] { display: none; }

  :global(html.mobile-runtime) .sheet-topbar { padding: 10px 12px 8px 14px; }
  :global(html.mobile-runtime) .segmented-tabs button { min-height: 38px; }
  :global(html.mobile-runtime) .sheet-close { width: 36px; height: 36px; }
  @media (prefers-reduced-motion: reduce) {
    .segmented-tabs button, .sheet-close { transition: none; }
    .sheet-close:active { transform: none; }
  }
</style>
