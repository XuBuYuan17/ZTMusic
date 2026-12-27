<script lang="ts">
  import type { Snippet } from 'svelte'
  import { coverUrl } from '../utils/image.ts'
  import BackButton from './ui/BackButton.svelte'
  import Icon from './ui/Icon.svelte'

  let {
    title,
    kicker,
    statusLabel,
    posterSource = '',
    fallbackIcon = 'music',
    tone = 'neutral',
    meta,
    metaText = '',
    actions,
    onBack,
    compact = false,
  }: {
    title: string
    kicker: string
    statusLabel?: string
    count: number | string
    posterSource?: string
    fallbackIcon?: string
    tone?: 'neutral' | 'liked' | 'recent' | 'cloud' | 'playlist'
    meta?: Snippet
    metaText?: string
    actions?: Snippet
    onBack?: () => void
    compact?: boolean
  } = $props()

  const posterUrl = $derived.by(() => {
    const source = posterSource.trim()
    if (!source) return ''
    return /^https?:\/\//i.test(source) ? coverUrl(source, 720) : source
  })
  const posterBlurUrl = $derived.by(() => {
    const source = posterSource.trim()
    if (!source) return ''
    return /^https?:\/\//i.test(source) ? coverUrl(source, 96) : source
  })
</script>

<section class="editorial-hero collection-hero" class:editorial-hero--compact={compact} class:has-art={Boolean(posterUrl)} class:collection-hero--liked={tone === 'liked'} class:collection-hero--recent={tone === 'recent'} class:collection-hero--cloud={tone === 'cloud'} class:collection-hero--playlist={tone === 'playlist'} aria-label={title}>
  <div class="editorial-poster" aria-hidden="true">
    {#if posterUrl}
      {#key posterUrl}
        <img class="editorial-hero-bg active" src={posterBlurUrl} alt="" referrerpolicy="no-referrer" decoding="async" />
      {/key}
    {:else}
      <div class="collection-hero__fallback" class:collection-hero__fallback--liked={tone === 'liked'} class:collection-hero__fallback--recent={tone === 'recent'} class:collection-hero__fallback--cloud={tone === 'cloud'} class:collection-hero__fallback--playlist={tone === 'playlist'}>
        <Icon name={fallbackIcon} size={220} strokeWidth={1} />
      </div>
    {/if}
  </div>

  <div class="editorial-back">
    <BackButton tone="overlay" label="返回" onclick={() => onBack?.()} />
  </div>

  <div class="editorial-inner">
    <div class="editorial-cover">
      {#if posterUrl}
        {#key posterUrl}
          <img class="editorial-cover-img active" src={posterUrl} alt="" referrerpolicy="no-referrer" fetchpriority="high" decoding="async" />
        {/key}
      {:else}
        <div class="editorial-cover-empty"><Icon name={fallbackIcon} size={56} strokeWidth={1.4} /></div>
      {/if}
    </div>
    <div class="editorial-info">
      <div class="editorial-tag">{statusLabel || kicker}</div>
      <h1 class="editorial-title">{title}</h1>
      <p class="editorial-meta">
        {#if meta}{@render meta()}{:else}{metaText}{/if}
      </p>
      {#if actions}
        <div class="editorial-actions collection-hero__actions">
          {@render actions()}
        </div>
      {/if}
    </div>
  </div>
</section>

<style>
  .collection-hero__fallback {
    position: absolute;
    inset: 0;
    display: grid;
    place-items: center;
    background:
      radial-gradient(120% 150% at 18% 12%, rgba(255, 255, 255, .16), transparent 52%),
      linear-gradient(140deg, #2c3038, #15161a 72%);
    color: rgba(255, 255, 255, .2);
  }

  .collection-hero__fallback :global(svg) {
    width: clamp(160px, 24vw, 240px);
    height: auto;
  }

  .collection-hero__fallback--liked {
    background:
      radial-gradient(120% 150% at 22% 10%, rgba(255, 255, 255, .22), transparent 48%),
      linear-gradient(140deg, #bd2548, #6d1633 58%, #2b121c 100%);
  }

  .collection-hero__fallback--recent {
    background:
      radial-gradient(120% 150% at 18% 8%, rgba(137, 180, 250, .22), transparent 50%),
      linear-gradient(140deg, #28354d, #1b2230 62%, #12151c 100%);
  }

  .collection-hero__fallback--cloud {
    background:
      radial-gradient(120% 150% at 20% 10%, rgba(103, 212, 255, .22), transparent 50%),
      linear-gradient(140deg, #1b4a66, #173246 62%, #101920 100%);
  }

  .collection-hero__fallback--playlist {
    background:
      radial-gradient(120% 150% at 18% 8%, rgba(255, 255, 255, .18), transparent 50%),
      linear-gradient(140deg, #33363d, #1a1c20 68%, #111214 100%);
  }
</style>