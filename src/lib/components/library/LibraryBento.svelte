<script lang="ts">
  import Icon from '../ui/Icon.svelte'
  import LikedCoverFalls from '../LikedCoverFalls.svelte'

  export interface DailySlotView { date: string; label: string; has: boolean }

  let {
    likedCount, likedBusy, likedCovers, onOpenLiked, onPlayLiked,
    cloudCountLabel, cloudCapacity, onNavigate,
    dailyDatesCount, dailySelectedSlot, dailySelectedCount, dailyLoading,
    statsValue, statsUnit, weekPlayTotal,
  }: {
    likedCount: string
    likedBusy: boolean
    likedCovers: string[]
    onOpenLiked: () => void
    onPlayLiked: () => void
    cloudCountLabel: string
    cloudCapacity: string
    cloudProgress?: number
    cloudLatest?: { name: string; quality: string } | null
    onNavigate?: (view: string) => void
    dailyDatesCount: number
    dailySlots?: DailySlotView[]
    dailySelectedDate?: string
    dailySelectedSlot: DailySlotView | null
    dailySelectedCount: number | undefined
    dailyLoading: boolean
    onSelectDaily?: (date: string) => void
    statsValue: string
    statsUnit: string
    weekPlayTotal: number
    weekly?: unknown[]
    weeklyBars?: number[]
    statsSelectedDay?: number
    statsSelected?: unknown
    onSelectStatsDay?: (index: number) => void
  } = $props()

  const cloudSub = $derived(cloudCapacity ? `我的上传 · 已用 ${cloudCapacity}` : '我的上传')
  const dailySub = $derived(dailyLoading
    ? '正在读取曲目…'
    : dailyDatesCount
      ? `${dailySelectedSlot?.label ?? '最近'} · ${dailySelectedCount ?? 0} 首`
      : '暂无可回看的推荐')
</script>

