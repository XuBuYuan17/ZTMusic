<script lang="ts">
  import type { Song, SongId } from '../../types/music.ts'
  import { coverUrl as imageCoverUrl } from '../../utils/image.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { useTrackLike } from '../../composables/useLike.svelte.ts'
  import { toast } from '../../stores/toast.svelte.ts'
  import { highlightParts } from '../../search/highlight.ts'
  import { formatSearchDuration } from '../../search/format.ts'
  import ArtistNames from '../ArtistNames.svelte'
  import Icon from '../ui/Icon.svelte'

  interface ArtistRefish { id?: SongId; name: string }

  let {
    track,
    kind = 'netease',
    keyword = '',
    onPlay,
    onNext,
    onOpenArtist,
  }: {
    track: Song
    kind?: 'netease' | 'bilibili'
    keyword?: string
    onPlay: () => void
    onNext: () => void
    onOpenArtist?: (id: unknown) => void
  } = $props()

  const cover = $derived(track.al?.picUrl || track.picUrl || track.coverUrl || '')
  const coverSrc = $derived(cover ? imageCoverUrl(cover, 400) : '')
  const artists = $derived((track.ar || track.artists || []) as ArtistRefish[])
  const duration = $derived(formatSearchDuration(Number(track.dt || track.durationMs || 0)))
  const sourceLabel = $derived(kind === 'bilibili' ? 'B站' : '网易云')
  const current = $derived(player.id != null && (player.id === track.id || String(player.id) === String(track.id)))
  const playing = $derived(current && player.playing)
  const like = useTrackLike(() => track.id, () => kind === 'netease', (text) => toast.show(text))

  function handlePlay(): void {
    if (current) player.togglePlay()
    else onPlay()
  }
</script>

