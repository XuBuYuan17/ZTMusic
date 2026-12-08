<script lang="ts">
  import { onMount, untrack } from 'svelte'
  import './foreground.css'
  import { orbCanvas } from './orb-canvas.ts'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { DEFAULT_PALETTE, extractPalette, darkColor, cssColor, type CoverPalette } from './palette.ts'
  import { usesCoverPalette, type BackgroundPreset } from './presets.ts'
  let { cover = '', paused = false }: { cover?: string; paused?: boolean } = $props()
  type Layer = { preset: BackgroundPreset; palette: CoverPalette }
  let palette = $state<CoverPalette>(DEFAULT_PALETTE)
  const initialPreset = untrack(() => playerPresentation.background)
  let layers = $state<Layer[]>([{ preset: initialPreset, palette: DEFAULT_PALETTE },{ preset: initialPreset, palette: DEFAULT_PALETTE }])
  let active = $state(0)
  let instant = $state(true)
  let hidden = $state(false)
  let reduced = $state(false)
  let economical = $state(false)
  onMount(()=>{
    const media=window.matchMedia('(prefers-reduced-motion: reduce)')
    const update=()=>{hidden=document.hidden;reduced=media.matches}
    economical=(navigator.hardwareConcurrency || 8)<=4
    update()
    document.addEventListener('visibilitychange',update)
    media.addEventListener('change',update)
    return ()=>{document.removeEventListener('visibilitychange',update);media.removeEventListener('change',update)}
  })
  const paletteUrl = $derived(usesCoverPalette(playerPresentation.background) ? coverUrl(cover,100) : '')
  $effect(()=>{
    const url=paletteUrl
    let current=true
    if(!url)palette=DEFAULT_PALETTE
    else void extractPalette(url).then(result=>{if(current)palette=result??DEFAULT_PALETTE})
    return ()=>{current=false}
  })
  $effect(()=>{
    const preset = playerPresentation.background
    const next={preset,palette:usesCoverPalette(preset) ? palette : DEFAULT_PALETTE}
    untrack(()=>{
      const previous=layers[active]!
      instant=(previous.preset==='paper') !== (next.preset==='paper') || reduced
      const index=1-active
      layers[index]=next
      active=index
    })
  })
  const moving=$derived(!paused&&!hidden&&!reduced&&!economical&&playerPresentation.backgroundMotion!=='off')
  function shade(p: CoverPalette,index: number,cap=105){return cssColor(darkColor(p.colors[index%p.colors.length]!,cap))}
</script>

<div class="ambient-background" aria-hidden="true" data-ambient-preset={playerPresentation.background}
  data-ambient-motion={playerPresentation.backgroundMotion} class:instant class:paused={!moving}>
  {#each layers as layer,i}
    <div class="ambient-layer" class:active={active===i} data-preset={layer.preset}
      style:--c0={shade(layer.palette,0)} style:--c1={shade(layer.palette,1)} style:--c2={shade(layer.palette,2)} style:--c3={shade(layer.palette,3,46)}
      style:--texture={layer.palette.texture ? 'url("'+layer.palette.texture+'")' : 'none'}>
      {#if layer.preset === 'orb'}
        <canvas class="orb-canvas" aria-hidden="true" use:orbCanvas={{palette:layer.palette,moving:moving&&active===i,motion:playerPresentation.backgroundMotion}}></canvas>
      {:else}
        <div class="ambient-field"></div>
        <div class="ambient-field second"></div>
      {/if}
    </div>
  {/each}
</div>

<style>
  .ambient-background { position:absolute; inset:0; overflow:hidden; pointer-events:none; isolation:isolate; background:#171719; }
  .ambient-layer { position:absolute; inset:0; overflow:hidden; opacity:0; transition:opacity 760ms ease; background:#171719; }
  .ambient-layer.active { opacity:1; }
  .instant .ambient-layer { transition:none; }
  .ambient-field { position:absolute; inset:-18%; pointer-events:none; }
  [data-preset="aurora"] { background:var(--c3); }
  [data-preset="aurora"] .ambient-field { background:radial-gradient(ellipse at 20% 20%,var(--c0),transparent 58%),radial-gradient(ellipse at 85% 75%,var(--c1),transparent 64%); animation:ambient-drift 26s ease-in-out infinite alternate; }
  [data-preset="aurora"] .second { background:radial-gradient(ellipse at 28% 85%,var(--c2),transparent 59%); animation-direction:alternate-reverse; animation-duration:32s; }
  [data-preset="cinema"] { background:var(--c3); }
  [data-preset="cinema"] .ambient-field { inset:0; background-image:linear-gradient(90deg,rgba(0,0,0,.67),rgba(0,0,0,.72)),var(--texture); background-position:center; background-size:cover; }
  [data-preset="cinema"] .second { display:none; }
  [data-preset="paper"] { background:#f0eadf; }
  [data-preset="paper"] .ambient-field { inset:0; background:radial-gradient(ellipse at 0% 0%,#fcf8ef,transparent 75%),radial-gradient(ellipse at 90% 95%,#e0d5c2,transparent 85%); }
  [data-preset="paper"] .second { background-image:radial-gradient(circle,#776952 0.35px,transparent .6px); background-size:5px 5px; opacity:.09; }
  [data-preset="spotlight"] { background:#101012; }
  [data-preset="spotlight"] .ambient-field { inset:0; background:radial-gradient(ellipse at 27% 45%,var(--c0),transparent 65%); }
  [data-preset="spotlight"] .second { display:none; }
  [data-preset="atmosphere"] { background:var(--c3); }
  [data-preset="atmosphere"] .ambient-field { background:radial-gradient(ellipse at 50% 60%,var(--c2),transparent 64%),linear-gradient(135deg,var(--c0),var(--c3)); animation:ambient-breathe 30s ease-in-out infinite alternate; }
  [data-preset="atmosphere"] .second { background:radial-gradient(ellipse at 80% 15%,var(--c1),transparent 68%); animation:ambient-drift 38s ease-in-out infinite alternate-reverse; }
  [data-preset="orb"] { background:radial-gradient(circle at 32% 44%,var(--c0),transparent 48%),radial-gradient(circle at 70% 60%,var(--c1),transparent 48%),var(--c3); }
  .orb-canvas { position:absolute; inset:0; width:100%; height:100%; pointer-events:none; }
  [data-preset="minimal"] { background:#101012; }
  [data-preset="minimal"] .ambient-field { display:none; }
  [data-ambient-motion="full"] [data-preset="aurora"] .ambient-field,[data-ambient-motion="full"] [data-preset="atmosphere"] .ambient-field { animation-duration:16s; }
  .paused .ambient-field,.ambient-layer:not(.active) .ambient-field,:global(.surface-transitioning) .ambient-field,:global([data-player-mode-moving]) .ambient-field { animation-play-state:paused !important; }
  @keyframes ambient-drift { from {transform:translate(-3%,-3%) scale(1.02)} to {transform:translate(5%,4%) scale(1.13)} }
  @keyframes ambient-breathe { from {transform:scale(1.01);opacity:.7} to {transform:scale(1.15);opacity:1} }
  @media (prefers-reduced-motion:reduce) { .ambient-layer { transition:none; } .ambient-field { animation:none !important; } }
</style>
