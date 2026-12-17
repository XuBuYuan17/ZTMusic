<script lang="ts">
  import type { WeeklyListenDay } from '../../services/listening-stats.ts'
  import { coverUrl } from '../../utils/image.ts'
  import Icon from '../ui/Icon.svelte'

  export interface DailySlotView { date: string; label: string; has: boolean }

  let {
    likedCount, likedBusy, mosaicColumns, onOpenLiked, onPlayLiked,
    cloudCountLabel, cloudCapacity, cloudProgress, cloudLatest, onNavigate,
    dailyDatesCount, dailySlots, dailySelectedDate, dailySelectedSlot, dailySelectedCount, dailyLoading, onSelectDaily,
    statsValue, statsUnit, weekPlayTotal, weekly, weeklyBars, statsSelectedDay, statsSelected, onSelectStatsDay,
  }: {
    likedCount: string
    likedBusy: boolean
    mosaicColumns: string[][]
    onOpenLiked: () => void
    onPlayLiked: () => void
    cloudCountLabel: string
    cloudCapacity: string
    cloudProgress: number
    cloudLatest: { name: string; quality: string } | null
    onNavigate?: (view: string) => void
    dailyDatesCount: number
    dailySlots: DailySlotView[]
    dailySelectedDate: string
    dailySelectedSlot: DailySlotView | null
    dailySelectedCount: number | undefined
    dailyLoading: boolean
    onSelectDaily: (date: string) => void
    statsValue: string
    statsUnit: string
    weekPlayTotal: number
    weekly: WeeklyListenDay[]
    weeklyBars: number[]
    statsSelectedDay: number
    statsSelected: WeeklyListenDay
    onSelectStatsDay: (index: number) => void
  } = $props()
</script>