<section class="sr-best" aria-label="最佳匹配">
  {#if coverSrc}
    <div class="sr-best__glow" aria-hidden="true"><img src={coverSrc} alt="" referrerpolicy="no-referrer" decoding="async" /></div>
  {/if}
  <button type="button" class="sr-best__art" onclick={handlePlay} aria-label={`${playing ? '暂停' : '播放'}：${track.name}`}>
    {#if coverSrc}
      <img src={coverSrc} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <span class="sr-best__ph"><Icon name="music-note" size={24} strokeWidth={1.5} /></span>
    {/if}
    <span class="sr-best__mask" class:playing>
      {#if playing}
        <span class="sr-best__eq" aria-hidden="true"><i></i><i></i><i></i></span>
      {:else}
        <Icon name="play" size={16} fill="currentColor" />
      {/if}
    </span>
  </button>

  <div class="sr-best__meta">
    <div class="sr-best__kicker">
      <span class="sr-best__dot" aria-hidden="true"></span>
      <span>最佳匹配 · 单曲</span>
      <span class="micro-tag">{sourceLabel}</span>
    </div>
    <strong class="sr-best__title" title={track.name}>
      {#each highlightParts(track.name, keyword) as part, index (index)}
        {#if part.match}<mark>{part.text}</mark>{:else}{part.text}{/if}
      {/each}
    </strong>
    <div class="sr-best__sub">
      <span class="sr-best__artist"><ArtistNames artists={artists} {onOpenArtist} /></span>
      <span aria-hidden="true">·</span>
      <span class="sr-best__dur">{duration}</span>
    </div>
  </div>

  <div class="sr-best__actions">
    <button type="button" class="sr-best__play" onclick={handlePlay}>
      <Icon name={playing ? 'pause' : 'play'} size={13} fill="currentColor" />
      <span>{playing ? '暂停' : '播放'}</span>
    </button>
    <button type="button" class="sr-best__next" onclick={onNext}>
      <Icon name="add" size={15} />
      <span>下一首</span>
    </button>
    {#if kind === 'netease'}
      <button
        type="button"
        class="sr-best__like"
        class:liked={like.liked}
        aria-label={like.liked ? '取消收藏' : '收藏'}
        aria-pressed={like.liked}
        disabled={like.busy}
        onclick={() => void like.toggle()}
      >
        <Icon name={like.liked ? 'heart-filled' : 'heart'} size={15} strokeWidth={1.9} />
      </button>
    {/if}
  </div>
</section>

<style>
  .sr-best {
    position: relative;
    isolation: isolate;
    display: flex;
    align-items: center;
    gap: 14px;
    width: 100%;
    min-width: 0;
    min-height: 100px;
    padding: 12px 18px 12px 14px;
    border: 1px solid var(--border);
    border-radius: var(--radius-lg);
    background: var(--bg-elevated);
    overflow: hidden;
  }
  .sr-best__glow { position: absolute; left: -18px; top: 50%; transform: translateY(-50%); z-index: -1; width: 210px; height: 180px; opacity: .22; filter: blur(32px); pointer-events: none; }
  .sr-best__glow img { display: block; width: 100%; height: 100%; object-fit: cover; }
  .sr-best__art { position: relative; flex: none; display: grid; place-items: center; width: 76px; height: 76px; padding: 0; border: 0; border-radius: var(--radius-md); overflow: hidden; background: var(--bg-surface); color: var(--text-tertiary); cursor: pointer; }
  .sr-best__art img { display: block; width: 100%; height: 100%; object-fit: cover; }
  .sr-best__ph { display: grid; place-items: center; width: 100%; height: 100%; }
  .sr-best__mask { position: absolute; inset: 0; display: grid; place-items: center; background: rgba(10, 10, 14, .42); color: #fff; opacity: 0; transition: opacity .16s ease; }
  .sr-best__art:hover .sr-best__mask, .sr-best__art:focus-visible .sr-best__mask, .sr-best__mask.playing { opacity: 1; }
  .sr-best__eq { display: inline-flex; align-items: flex-end; gap: 2px; height: 14px; }
  .sr-best__eq i { width: 3px; height: 9px; border-radius: 2px; background: currentColor; animation: sr-best-bar 650ms ease-in-out infinite alternate; }
  .sr-best__eq i:nth-child(2) { height: 14px; animation-delay: -200ms; }
  .sr-best__eq i:nth-child(3) { height: 7px; animation-delay: -400ms; }
  @keyframes sr-best-bar { from { transform: scaleY(.4); } to { transform: scaleY(1); } }

  .sr-best__meta { flex: 1 1 auto; display: grid; gap: 3px; min-width: 0; }
  .sr-best__kicker { display: flex; align-items: center; gap: 6px; min-width: 0; color: var(--text-secondary); font-size: 11px; line-height: 16px; font-weight: 500; }
  .sr-best__dot { width: 6px; height: 6px; border-radius: 50%; background: var(--accent); flex: none; }
  .sr-best__title { display: block; overflow: hidden; color: var(--text); font-size: 18px; line-height: 24px; font-weight: 700; text-overflow: ellipsis; white-space: nowrap; }
  .sr-best__title mark { padding: 0 3px; border-radius: 3px; background: var(--accent-bg); color: var(--text); font-weight: 700; }
  .sr-best__sub { display: flex; align-items: center; gap: 5px; min-width: 0; overflow: hidden; color: var(--text-secondary); font-size: 13px; line-height: 18px; white-space: nowrap; }
  .sr-best__artist { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
  .sr-best__sub :global(.artist-links) { display: inline-flex; align-items: center; gap: 4px; min-width: 0; max-width: 100%; }
  .sr-best__sub :global(.artist-link) { overflow: hidden; padding: 0; border: 0; background: transparent; color: inherit; font: inherit; text-overflow: ellipsis; white-space: nowrap; cursor: pointer; }
  .sr-best__sub :global(.artist-link:hover) { color: var(--text); }
  .sr-best__sub :global(.artist-sep) { color: var(--text-tertiary); }
  .sr-best__dur { flex: none; color: var(--text-tertiary); font-variant-numeric: tabular-nums; }

  .micro-tag { flex: none; display: inline-flex; align-items: center; height: 16px; padding: 0 5px; border-radius: var(--radius-xs); background: var(--bg-hover); color: var(--text-tertiary); font-size: 10px; line-height: 1; font-weight: 500; white-space: nowrap; }

  .sr-best__actions { flex: none; display: flex; align-items: center; gap: 8px; margin-left: auto; }
  .sr-best__play, .sr-best__next, .sr-best__like { display: inline-flex; align-items: center; justify-content: center; height: 36px; border-radius: 999px; font-size: 12.5px; white-space: nowrap; cursor: pointer; transition: background-color .15s ease, border-color .15s ease, color .15s ease, transform .15s ease; }
  .sr-best__play { gap: 6px; padding: 0 14px; border: 0; background: var(--accent); color: #fff; font-weight: 700; }
  .sr-best__play:hover { filter: brightness(1.06); }
  .sr-best__next { gap: 5px; padding: 0 12px; border: 1px solid var(--border); background: transparent; color: var(--text-secondary); font-weight: 500; }
  .sr-best__next:hover { color: var(--text); background: var(--bg-hover); }
  .sr-best__like { width: 36px; padding: 0; border: 1px solid var(--border); background: transparent; color: var(--text-secondary); }
  .sr-best__like:hover { color: var(--text); background: var(--bg-hover); }
  .sr-best__like.liked { color: var(--accent); }
  .sr-best__like:disabled { opacity: .5; cursor: default; }
  .sr-best button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .sr-best__play:active, .sr-best__next:active { transform: scale(.97); }

  @media (prefers-reduced-motion: reduce) {
    .sr-best__mask, .sr-best__play, .sr-best__next, .sr-best__like { transition: none; }
    .sr-best__eq i { animation: none; }
  }

  :global(html.mobile-runtime) .sr-best { gap: 12px; min-height: 0; padding: 10px 10px 10px 10px; border-radius: var(--radius-md); }
  :global(html.mobile-runtime) .sr-best__art { width: 62px; height: 62px; }
  :global(html.mobile-runtime) .sr-best__title { font-size: 15.5px; line-height: 21px; }
  :global(html.mobile-runtime) .sr-best__sub { font-size: 12px; }
  :global(html.mobile-runtime) .sr-best__play { width: 38px; height: 38px; padding: 0; }
  :global(html.mobile-runtime) .sr-best__play span,
  :global(html.mobile-runtime) .sr-best__next,
  :global(html.mobile-runtime) .sr-best__like { display: none; }
</style>
