<script lang="ts">
  import { BACKGROUND_MOTION } from './presets.ts'
  import { playerPresentation, setPlayerBackgroundMotion } from '../stores/player-presentation.svelte.ts'
</script>

<section class="background-settings" aria-label="歌词页背景动效">
  <h3>背景动效</h3>
  <div class="background-motion" role="group" aria-label="背景动效">
    {#each BACKGROUND_MOTION as option}
      <button type="button" aria-pressed={playerPresentation.backgroundMotion===option.value}
        data-background-motion-choice={option.value} onclick={()=>setPlayerBackgroundMotion(option.value)}>{option.label}</button>
    {/each}
  </div>
</section>

<style>
  .background-settings { padding:12px 14px 16px; display:grid; gap:10px; color:var(--text); border-top:1px solid var(--border); }
  h3 { margin:0; font-size:12px; font-weight:500; color:var(--text-secondary); }
  .background-motion { display:grid; grid-template-columns:repeat(3,1fr); gap:5px; }
  .background-motion button { min-height:36px; border:1px solid var(--border); border-radius:var(--radius-sm); color:inherit; background:transparent; font-size:12px; }
  .background-motion button[aria-pressed="true"] { border-color:var(--accent); background:var(--bg-hover); }
</style>
