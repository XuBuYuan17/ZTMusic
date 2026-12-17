<script lang="ts">
  import { untrack } from 'svelte'
  import { player } from '../stores/player.svelte.ts'
  import type { useLyrics } from '../composables/useLyrics.svelte.ts'
  import AudioSourcePanel from './AudioSourcePanel.svelte'
  import LyricMatchPanel from './LyricMatchPanel.svelte'
  import Icon from './ui/Icon.svelte'

  type Tab = 'audio' | 'lyrics'
  let { lyricState, initialTab = 'audio', onBack, onToast }: {
    lyricState: ReturnType<typeof useLyrics>; initialTab?: Tab; onBack?: () => void; onToast?: (message: string) => void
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
  <header>
    {#if onBack}<button class="back" type="button" onclick={onBack} aria-label="返回"><Icon name="chevron-left" size={18}/></button>{/if}
    <div class="heading"><strong>{onBack ? '音源与词源' : player.title || '当前曲目'}</strong>{#if !onBack}<small>{player.artist || '音源与词源'}</small>{/if}</div>
  </header>
  <div class="tabs" role="group" aria-label="资源类型">
    <button type="button" class:active={tab === 'audio'} aria-pressed={tab === 'audio'} onclick={() => show('audio')}>音源</button>
    <button type="button" class:active={tab === 'lyrics'} aria-pressed={tab === 'lyrics'} onclick={() => show('lyrics')}>词源</button>
  </div>
  {#if audioVisited}<div class="pane" hidden={tab !== 'audio'}><AudioSourcePanel /></div>{/if}
  {#if lyricsVisited}<div class="pane" hidden={tab !== 'lyrics'}><LyricMatchPanel {lyricState} {onToast} /></div>{/if}
</section>

<style>
  .source-selector { display:flex; flex-direction:column; flex:1; min-height:0; height:min(65dvh, 500px); padding:0 14px 4px; gap:10px; overflow:hidden; }
  header { display:flex; align-items:center; flex:none; gap:10px; padding:6px 2px; }
  .back { width:34px; min-height:40px; display:grid; place-items:center; color:var(--text-secondary); flex:none; }
  .heading { min-width:0; display:grid; gap:3px; }
  .heading strong,.heading small { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .heading strong { font-size:15px; font-weight:700; }
  .heading small { font-size:12px; color:var(--text-secondary); }
  .tabs { flex:none; display:grid; grid-template-columns:1fr 1fr; gap:3px; padding:3px; border-radius:var(--radius-md); background:var(--bg-hover); }
  .tabs button { min-height:38px; border-radius:var(--radius-sm); font-size:13px; color:var(--text-secondary); }
  .tabs button.active { color:var(--accent); background:var(--bg-surface); font-weight:700; box-shadow:0 1px 4px rgb(0 0 0 / .07); }
  .pane { flex:1; min-height:0; overflow:hidden; display:flex; flex-direction:column; }
  .pane[hidden] { display:none; }
  :global(html.mobile-runtime) .source-selector { height:auto; flex:1; padding:0 4px 6px; }
  :global(html.mobile-runtime) .tabs button { min-height:44px; }
  :global(html.mobile-runtime) .back { min-height:44px; }
</style>
