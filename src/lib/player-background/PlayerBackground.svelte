<script lang="ts">
  import { onMount, untrack } from 'svelte'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { DEFAULT_PALETTE, extractPalette, flowColors, sameFlowColors, liquidColors, sameLiquidColors, cssColor, type CoverPalette, type LiquidColors } from './palette.ts'

  let { cover = '', paused = false, liquid = false }: { cover?: string; paused?: boolean; liquid?: boolean } = $props()
  interface BackgroundLayer { flow: ReturnType<typeof flowColors>; liquid: LiquidColors }
  const initialLayer = (): BackgroundLayer => ({ flow: flowColors(DEFAULT_PALETTE), liquid: liquidColors(DEFAULT_PALETTE) })
  let palette = $state.raw<CoverPalette>(DEFAULT_PALETTE)
  let layers = $state.raw<BackgroundLayer[]>([initialLayer(), initialLayer()])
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
      const flow=flowColors(next), liquidLayer=liquidColors(next)
      if(sameFlowColors(flow,layers[active]!.flow)&&sameLiquidColors(liquidLayer,layers[active]!.liquid))return
      const index=1-active
      const updated=[...layers]
      updated[index]={ flow, liquid: liquidLayer }
      layers=updated
      active=index
    })
  })
  const moving=$derived(!paused&&!hidden&&!reduced&&playerPresentation.backgroundMotion!=='off')
</script>

