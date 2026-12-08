<script lang="ts">
  import { onMount, untrack } from 'svelte'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { DEFAULT_PALETTE, extractPalette, flowColors, sameFlowColors, cssColor, type CoverPalette } from './palette.ts'

  let { cover = '', paused = false }: { cover?: string; paused?: boolean } = $props()
  let palette = $state.raw<CoverPalette>(DEFAULT_PALETTE)
  let layers = $state.raw([flowColors(DEFAULT_PALETTE), flowColors(DEFAULT_PALETTE)])
  let active = $state(0)
  let applied = DEFAULT_PALETTE
  let hidden = $state(false)
  let reduced = $state(false)

  onMount(()=>{
    const media=window.matchMedia('(prefers-reduced-motion: reduce)')
    const update=()=>{hidden=document.hidden;reduced=media.matches}
    update()
    document.addEventListener('visibilitychange',update)
    media.addEventListener('change',update)
    return ()=>{document.removeEventListener('visibilitychange',update);media.removeEventListener('change',update)}
  })
  const paletteUrl = $derived(coverUrl(cover,100))
  $effect(()=>{
    const url=paletteUrl
    let current=true
    if(!url) palette=DEFAULT_PALETTE
    else void extractPalette(url).then(result=>{if(current)palette=result??DEFAULT_PALETTE})
    return ()=>{current=false}
  })
  $effect(()=>{
    const next=palette
    untrack(()=>{
      if(next===applied)return
      applied=next
      const colors=flowColors(next)
      if(sameFlowColors(colors,layers[active]!))return
      const index=1-active
      const updated=[...layers]
      updated[index]=colors
      layers=updated
      active=index
    })
  })
  const moving=$derived(!paused&&!hidden&&!reduced&&playerPresentation.backgroundMotion!=='off')
</script>

<div class="ambient-background" aria-hidden="true" data-ambient-preset="aurora"
  data-ambient-motion={playerPresentation.backgroundMotion} class:paused={!moving} class:instant={reduced||hidden}>
  {#each layers as layer,i}
    <div class="ambient-layer" class:active={active===i}
      style:--base={cssColor(layer.base)}
      style:--c0={layer.fields[0]!.join(',')}
      style:--c1={layer.fields[1]!.join(',')}
      style:--c2={layer.fields[2]!.join(',')}
      style:--c3={layer.fields[3]!.join(',')}
      style:--c4={layer.fields[4]!.join(',')}>
      <div class="ambient-field field-a"></div>
      <div class="ambient-field field-b"></div>
      <div class="ambient-field field-c"></div>
    </div>
  {/each}
  <div class="ambient-veil"></div>
</div>

<style>
  .ambient-background { position:absolute; inset:0; overflow:hidden; pointer-events:none; isolation:isolate; background:#171719; }
  /* Keep the outgoing palette visible during its fade only. Afterwards the
     transparent gradient subtree is hidden, without removing its animation phase. */
  .ambient-layer { position:absolute; inset:0; overflow:hidden; opacity:0; visibility:hidden; transition:opacity 1100ms ease, visibility 0s 1100ms; background:var(--base); }
  .ambient-layer.active { opacity:1; visibility:visible; transition-delay:0s; }
  .instant .ambient-layer { transition:none; }

  /* Rasterize broad gradients once per palette. The overlapping fields move in
     different directions on the compositor; no animated gradient stops or blur. */
  .ambient-field { position:absolute; inset:-24%; pointer-events:none; transform-origin:center; }
  .field-a {
    background:radial-gradient(ellipse 58% 64% at 24% 29%,rgba(var(--c0),.98) 0%,rgba(var(--c0),.75) 30%,rgba(var(--c0),0) 100%),
      radial-gradient(ellipse 53% 61% at 79% 78%,rgba(var(--c1),.97) 0%,rgba(var(--c1),.6) 34%,rgba(var(--c1),0) 100%);
    animation:flow-a 18s cubic-bezier(.42,0,.58,1) infinite alternate;
  }
  .field-b {
    background:radial-gradient(ellipse 55% 58% at 71% 24%,rgba(var(--c2),.92) 0%,rgba(var(--c2),.65) 27%,rgba(var(--c2),0) 100%),
      radial-gradient(ellipse 57% 61% at 24% 78%,rgba(var(--c3),.88) 0%,rgba(var(--c3),.52) 32%,rgba(var(--c3),0) 100%);
    animation:flow-b 23s cubic-bezier(.42,0,.58,1) infinite alternate;
    animation-delay:-8s;
  }
  .field-c {
    background:radial-gradient(ellipse 58% 49% at 48% 52%,rgba(var(--c4),.70) 0%,rgba(var(--c4),.38) 31%,rgba(var(--c4),0) 100%);
    animation:flow-c 27s cubic-bezier(.42,0,.58,1) infinite alternate;
    animation-delay:-14s;
  }
  .ambient-veil { position:absolute; inset:0; background:linear-gradient(120deg,rgba(0,0,0,.02),rgba(0,0,0,.08) 50%,rgba(0,0,0,.23)); pointer-events:none; }
  [data-ambient-motion="full"] .field-a { animation-duration:11s; }
  [data-ambient-motion="full"] .field-b { animation-duration:14s; }
  [data-ambient-motion="full"] .field-c { animation-duration:17s; }
  .paused .ambient-field,.ambient-layer:not(.active) .ambient-field,:global(.surface-transitioning) .ambient-field,:global([data-player-mode-moving]) .ambient-field { animation-play-state:paused !important; }
  @keyframes flow-a {
    0% {transform:translate(-13%,-9%) rotate(-7deg) scale(1.06)}
    48% {transform:translate(2%,12%) rotate(2deg) scale(1.15)}
    100% {transform:translate(15%,-6%) rotate(9deg) scale(1.08)}
  }
  @keyframes flow-b {
    0% {transform:translate(13%,10%) rotate(8deg) scale(1.1)}
    54% {transform:translate(-11%,2%) rotate(-6deg) scale(1.18)}
    100% {transform:translate(-4%,-14%) rotate(-9deg) scale(1.08)}
  }
  @keyframes flow-c {
    0% {transform:translate(-14%,12%) scale(1.12)}
    42% {transform:translate(14%,5%) scale(.98)}
    100% {transform:translate(4%,-13%) scale(1.18)}
  }
  @media (prefers-reduced-motion:reduce) {
    .ambient-layer { transition:none; }
    .ambient-field { animation-play-state:paused !important; }
  }
</style>