<div class="library-hero">
  <article class="library-favorite" data-motion="card">
    <span class="library-favorite__tag">红心精选</span>
    <button type="button" class="library-favorite__open" aria-label={`打开我喜欢的音乐，${likedCount} 首歌曲`} onclick={onOpenLiked}>
      <span class="library-mosaic" aria-hidden="true">
        {#each mosaicColumns as column, columnIndex (columnIndex)}
          <span class="library-mosaic__col">
            {#each column as cell, cellIndex (cell || `${columnIndex}-${cellIndex}`)}
              {#if cell}
                <img src={coverUrl(cell, 240)} alt="" loading="lazy" referrerpolicy="no-referrer" />
              {:else}
                <span class="library-mosaic__empty"><Icon name="liked" size={16} /></span>
              {/if}
            {/each}
          </span>
        {/each}
      </span>
      <span class="library-favorite__info">
        <strong>我喜欢的音乐</strong>
        <small>{likedCount} 首歌曲</small>
      </span>
    </button>
    <button type="button" class="library-favorite__play" disabled={likedBusy} aria-label="播放我喜欢的音乐" title="播放我喜欢的音乐" onclick={onPlayLiked}>
      {#if likedBusy}<span class="library-favorite__spinner" aria-hidden="true"></span>{:else}<Icon name="play" size={18} fill="currentColor" />{/if}
    </button>
  </article>

  <div class="library-hero__entries">
    <button class="library-entry library-entry--cloud" type="button" onclick={() => onNavigate?.('cloud')}>
      <span class="library-entry__head">
        <span class="library-entry__title"><Icon name="cloud" size={15} fill="none" strokeWidth={1.7} /><strong>网易云云盘</strong></span>
        <span class="library-entry__aside">{cloudCapacity || '—'}</span>
      </span>
      <span class="library-entry__stat"><b>{cloudCountLabel}</b><small>首</small></span>
      <span class="library-entry__meta">我的上传</span>
      <span class="library-entry__cloud-foot">
        <span class="library-entry__progress" aria-hidden="true"><i style={`width:${cloudProgress}%`}></i></span>
        <span class="library-entry__recent">
          <span class="library-entry__recent-name">{cloudLatest ? `最近：${cloudLatest.name}` : '还没有上传歌曲'}</span>
          {#if cloudLatest?.quality}<em class="library-quality" data-quality={cloudLatest.quality}>{cloudLatest.quality}</em>{/if}
        </span>
      </span>
    </button>

    <div class="library-entry library-entry--daily">
      <button class="library-entry__open" type="button" onclick={() => onNavigate?.('dailyHistory')} aria-label="打开历史日推">
        <span class="library-entry__head">
          <span class="library-entry__title"><Icon name="calendar" size={15} fill="none" strokeWidth={1.6} /><strong>历史日推</strong></span>
          <span class="library-entry__aside">{dailySelectedSlot?.label ?? '—'}</span>
        </span>
        <span class="library-entry__stat"><b>{dailyDatesCount || '—'}</b><small>天</small></span>
        <span class="library-entry__meta">
          {dailyLoading ? '正在读取曲目…' : dailySelectedCount != null ? `${dailySelectedCount} 首 · 点下方切换` : dailyDatesCount ? '点下方切换日期' : '暂无可回看的推荐'}
        </span>
      </button>
      <div class="library-entry__days" role="group" aria-label="最近 7 天日推日期">
        {#each dailySlots as slot (slot.date)}
          <button type="button" class="library-day" class:on={slot.has} class:active={slot.date === dailySelectedDate}
            disabled={!slot.has} aria-label={`${slot.label}${slot.has ? '，可回看' : '，无记录'}`}
            aria-pressed={slot.date === dailySelectedDate} title={`${slot.label}${slot.has ? ' · 可回看' : ' · 无记录'}`}
            onclick={() => onSelectDaily(slot.date)}></button>
        {/each}
      </div>
    </div>

    <div class="library-entry library-entry--stats">
      <button class="library-entry__open" type="button" onclick={() => onNavigate?.('listeningStats')} aria-label="打开听歌统计">
        <span class="library-entry__head">
          <span class="library-entry__title"><Icon name="audio-quality" size={15} /><strong>听歌统计</strong></span>
          <span class="library-entry__hint">{statsSelected.weekday ? `周${statsSelected.weekday} ${statsSelected.minutes}m` : ''}</span>
        </span>
        <span class="library-entry__stat"><b>{statsValue}</b><small>{statsUnit}</small></span>
        <span class="library-entry__meta">{weekPlayTotal} 次 / 近 7 天</span>
      </button>
      <div class="library-stats-chart">
        <div class="library-entry__chart" role="group" aria-label="近 7 天聆听分钟数">
          {#each weekly as day, index (index)}
            <button type="button" class="library-entry__bar" class:active={index === statsSelectedDay} class:zero={day.minutes === 0}
              style={`height:${weeklyBars[index]}%`} aria-label={`周${day.weekday}：${day.minutes} 分钟，${day.plays} 次播放`}
              aria-pressed={index === statsSelectedDay} title={`周${day.weekday} · ${day.minutes} 分钟`}
              onmouseenter={() => onSelectStatsDay(index)} onfocus={() => onSelectStatsDay(index)} onclick={() => onSelectStatsDay(index)}></button>
          {/each}
        </div>
        <div class="library-stats-days" aria-hidden="true">
          {#each weekly as day, index (index)}<span class:active={index === statsSelectedDay}>{day.weekday}</span>{/each}
        </div>
      </div>
    </div>
  </div>
</div>

<style>
  .library-hero { display: grid; grid-template-columns: clamp(220px, 38%, 420px) minmax(0, 1fr); gap: 14px; align-items: stretch; }
  .library-hero__entries { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: repeat(2, minmax(0, 1fr)); gap: 10px; align-self: stretch; min-width: 0; }
  .library-hero__entries .library-entry--cloud { grid-column: 1 / -1; }
  .library-favorite { position: relative; display: block; aspect-ratio: 1; width: 100%; min-width: 0; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); color: #fff; overflow: hidden; box-shadow: var(--card-highlight); transition: border-color 150ms ease; }
  .library-favorite:hover { border-color: color-mix(in srgb, var(--text) 26%, var(--border)); }
  .library-favorite__open { position: absolute; inset: 0; display: block; width: 100%; padding: 0; border: 0; background: transparent; color: inherit; font: inherit; text-align: left; cursor: pointer; }
  .library-favorite__open:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .library-favorite__tag { position: absolute; top: 10px; left: 10px; z-index: 3; padding: 2px 8px; border: 1px solid rgb(255 255 255 / .14); border-radius: 999px; background: rgb(0 0 0 / .55); color: rgb(255 255 255 / .9); font-size: 10px; line-height: 1.5; pointer-events: none; backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px); }
  .library-mosaic { position: absolute; inset: 0; display: grid; grid-template-columns: repeat(3, 1fr); gap: 1px; transition: scale 240ms var(--ease-out); }
  .library-mosaic__col { display: grid; gap: 1px; min-height: 0; }
  .library-mosaic__col:nth-child(1) { grid-template-rows: 1.3fr 1fr 1.15fr; }
  .library-mosaic__col:nth-child(2) { grid-template-rows: 1fr 1.4fr .95fr; }
  .library-mosaic__col:nth-child(3) { grid-template-rows: 1.2fr .9fr 1.35fr; }
  .library-mosaic__col > :global(*) { min-height: 0; }
  .library-favorite:hover .library-mosaic { scale: 1.03; }
  .library-mosaic img { width: 100%; height: 100%; object-fit: cover; animation: mosaicFade 220ms ease both; }
  .library-mosaic__empty { display: grid; place-items: center; background: var(--bg-elevated); color: color-mix(in srgb, var(--text-tertiary) 60%, transparent); }
  @keyframes mosaicFade { from { opacity: .35; } to { opacity: 1; } }
  .library-favorite__info { position: absolute; inset: auto 0 0 0; display: grid; gap: 2px; padding: 16px 62px 16px 16px; background: linear-gradient(to top, rgb(0 0 0 / .94), rgb(0 0 0 / .52) 46%, rgb(0 0 0 / .12) 74%, transparent); }
  .library-favorite__info strong { font-size: clamp(18px, 1.9vw, 24px); font-weight: 700; line-height: 1.25; text-shadow: 0 1px 3px rgb(0 0 0 / .45); }
  .library-favorite__info small { color: rgb(255 255 255 / .86); font-size: 12px; }
  .library-favorite__play { position: absolute; right: 14px; bottom: 14px; z-index: 3; width: 40px; height: 40px; display: grid; place-items: center; padding: 0; border: 1px solid rgb(255 255 255 / .25); border-radius: 50%; background: var(--accent); color: #fff; cursor: pointer; box-shadow: 0 6px 18px color-mix(in srgb, var(--accent) 45%, transparent), var(--card-highlight); transition: scale 150ms ease, background-color 150ms ease; }
  .library-favorite__play:hover { scale: 1.06; background: var(--accent-hover); }
  .library-favorite__play:disabled { opacity: .65; cursor: default; scale: 1; }
  .library-favorite__play:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
  .library-favorite__spinner { width: 16px; height: 16px; border: 2px solid rgb(255 255 255 / .4); border-top-color: #fff; border-radius: 50%; animation: librarySpin 800ms linear infinite; }
  @keyframes librarySpin { to { transform: rotate(360deg); } }
  .library-entry { position: relative; isolation: isolate; display: flex; flex-direction: column; align-items: stretch; gap: 4px; min-width: 0; padding: 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: linear-gradient(180deg, color-mix(in srgb, var(--text) 3%, var(--bg-surface)), var(--bg-surface)); color: var(--text); font: inherit; text-align: left; overflow: hidden; cursor: pointer; box-shadow: var(--card-highlight); transition: border-color 150ms ease, background 150ms ease; }
  .library-entry:hover { border-color: color-mix(in srgb, var(--text) 20%, var(--border)); background: linear-gradient(180deg, color-mix(in srgb, var(--text) 6%, var(--bg-surface)), var(--bg-surface)); }
  .library-entry__open { display: flex; flex-direction: column; align-items: stretch; gap: 4px; width: 100%; padding: 0; border: 0; background: transparent; color: inherit; font: inherit; text-align: left; cursor: pointer; }
  .library-entry__open:focus-visible { outline: 2px solid var(--accent); outline-offset: 4px; border-radius: var(--radius-sm); }
  .library-entry__head { position: relative; display: flex; align-items: center; justify-content: space-between; gap: 8px; min-width: 0; color: var(--text-secondary); }
  .library-entry__title { display: inline-flex; align-items: center; gap: 7px; min-width: 0; flex: 1; }
  .library-entry__title :global(svg) { flex: none; color: color-mix(in srgb, var(--accent) 70%, var(--text-secondary)); }
  .library-entry__title strong { overflow: hidden; color: var(--text); font-size: 14px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .library-entry__aside { flex: none; color: var(--text-tertiary); font-size: 10px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .library-entry__hint { flex: none; color: var(--accent); font-size: 10px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .library-entry__meta { position: relative; overflow: hidden; color: var(--text-secondary); font-size: 12px; white-space: nowrap; text-overflow: ellipsis; }
  .library-entry__stat { position: relative; display: flex; align-items: baseline; gap: 5px; min-width: 0; margin-top: 1px; }
  .library-entry__stat b { color: var(--text); font-size: 25px; font-weight: 700; line-height: 1.05; font-variant-numeric: tabular-nums; }
  .library-entry__stat small { overflow: hidden; color: var(--text-secondary); font-size: 12px; white-space: nowrap; text-overflow: ellipsis; }
  .library-entry__cloud-foot { display: grid; gap: 6px; margin-top: auto; padding-top: 8px; }
  .library-entry__progress { display: block; width: 100%; height: 6px; border-radius: 999px; background: color-mix(in srgb, var(--text) 8%, transparent); overflow: hidden; }
  .library-entry__progress i { display: block; height: 100%; border-radius: inherit; background: linear-gradient(90deg, var(--accent), color-mix(in srgb, var(--accent) 65%, #fff)); }
  .library-entry__recent { display: flex; align-items: center; justify-content: space-between; gap: 8px; min-width: 0; }
  .library-entry__recent-name { min-width: 0; overflow: hidden; color: var(--text-secondary); font-size: 11px; white-space: nowrap; text-overflow: ellipsis; }
  .library-quality { flex: none; padding: 0 4px; border: 1px solid var(--border); border-radius: var(--radius-xs); background: color-mix(in srgb, var(--text) 6%, transparent); color: var(--text-secondary); font-size: 9px; font-style: normal; font-weight: 700; line-height: 1.5; }
  .library-quality[data-quality="Hi-Res"] { border-color: rgb(245 158 11 / .3); background: rgb(245 158 11 / .14); color: rgb(252 211 77); }
  .library-quality[data-quality="FLAC"] { border-color: rgb(52 211 153 / .25); background: rgb(52 211 153 / .12); color: rgb(110 231 183); }
  .library-entry__days { display: flex; align-items: center; gap: 4px; margin-top: auto; padding-top: 10px; }
  .library-day { flex: 1; height: 8px; min-width: 0; padding: 0; border: 0; border-radius: 999px; background: color-mix(in srgb, var(--text) 9%, transparent); cursor: default; transition: background-color 150ms ease, box-shadow 150ms ease; }
  .library-day.on { background: color-mix(in srgb, var(--accent) 48%, transparent); cursor: pointer; }
  .library-day.on:hover { background: color-mix(in srgb, var(--accent) 78%, transparent); }
  .library-day.active { background: var(--accent); box-shadow: 0 0 0 3px color-mix(in srgb, var(--accent) 28%, transparent), 0 0 12px color-mix(in srgb, var(--accent) 45%, transparent); }
  .library-day:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-stats-chart { display: grid; gap: 4px; margin-top: auto; padding-top: 8px; }
  .library-entry__chart { display: flex; align-items: flex-end; gap: 4px; height: 36px; }
  .library-entry__bar { flex: 1; min-width: 0; min-height: 4px; padding: 0; border: 0; border-radius: 4px 4px 0 0; background: color-mix(in srgb, var(--accent) 28%, transparent); cursor: pointer; transition: background-color 140ms ease, height 200ms var(--ease-out); }
  .library-entry__bar:hover { background: color-mix(in srgb, var(--accent) 58%, transparent); }
  .library-entry__bar.active { background: var(--accent); }
  .library-entry__bar.zero { background: color-mix(in srgb, var(--text) 10%, transparent); }
  .library-entry__bar:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-stats-days { display: grid; grid-template-columns: repeat(7, minmax(0, 1fr)); gap: 4px; }
  .library-stats-days span { color: var(--text-tertiary); font-size: 9px; line-height: 1.3; text-align: center; }
  .library-stats-days span.active { color: var(--text); font-weight: 700; }

  :global(html.mobile-runtime) .library-hero { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
  :global(html.mobile-runtime) .library-hero__entries { display: contents; }
  :global(html.mobile-runtime) .library-hero :is(.library-favorite, .library-entry) { aspect-ratio: 1; min-height: 0; }
  :global(html.mobile-runtime) .library-entry { padding: 12px; }
  :global(html.mobile-runtime) .library-favorite__info { padding: 10px 44px 10px 10px; }
  :global(html.mobile-runtime) .library-favorite__info strong { font-size: 15px; }
  :global(html.mobile-runtime) .library-favorite__info small { font-size: 11px; }
  :global(html.mobile-runtime) .library-favorite__play { right: 8px; bottom: 8px; width: 32px; height: 32px; }
  :global(html.mobile-runtime) .library-entry__title strong { font-size: 12.5px; }
  :global(html.mobile-runtime) .library-entry__aside,
  :global(html.mobile-runtime) .library-entry__hint { font-size: 9px; }
  :global(html.mobile-runtime) .library-entry__stat b { font-size: 22px; }
  :global(html.mobile-runtime) .library-entry__meta { font-size: 10.5px; }
  :global(html.mobile-runtime) .library-entry__cloud-foot { gap: 4px; padding-top: 4px; }
  :global(html.mobile-runtime) .library-entry__recent-name { font-size: 10px; }
  :global(html.mobile-runtime) .library-entry__chart { height: 24px; }
  :global(html.mobile-runtime) .library-entry__days { padding-top: 6px; }
  :global(html.mobile-runtime) .library-hero__entries .library-entry--cloud { grid-column: auto; }
  @media (max-width: 1200px) and (min-width: 701px) {
    .library-hero { grid-template-columns: clamp(180px, 44%, 320px) minmax(0, 1fr); gap: 12px; }
  }
  @media (max-width: 700px) {
    .library-hero { grid-template-columns: minmax(0, 1fr); }
    .library-favorite { aspect-ratio: 2 / 1; }
    .library-hero__entries { grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: auto; }
    .library-entry--cloud { grid-column: 1 / -1; }
  }
  @media (max-width: 430px) {
    .library-hero { gap: 10px; }
    .library-favorite__info { padding: 10px 42px 10px 10px; }
    .library-favorite__info strong { font-size: 17px; }
    .library-favorite__info small { font-size: 11px; }
    .library-entry { gap: 3px; padding: 10px 12px; }
    .library-entry__title strong { font-size: 12.5px; }
    .library-entry__meta { font-size: 11px; }
    .library-entry__chart { height: 24px; }
  }
  @media (prefers-reduced-motion: reduce) {
    .library-mosaic, .library-favorite__play, .library-entry__bar { transition: none; }
    .library-favorite__spinner { animation: none; }
  }
</style>