<div class="ambient-background" class:liquid aria-hidden="true" data-ambient-preset="aurora"
  data-ambient-motion={playerPresentation.backgroundMotion} class:paused={!moving} class:instant={reduced||hidden}>
  {#each layers as layer,i}
    <div class="ambient-layer" class:active={active===i}
      style:--base={cssColor(layer.flow.base)}
      style:--c0={layer.flow.fields[0]!.join(',')}
      style:--c1={layer.flow.fields[1]!.join(',')}
      style:--c2={layer.flow.fields[2]!.join(',')}
      style:--c3={layer.flow.fields[3]!.join(',')}
      style:--c4={layer.flow.fields[4]!.join(',')}
      style:--l0={layer.liquid.blobs[0].join(',')}
      style:--l1={layer.liquid.blobs[1].join(',')}
      style:--l2={layer.liquid.blobs[2].join(',')}>
      {#if liquid}
        <div class="liquid-blob liquid-blob--a"></div>
        <div class="liquid-blob liquid-blob--b"></div>
        <div class="liquid-blob liquid-blob--c"></div>
        <div class="liquid-grain"></div>
      {:else}
        <div class="ambient-field field-a"></div>
        <div class="ambient-field field-b"></div>
        <div class="ambient-field field-c"></div>
        <div class="ambient-sheen"></div>
      {/if}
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

  /* Living liquid field: three oversized saturated blobs drifting on slow orbits. */
  .liquid { background:#070709; }
  .liquid-blob { position:absolute; border-radius:50%; pointer-events:none; background:radial-gradient(circle, rgba(var(--l0), 1) 0%, rgba(var(--l0), .72) 34%, rgba(var(--l0), 0) 72%); opacity:.42; will-change:transform; }
  .liquid-blob--a { top:-16%; left:-12%; width:min(640px, 74vw); height:min(640px, 74vw); background-image:radial-gradient(circle, rgba(var(--l0), 1) 0%, rgba(var(--l0), .72) 34%, rgba(var(--l0), 0) 72%); animation:liquid-orbit-a 18s ease-in-out infinite; }
  .liquid-blob--b { right:-12%; bottom:-18%; width:min(700px, 80vw); height:min(700px, 80vw); background-image:radial-gradient(circle, rgba(var(--l1), 1) 0%, rgba(var(--l1), .68) 34%, rgba(var(--l1), 0) 72%); opacity:.36; animation:liquid-orbit-b 22s ease-in-out infinite; }
  .liquid-blob--c { top:24%; left:32%; width:min(540px, 62vw); height:min(540px, 62vw); background-image:radial-gradient(circle, rgba(var(--l2), 1) 0%, rgba(var(--l2), .66) 34%, rgba(var(--l2), 0) 72%); opacity:.34; animation:liquid-orbit-c 26s ease-in-out infinite; }
  .liquid-grain { position:absolute; inset:0; pointer-events:none; opacity:.04; background-image:url("data:image/svg+xml,%3Csvg viewBox='0 0 200 200' xmlns='http://www.w3.org/2000/svg'%3E%3Cfilter id='n'%3E%3CfeTurbulence type='fractalNoise' baseFrequency='0.82' numOctaves='2' stitchTiles='stitch'/%3E%3C/filter%3E%3Crect width='100%25' height='100%25' filter='url(%23n)'/%3E%3C/svg%3E"); background-size:180px 180px; }
  .liquid .ambient-veil { background:radial-gradient(ellipse at 50% 45%,rgba(0,0,0,.08) 0%,rgba(5,5,8,.52) 100%),linear-gradient(180deg,rgba(0,0,0,.14),transparent 34%,rgba(0,0,0,.24)); }
  @keyframes liquid-orbit-a { 0%,100% { transform:translate(0%,0%) scale(1) rotate(0deg); } 33% { transform:translate(10%,-8%) scale(1.14) rotate(8deg); } 66% { transform:translate(-6%,9%) scale(.96) rotate(-6deg); } }
  @keyframes liquid-orbit-b { 0%,100% { transform:translate(0%,0%) scale(1.06) rotate(0deg); } 40% { transform:translate(-11%,7%) scale(.94) rotate(-10deg); } 75% { transform:translate(7%,-9%) scale(1.12) rotate(6deg); } }
  @keyframes liquid-orbit-c { 0%,100% { transform:translate(0%,0%) scale(1); } 50% { transform:translate(6%,10%) scale(1.18); } }
  .paused .liquid-blob, .ambient-layer:not(.active) .liquid-blob, :global([data-player-mode-moving]) .liquid-blob { animation-play-state:paused !important; }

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
  /* Vinyl-theme conic sheen: compositor-only rotation, dormant outside vinyl mode. */
  .ambient-sheen {
    position:absolute; left:50%; top:44%; width:150vmax; height:150vmax; pointer-events:none; opacity:0;
    background:conic-gradient(from 0deg at 50% 50%,
      rgba(255,255,255,.01) 0turn, rgba(var(--c0),.26) .12turn, rgba(255,255,255,.01) .25turn,
      rgba(255,255,255,.01) .5turn, rgba(var(--c2),.26) .62turn, rgba(255,255,255,.01) .75turn,
      rgba(255,255,255,.01) 1turn);
    transform:translate(-50%,-50%) rotate(0deg);
    transition:opacity 450ms ease;
  }
  /* 动画只在黑胶主题下声明：paused 的动画照样建层（实测 150vmax 见方 ≈23MB 常驻贴图） */
  :global(.vinyl-theme) .ambient-sheen,
  :global(.player-morph.has-vinyl-theme) .ambient-sheen { opacity:1; animation:vinyl-sheen 28s linear infinite; }
  /* Darkroom radial vignette keeps lyrics legible without dynamic blur. */
  .ambient-veil {
    position:absolute; inset:0; pointer-events:none;
    background:radial-gradient(circle at 50% 44%,rgba(10,10,15,.08) 16%,rgba(6,6,10,.54) 100%),
      linear-gradient(120deg,rgba(0,0,0,.02),rgba(0,0,0,.08) 50%,rgba(0,0,0,.23));
  }
  /* Mobile light theme keeps the sheet's var(--bg) foundation so opening/closing
     never jumps between white and black, while preserving invert(1) text contrast. */
  :global(html.mobile-runtime[data-theme="light"] .ly-fullscreen) .ambient-background,
  :global(html.mobile-runtime[data-theme="light"] .ly-fullscreen) .ambient-layer { background:transparent; }
  :global(html.mobile-runtime[data-theme="light"] .ly-fullscreen) .ambient-layer.active { opacity:.52; }
  :global(html.mobile-runtime[data-theme="light"] .ly-fullscreen) .ambient-veil {
    background:radial-gradient(ellipse at 50% 40%,rgba(248,250,255,.44) 0%,rgba(248,250,255,.1) 48%,rgba(20,32,54,.14) 100%),
      linear-gradient(180deg,rgba(255,255,255,.2) 0%,rgba(255,255,255,0) 30%,rgba(20,32,54,.12) 100%);
  }
  :global(html.mobile-runtime[data-theme="light"] .ly-fullscreen .vinyl-theme) .ambient-sheen { opacity:.4; }

  [data-ambient-motion="full"] .field-a { animation-duration:11s; }
  [data-ambient-motion="full"] .field-b { animation-duration:14s; }
  [data-ambient-motion="full"] .field-c { animation-duration:17s; }
  [data-ambient-motion="full"] .ambient-sheen { animation-duration:18s; }
  .paused .ambient-field,.ambient-layer:not(.active) .ambient-field,:global([data-player-mode-moving]) .ambient-field,
  .paused .ambient-sheen,.ambient-layer:not(.active) .ambient-sheen,:global([data-player-mode-moving]) .ambient-sheen { animation-play-state:paused !important; }
  /* Android WebView: 大面积渐变场持续动画会占满 GPU 填充率；移动端保留静态渐变。 */
  :global(html.mobile-runtime) .ambient-field,
  :global(html.mobile-runtime) .ambient-sheen,
  :global(html.mobile-runtime) .liquid-blob { animation: none !important; }
  /* Android Chrome keeps paused gradient animations on compositor layers, and
     the clipped mobile sheet flickers between frames while they remain active.
     Drop the animations for the sheet transition instead of only pausing them. */
  :global(.surface-transitioning) .ambient-field,
  :global(.surface-transitioning) .ambient-sheen,
  :global(.surface-transitioning) .liquid-blob { animation: none !important; }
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
  @keyframes vinyl-sheen {
    from {transform:translate(-50%,-50%) rotate(0deg)}
    to {transform:translate(-50%,-50%) rotate(360deg)}
  }
  @media (prefers-reduced-motion:reduce) {
    .ambient-layer, .ambient-sheen { transition:none; }
    .ambient-field, .ambient-sheen, .liquid-blob { animation-play-state:paused !important; }
  }
</style>
