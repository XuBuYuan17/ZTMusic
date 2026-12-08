<script lang="ts">
  import { onMount } from 'svelte'
  import type { CardBackdropMode } from '../../stores/card-backdrop.svelte.ts'
  import PlayerBackground from '../../player-background/PlayerBackground.svelte'

  let { mode, image = '', html = '', active = true, playing = false, cover = '' }: {
    mode: CardBackdropMode; image?: string; html?: string; active?: boolean; playing?: boolean; cover?: string
  } = $props()
  let root: HTMLDivElement
  let visible = $state(false)
  let hidden = $state(true)
  let reduced = $state(true)
  const peaks = [34,58,82,46,94,70,88,42,96,64,78,38,86,54,72,32]
  const enabled = $derived(active && visible && !hidden)
  const moving = $derived(enabled && playing && !reduced)

  onMount(() => {
    const media = matchMedia('(prefers-reduced-motion: reduce)')
    const update = () => { hidden = document.hidden; reduced = media.matches }
    update()
    document.addEventListener('visibilitychange', update)
    media.addEventListener('change', update)
    const observer = typeof IntersectionObserver === 'undefined' ? null : new IntersectionObserver(([entry]) => {
      visible = Boolean(entry?.isIntersecting)
    })
    if (observer) observer.observe(root)
    else visible = true
    return () => {
      observer?.disconnect()
      document.removeEventListener('visibilitychange', update)
      media.removeEventListener('change', update)
    }
  })
</script>

<div class="profile-visual" bind:this={root} aria-hidden="true" data-visual-mode={mode} data-moving={moving}>
  {#if mode === 'spectrum'}
    <div class="profile-spectrum" class:moving>
      {#each peaks as peak, i}
        <span style:--peak={peak / 100} style:--duration={`${850 + i % 5 * 160}ms`} style:--delay={`${-i * 90}ms`}></span>
      {/each}
    </div>
  {:else if mode === 'ambient'}
    {#if enabled}<PlayerBackground {cover} paused={!moving} />{/if}
  {:else if html && enabled && !reduced}
    <!-- Preserve the existing user-authored HTML sandbox; do not expose player data or IPC. -->
    <iframe title="自定义背景" tabindex="-1" sandbox="allow-scripts" referrerpolicy="no-referrer" srcdoc={html}></iframe>
  {:else if image}
    {#key image}
      <img src={image} alt="" decoding="async" referrerpolicy="no-referrer"
        onerror={(event) => event.currentTarget.setAttribute('hidden', '')} />
    {/key}
  {/if}
</div>

<style>
  .profile-visual { position: absolute; inset: 0; overflow: hidden; pointer-events: none; }
  .profile-visual img, .profile-visual iframe { width: 100%; height: 100%; object-fit: cover; border: 0; }
  .profile-spectrum {
    position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; gap: 6px;
    background: radial-gradient(ellipse at center, var(--accent-bg), transparent 72%);
  }
  .profile-spectrum span {
    flex: 0 1 5px; height: 72px; border-radius: 999px;
    background: linear-gradient(180deg, var(--accent), color-mix(in srgb, var(--accent) 35%, var(--text-secondary)));
    transform: scaleY(.16); opacity: .8; transform-origin: center;
    animation: profile-spectrum var(--duration) var(--ease-in-out) var(--delay) infinite alternate paused;
  }
  .profile-spectrum.moving span { animation-play-state: running; }
  @keyframes profile-spectrum { from { transform: scaleY(.16); } to { transform: scaleY(var(--peak)); } }
  @media (prefers-reduced-motion: reduce) { .profile-spectrum span { animation: none; } }
</style>
