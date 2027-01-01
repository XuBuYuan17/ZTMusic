<script lang="ts">
  import { progressiveCover } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let {
    title = '',
    meta = '',
    cover = '',
    onSelect,
    onPlay,
  }: {
    title?: string
    meta?: string
    cover?: string
    onSelect?: () => void
    onPlay?: () => void
  } = $props()

  // 图片失败只隐藏图片，占位框还在，网格高度不会跳
  function hideBrokenImage(event: Event): void {
    const image = event.currentTarget
    if (image instanceof HTMLElement) image.style.visibility = 'hidden'
  }
</script>

<article class="clean-card">
  <div class="clean-cover-box">
    <button type="button" class="clean-cover-open" data-motion="card" aria-label={`打开 ${title}`} onclick={() => onSelect?.()}>
      {#if cover}<img use:progressiveCover={{ source: cover, size: 360 }} alt="" onerror={hideBrokenImage} loading="lazy" referrerpolicy="no-referrer" decoding="async" />{:else}<span class="clean-cover-placeholder">♪</span>{/if}
    </button>
    {#if onPlay}
      <button type="button" class="clean-play-fab" aria-label={`播放 ${title}`}
        onclick={(event) => { event.stopPropagation(); onPlay?.() }}>
        <Icon name="play" size={13} fill="currentColor" />
      </button>
    {/if}
  </div>
  <button type="button" class="clean-card-open" onclick={() => onSelect?.()}>
    <strong>{title}</strong>
    {#if meta}<em>{meta}</em>{/if}
  </button>
</article>

<style>
  .clean-card { display: flex; flex-direction: column; min-width: 0; contain: layout style; animation: clean-card-in 0.36s cubic-bezier(0.22, 1, 0.36, 1) both; }
  .clean-card:nth-child(2) { animation-delay: 35ms; }
  .clean-card:nth-child(3) { animation-delay: 70ms; }
  .clean-card:nth-child(4) { animation-delay: 105ms; }
  .clean-card:nth-child(5) { animation-delay: 140ms; }
  .clean-card:nth-child(6) { animation-delay: 175ms; }
  @keyframes clean-card-in { from { opacity: 0; transform: translateY(10px); } }
  .clean-cover-box {
    position: relative; width: 100%; aspect-ratio: 1 / 1; overflow: hidden;
    border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated);
    box-shadow: 0 1px 2px rgba(20, 20, 22, 0.05);
    transition: transform 0.26s cubic-bezier(0.22, 1, 0.36, 1), box-shadow 0.26s ease, border-color 0.26s ease;
  }
  .clean-cover-open {
    position: absolute; inset: 0; display: block; width: 100%; height: 100%; padding: 0;
    border: 0; border-radius: inherit; background: transparent; cursor: pointer;
  }
  .clean-cover-open :global(img), .clean-cover-open :global(.clean-cover-placeholder) {
    display: block; width: 100%; height: 100%; object-fit: cover;
    transition: transform 0.4s cubic-bezier(0.22, 1, 0.36, 1);
  }
  .clean-cover-open :global(.clean-cover-placeholder) {
    display: grid; place-items: center; background: var(--bg-layer); color: var(--text-tertiary); font-size: 22px;
  }
  .clean-cover-open:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: inherit; }

  .clean-card-open {
    display: block; width: 100%; margin-top: 9px; padding: 0; border: 0;
    background: transparent; color: inherit; font: inherit; text-align: left; cursor: pointer;
  }
  .clean-card-open strong {
    display: -webkit-box; overflow: hidden; color: var(--text);
    font-size: 13px; font-weight: 500; line-height: 1.35;
    -webkit-line-clamp: 2; line-clamp: 2; -webkit-box-orient: vertical;
  }
  .clean-card-open em {
    display: block; margin-top: 2px; overflow: hidden; color: var(--text-secondary);
    font-size: 11.5px; font-style: normal; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap;
  }
  .clean-card-open:hover strong { color: var(--accent); }
  .clean-card-open:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--radius-xs); }

  .clean-play-fab {
    position: absolute; right: 8px; bottom: 8px; z-index: 2; width: 32px; height: 32px; padding: 0;
    display: inline-flex; align-items: center; justify-content: center; cursor: pointer;
    border: 1px solid rgba(255, 255, 255, 0.24); border-radius: 50%;
    background: rgba(18, 18, 22, 0.68); backdrop-filter: blur(12px); -webkit-backdrop-filter: blur(12px);
    color: #ffffff; opacity: 0; transform: translateY(5px) scale(0.92);
    transition: opacity 0.2s ease, transform 0.24s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.15s ease, border-color 0.15s ease;
  }
  .clean-play-fab:hover { background: var(--accent); border-color: var(--accent); }
  :global(html.mobile-runtime) .clean-play-fab { background: rgba(18, 18, 22, 0.82); backdrop-filter: none; -webkit-backdrop-filter: none; }
  .clean-play-fab:focus-visible { outline: 2px solid #ffffff; outline-offset: 2px; }

  @media (hover: hover) and (pointer: fine) {
    .clean-card:hover .clean-cover-box { transform: translateY(-3px); border-color: var(--border-strong); box-shadow: 0 10px 24px rgba(20, 20, 22, 0.12); }
    .clean-card:hover .clean-cover-open :global(img) { transform: scale(1.04); }
    .clean-card:hover .clean-play-fab { opacity: 1; transform: translateY(0) scale(1); }
  }

  :global(.clean-grid-6.is-mobile) .clean-play-fab { display: none; }
  :global(.clean-grid-6.is-mobile) .clean-cover-box { aspect-ratio: 4 / 5; }

  @media (prefers-reduced-motion: reduce) {
    .clean-card { animation: none; }
    .clean-cover-box, .clean-cover-open :global(img), .clean-card-open strong, .clean-play-fab { transition: none; }
    .clean-card:hover .clean-cover-box, .clean-card:hover .clean-cover-open :global(img), .clean-card:hover .clean-play-fab { transform: none; }
  }
</style>