<div class="library-hero">
  <section class="library-feature" aria-label="我喜欢的音乐">
    <div class="library-feature__copy">
      <span class="library-feature__eyebrow">为你收藏</span>
      <h2>我喜欢的音乐</h2>
      <p class="library-feature__count">{likedCount} 首歌曲</p>
      <p class="library-feature__desc">收藏的每一首歌，都在这里安静地等你。</p>
      <div class="library-feature__actions">
        <button type="button" class="library-feature__play" disabled={likedBusy} onclick={onPlayLiked}>
          {#if likedBusy}<span class="library-favorite__spinner" aria-hidden="true"></span>{:else}<Icon name="play" size={14} fill="currentColor" />{/if}
          <span>播放</span>
        </button>
        <button type="button" class="library-feature__open" onclick={onOpenLiked}>打开歌单</button>
      </div>
    </div>
    <div class="library-feature__art">
      <span class="library-feature__ghost library-feature__ghost--a" aria-hidden="true"></span>
      <span class="library-feature__ghost library-feature__ghost--b" aria-hidden="true"></span>
      <div class="library-favorite" data-motion="card" data-card-id="liked">
        <div class="library-mosaic" aria-hidden="true">
          <LikedCoverFalls covers={likedCovers} threeColumns />
        </div>
        <button type="button" class="library-favorite__open" aria-label={`打开我喜欢的音乐，${likedCount} 首歌曲`} onclick={onOpenLiked}></button>
      </div>
    </div>
  </section>

  <div class="library-widgets" aria-label="快捷入口">
    <button class="library-widget" type="button" onclick={() => onNavigate?.('cloud')}>
      <span class="library-widget__head"><span class="library-widget__icon"><Icon name="cloud" size={16} fill="none" strokeWidth={1.7} /></span><strong>网易云云盘</strong><span class="library-widget__arrow" aria-hidden="true">›</span></span>
      <span class="library-widget__value"><b>{cloudCountLabel}</b><small>首</small></span>
      <span class="library-widget__sub">{cloudSub}</span>
    </button>
    <button class="library-widget" type="button" onclick={() => onNavigate?.('dailyHistory')}>
      <span class="library-widget__head"><span class="library-widget__icon"><Icon name="calendar" size={16} fill="none" strokeWidth={1.6} /></span><strong>历史日推</strong><span class="library-widget__arrow" aria-hidden="true">›</span></span>
      <span class="library-widget__value"><b>{dailyDatesCount || '—'}</b><small>天</small></span>
      <span class="library-widget__sub">{dailySub}</span>
    </button>
    <button class="library-widget" type="button" onclick={() => onNavigate?.('listeningStats')}>
      <span class="library-widget__head"><span class="library-widget__icon"><Icon name="audio-quality" size={16} /></span><strong>听歌统计</strong><span class="library-widget__arrow" aria-hidden="true">›</span></span>
      <span class="library-widget__value"><b>{statsValue}</b><small>{statsUnit}</small></span>
      <span class="library-widget__sub">近 7 天 {weekPlayTotal} 次播放</span>
    </button>
  </div>
</div>

<style>
  .library-hero { display: grid; gap: 14px; min-width: 0; }

  .library-feature { position: relative; display: flex; align-items: center; justify-content: space-between; gap: 28px; min-height: 224px; padding: 26px 34px; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-xl); background: radial-gradient(120% 150% at 88% 0%, color-mix(in srgb, var(--accent) 15%, transparent), transparent 56%), linear-gradient(180deg, rgba(255, 255, 255, .035), rgba(255, 255, 255, 0) 46%), var(--bg-elevated); box-shadow: var(--shadow-sm), inset 0 1px 0 rgba(255, 255, 255, .04); }
  :global([data-theme="light"]) .library-feature { box-shadow: var(--shadow-sm), inset 0 1px 0 rgba(255, 255, 255, .7); }
  .library-feature__copy { min-width: 0; display: grid; justify-items: start; gap: 5px; }
  .library-feature__eyebrow { color: var(--accent); font-size: 12px; font-weight: 700; letter-spacing: .08em; }
  .library-feature__copy h2 { margin: 0; color: var(--text); font-size: clamp(28px, 3.2vw, 38px); font-weight: 700; line-height: 1.12; letter-spacing: 0; }
  .library-feature__count { margin: 0; color: var(--text-secondary); font-size: 14px; font-variant-numeric: tabular-nums; }
  .library-feature__desc { margin: 2px 0 0; color: var(--text-tertiary); font-size: 13px; line-height: 1.55; }
  .library-feature__actions { display: flex; align-items: center; flex-wrap: wrap; gap: 10px; margin-top: 12px; }
  .library-feature__play, .library-feature__open { display: inline-flex; align-items: center; justify-content: center; gap: 6px; height: 38px; padding: 0 18px; border-radius: 999px; font: inherit; font-size: 13px; font-weight: 500; cursor: pointer; transition: background-color .16s ease, border-color .16s ease, transform .14s var(--ease-out); }
  .library-feature__play { border: 0; background: var(--accent); color: #fff; font-weight: 700; }
  .library-feature__play:hover { background: var(--accent-hover); }
  .library-feature__play:disabled { opacity: .6; cursor: default; }
  .library-feature__open { border: 1px solid var(--border); background: transparent; color: var(--text); }
  .library-feature__open:hover { background: var(--bg-hover); border-color: var(--border-strong); }
  .library-feature__play:active, .library-feature__open:active { transform: scale(.96); }
  .library-feature__play:focus-visible, .library-feature__open:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-favorite__spinner { width: 13px; height: 13px; border: 2px solid rgb(255 255 255 / .4); border-top-color: #fff; border-radius: 50%; animation: librarySpin 800ms linear infinite; }
  @keyframes librarySpin { to { transform: rotate(360deg); } }

  .library-feature__art { position: relative; flex: none; width: 172px; height: 172px; margin-right: 12px; }
  .library-feature__ghost { position: absolute; inset: 0; border: 1px solid var(--border); border-radius: var(--radius-xl); background: var(--bg-surface); }
  .library-feature__ghost--a { transform: rotate(-6deg) translate(-10px, 4px); opacity: .72; }
  .library-feature__ghost--b { transform: rotate(5deg) translate(10px, -4px); opacity: .5; }
  .library-favorite { position: relative; z-index: 1; display: block; width: 100%; height: 100%; aspect-ratio: 1; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-xl); background: var(--bg-layer); box-shadow: 0 12px 26px rgba(0, 0, 0, .22); }
  .library-mosaic { position: absolute; inset: 0; overflow: hidden; background: var(--bg-layer); }
  .library-mosaic :global(.liked-falls-badge) { display: none; }
  .library-favorite__open { position: absolute; inset: 0; z-index: 2; display: block; width: 100%; padding: 0; border: 0; border-radius: inherit; background: transparent; cursor: pointer; }
  .library-favorite__open:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }

  .library-widgets { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 14px; min-width: 0; }
  .library-widget { min-width: 0; display: grid; gap: 4px; align-content: start; padding: 16px 18px 15px; border: 1px solid var(--border); border-radius: var(--radius-xl); background: var(--bg-elevated); box-shadow: var(--shadow-sm); color: var(--text); text-align: left; font: inherit; cursor: pointer; transition: transform .2s var(--ease-out), box-shadow .2s var(--ease-out), border-color .2s var(--ease-out); }
  .library-widget:hover { transform: translateY(-2px); border-color: var(--border-strong); box-shadow: var(--shadow-md); }
  .library-widget:active { transform: scale(.985); }
  .library-widget:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-widget__head { display: flex; align-items: center; gap: 8px; min-width: 0; color: var(--text-secondary); font-size: 13px; font-weight: 500; }
  .library-widget__icon { flex: none; width: 28px; height: 28px; display: grid; place-items: center; border-radius: var(--radius-sm); background: var(--accent-bg); color: var(--accent); }
  .library-widget__head strong { overflow: hidden; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .library-widget__arrow { margin-left: auto; flex: none; color: var(--text-tertiary); font-size: 18px; line-height: 1; }
  .library-widget__value { display: flex; align-items: baseline; gap: 4px; margin-top: 4px; font-variant-numeric: tabular-nums; }
  .library-widget__value b { color: var(--text); font-size: 26px; font-weight: 700; line-height: 1.1; }
  .library-widget__value small { color: var(--text-tertiary); font-size: 12px; }
  .library-widget__sub { overflow: hidden; color: var(--text-tertiary); font-size: 12px; line-height: 1.45; text-overflow: ellipsis; white-space: nowrap; }

  :global(html.mobile-runtime) .library-feature { gap: 14px; min-height: 0; padding: 18px; }
  :global(html.mobile-runtime) .library-feature__copy h2 { font-size: 23px; }
  :global(html.mobile-runtime) .library-feature__count { font-size: 12px; }
  :global(html.mobile-runtime) .library-feature__desc { display: none; }
  :global(html.mobile-runtime) .library-feature__actions { margin-top: 8px; gap: 8px; }
  :global(html.mobile-runtime) .library-feature__play, :global(html.mobile-runtime) .library-feature__open { height: 34px; padding: 0 13px; font-size: 12px; }
  :global(html.mobile-runtime) .library-feature__art { width: 104px; height: 104px; margin-right: 4px; }
  :global(html.mobile-runtime) .library-feature__ghost { border-radius: var(--radius-lg); }
  :global(html.mobile-runtime) .library-favorite { border-radius: var(--radius-lg); }
  :global(html.mobile-runtime) .library-widgets { gap: 8px; }
  :global(html.mobile-runtime) .library-widget { padding: 12px 10px; border-radius: var(--radius-lg); }
  :global(html.mobile-runtime) .library-widget__head { gap: 5px; font-size: 11px; }
  :global(html.mobile-runtime) .library-widget__icon { width: 24px; height: 24px; }
  :global(html.mobile-runtime) .library-widget__arrow { display: none; }
  :global(html.mobile-runtime) .library-widget__value { margin-top: 2px; }
  :global(html.mobile-runtime) .library-widget__value b { font-size: 20px; }
  :global(html.mobile-runtime) .library-widget__sub { display: none; }
  @media (max-width: 760px) {
    .library-feature { gap: 14px; padding: 18px; }
    .library-feature__desc { display: none; }
    .library-feature__art { width: 112px; height: 112px; margin-right: 4px; }
  }
  @media (prefers-reduced-motion: reduce) {
    .library-widget, .library-feature__play, .library-feature__open { transition: none; }
    .library-favorite__spinner { animation: none; }
  }
</style>
