<script module lang="ts">
  import type { DailyDateItem as SnapshotDate } from '../../services/dailyHistory.ts'
  import type { NormalizedSong as SnapshotSong } from '../../utils/normalize.ts'
  let dailySnapshot: { userId: unknown; dates: SnapshotDate[]; selectedDate: string; songs: SnapshotSong[] } | null = null
</script>

<script lang="ts">
  import { untrack } from 'svelte'
  import type { CompactTrackInput } from '../../player/queue.ts'
  import type { DailyDateItem } from '../../services/dailyHistory.ts'
  import type { NormalizedSong } from '../../utils/normalize.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { auth } from '../../stores/auth.svelte.ts'
  import { ncm } from '../../api/client.ts'
  import { loadDailyHistoryDatesData, loadDailyHistoryDetailData } from '../../services/dailyHistory.ts'
  import { coverUrl } from '../../utils/image.ts'
  import dailyCover from '../../../assets/discovery/daily.svg'
  import DailyEditorialHero from '../../components/DailyEditorialHero.svelte'
  import SongListActions from '../../components/SongListActions.svelte'
  import SongList from '../../components/SongList.svelte'
  import { toSongRows } from '../../components/song-row.ts'
  import { getScrollViewport, trackScrollTop, restoreScrollTop } from '../../app/scroll-viewport.ts'
  import { router } from '../../stores/router.svelte.ts'

  import ErrorBlock from '../../components/ui/ErrorBlock.svelte'
  import Icon from '../../components/ui/Icon.svelte'

  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }
  type PosterLayer = { key: number; url: string }

  let { mobile = false, onOpenArtist, onOpenAlbum, onBack }: {
    mobile?: boolean
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onBack?: () => void
  } = $props()

  const initial = dailySnapshot?.userId === auth.user?.userId ? dailySnapshot : null
  let dailyHistoryDates = $state<DailyDateItem[]>(initial?.dates ?? [])
  let dailyHistorySongs = $state<NormalizedSong[]>(initial?.songs ?? [])
  let dailyHistoryLoading = $state(auth.isLoggedIn && !initial)
  let error = $state('')
  let selectedDailyDate = $state(initial?.selectedDate ?? '')
  let ownerId = auth.user?.userId

  function save(): void {
    dailySnapshot = { userId: auth.user?.userId, dates: [...dailyHistoryDates], selectedDate: selectedDailyDate, songs: [...dailyHistorySongs] }
  }
  let _requestId = 0
  let songActions = $state<{ bindRow: RowBinder } | null>(null)
  let dailyThumbs = $state<Record<string, string>>({})
  let thumbVersion = 0
  let posterKey = 0
  let posterFront = $state<PosterLayer>({ key: 0, url: dailyCover })
  let posterBack = $state<PosterLayer | null>(null)
  let posterOnFront = $state(true)

  function songsCover(songs: NormalizedSong[]): string {
    return songs.find(song => typeof song.picUrl === 'string' && song.picUrl)?.picUrl || ''
  }

  function rememberThumb(date: string, cover: string): void {
    if (!date || dailyThumbs[date] === cover) return
    dailyThumbs = { ...dailyThumbs, [date]: cover }
  }

  async function loadThumbs(items: DailyDateItem[]): Promise<void> {
    const version = ++thumbVersion
    const pending = items.map(item => item.date).filter(date => !(date in dailyThumbs))
    if (!pending.length) return
    let cursor = 0
    const worker = async (): Promise<void> => {
      while (cursor < pending.length) {
        if (version !== thumbVersion) return
        const date = pending[cursor++]
        if (!date || date in dailyThumbs) continue
        try {
          const songs = await loadDailyHistoryDetailData(ncm, date)
          if (version !== thumbVersion) return
          rememberThumb(date, songsCover(songs))
        } catch {
          if (version !== thumbVersion) return
          rememberThumb(date, '')
        }
      }
    }
    await Promise.all(Array.from({ length: Math.min(3, pending.length) }, () => worker()))
  }

  function posterUrl(source: string): string {
    if (!source) return dailyCover
    return /^https?:\/\//i.test(source) ? coverUrl(source, 720) : source
  }

  function showPoster(source: string): void {
    const url = posterUrl(source)
    const currentUrl = posterOnFront ? posterFront.url : posterBack?.url
    if (!url || url === currentUrl) return
    const next = { key: ++posterKey, url }
    if (posterOnFront) {
      posterBack = next
      posterOnFront = false
    } else {
      posterFront = next
      posterOnFront = true
    }
  }

  async function load(): Promise<void> {
    const rid = ++_requestId
    dailyHistoryLoading = true; error = ''
    try {
      const dates = await loadDailyHistoryDatesData(ncm)
      if (rid !== _requestId) return
      dailyHistoryDates = dates
      const date = dates.some(item => item.date === selectedDailyDate) ? selectedDailyDate : dates[0]?.date
      if (date) await loadDetail(date)
      else {
        selectedDailyDate = ''; dailyHistorySongs = []
        save()
      }
      void loadThumbs(dates)
    } catch (e) {
      if (rid === _requestId) error = e instanceof Error ? e.message : '历史日期加载失败'
    } finally {
      if (rid === _requestId) dailyHistoryLoading = false
    }
  }

  async function loadDetail(date: string): Promise<void> {
    if (!date || !auth.isLoggedIn) return
    const rid = ++_requestId
    if (selectedDailyDate !== date) dailyHistorySongs = []
    selectedDailyDate = date; dailyHistoryLoading = true; error = ''
    try {
      const songs = await loadDailyHistoryDetailData(ncm, date)
      if (rid !== _requestId) return
      dailyHistorySongs = songs
      rememberThumb(date, songsCover(songs))
      save()
    } catch (e) {
      if (rid === _requestId) error = e instanceof Error ? e.message : '日推歌曲加载失败'
    } finally {
      if (rid === _requestId) dailyHistoryLoading = false
    }
  }

  const scrollViewport = getScrollViewport()

  // 移动外壳负责路由滚动；桌面页在挂载时恢复并记录。
  $effect(() => {
    const cancelRestore = restoreScrollTop('dailyHistory', scrollViewport)
    const stopTracking = trackScrollTop('dailyHistory', scrollViewport)
    return () => { cancelRestore(); stopTracking() }
  })

  const rows = $derived(toSongRows(dailyHistorySongs))
  $effect(() => {
    const cover = rows.find(row => row.cover)?.cover || ''
    if (dailyHistoryLoading && !cover) return
    untrack(() => showPoster(cover))
  })

  function playAll(shuffled = false): void {
    if (dailyHistoryLoading || !dailyHistorySongs.length) return
    if (shuffled) player.setMode('shuffle')
    player.playQueue(dailyHistorySongs as unknown as CompactTrackInput[], 0)
  }
  function playTrack(track: NormalizedSong): void {
    const idx = dailyHistorySongs.findIndex(t => t.id === track.id)
    if (idx >= 0) player.playQueue(dailyHistorySongs as unknown as CompactTrackInput[], idx); else player.playTrack(track as unknown as CompactTrackInput, 0)
  }

  $effect(() => {
    const uid = auth.user?.userId
    const loggedIn = auth.isLoggedIn
    if (!loggedIn || uid !== ownerId) {
      ownerId = uid
      dailyHistoryDates = []; selectedDailyDate = ''; dailyHistorySongs = []; dailyThumbs = {}; thumbVersion++
      dailyHistoryLoading = false; error = ''
    }
    if (loggedIn) void untrack(load)
    return () => { _requestId++; thumbVersion++ }
  })

  const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC']
  const WEEKDAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT']
  function localDateKey(now = new Date()): string {
    return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`
  }
  const todayKey = localDateKey()
  function dateParts(date: string): { day: string; month: string; weekday: string } {
    const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date)
    if (!match) return { day: '--', month: '—', weekday: '' }
    const parsed = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
    return { day: match[3] ?? '', month: MONTHS[parsed.getMonth()] || '', weekday: WEEKDAYS[parsed.getDay()] || '' }
  }
  function formatDateLabel(date: string): string {
    const match = /^\d{4}-(\d{2})-(\d{2})$/.exec(date)
    return match ? `${match[1]}.${match[2]}` : date
  }
  function formatDateFull(date: string): string {
    const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date)
    if (!match) return date
    const parsed = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]))
    return `${match[1]}.${match[2]}.${match[3]} · ${WEEKDAYS[parsed.getDay()] || ''}`
  }
  const displayDate = $derived(selectedDailyDate || todayKey)
  const dateInfo = $derived(dateParts(displayDate))
  const statusLabel = $derived(displayDate === todayKey ? '今日推荐' : '历史日推')
  const availableCount = $derived(dailyHistoryLoading ? 0 : dailyHistorySongs.length)
  const canPlay = $derived(!dailyHistoryLoading && dailyHistorySongs.length > 0)
  const thumbUrls = $derived.by(() => {
    const urls: Record<string, string> = {}
    for (const item of dailyHistoryDates) {
      const cover = dailyThumbs[item.date]
      urls[item.date] = cover && /^https?:\/\//i.test(cover) ? coverUrl(cover, 96) : dailyCover
    }
    return urls
  })
  function handleBack(): void {
    if (onBack) onBack()
    else router.goBack()
  }
  function retry(): void {
    if (selectedDailyDate && dailyHistoryDates.length) void loadDetail(selectedDailyDate)
    else void load()
  }
</script>

<div class="daily-page fade-in" class:daily-page--mobile={mobile}>
  <DailyEditorialHero
    {posterFront} {posterBack} {posterOnFront}
    {dateInfo} {statusLabel} selectedDate={displayDate}
    totalCount={availableCount} loading={dailyHistoryLoading} canPlay={canPlay}
    dates={dailyHistoryDates} {todayKey} {thumbUrls} fallbackCover={dailyCover}
    formatShortDate={formatDateLabel} formatFullDate={formatDateFull}
    onSelectDate={(date) => loadDetail(date)}
    onPlayAll={() => playAll()}
    onShuffle={() => playAll(true)}
    onBack={handleBack}
    compact={mobile}
  />

  <h2 class="daily-sr-only">{displayDate} 的歌曲</h2>

  <div class="daily-tracks">
    {#if dailyHistoryLoading}
      <div class="daily-track-surface">
        <SongList skeleton rows={[]} skeletonLabel="加载每日推荐" />
      </div>
    {:else if dailyHistorySongs.length > 0}
      <div class="daily-track-surface">
        <SongList
          {rows}
          currentId={player.id} currentTrack={player.currentTrack} playing={player.playing}
          rowActions={songActions?.bindRow ?? null}
          onPlay={(row) => playTrack(row.source as NormalizedSong)}
          {onOpenArtist}
          {onOpenAlbum}
        />
      </div>
    {:else if !error}
      <div class="daily-empty">
        <Icon name="calendar" size={40} />
        <p>{selectedDailyDate ? '这一天没有推荐歌曲' : '暂无历史日推'}</p>
        {#if !auth.isLoggedIn}<p class="daily-empty-hint">需要登录后获取</p>{/if}
      </div>
    {/if}
    {#if error}
      <ErrorBlock message={error} onRetry={retry} />
    {/if}
  </div>

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: RowBinder) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .daily-page { --daily-gutter: 44px; width: calc(100% + var(--daily-gutter) * 2); max-width: none; margin: -32px calc(-1 * var(--daily-gutter)) 0; padding: 0 0 24px; min-width: 0; color: var(--text); box-sizing: border-box; }
  .daily-tracks { min-width: 0; padding: 22px var(--daily-gutter) 0; }
  .daily-sr-only { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
  .daily-track-surface { position: relative; min-width: 0; border: 0; border-radius: 0; background: transparent; }
  .daily-empty { display: grid; place-items: center; gap: 10px; padding: 64px 20px; color: var(--text-secondary); text-align: center; }
  .daily-empty :global(svg) { color: var(--text-tertiary); }
  .daily-empty p { margin: 0; font-size: 14px; }
  .daily-empty-hint { color: var(--text-tertiary); font-size: 12px; }

  /* 无边框通栏列表：网格行把时长和更多按钮分开，留出稳定的 16px 间距。 */
  .daily-page :global(.playlist-track-table) { width: 100%; border-collapse: separate; border-spacing: 0 2px; table-layout: fixed; }
  .daily-page :global(.playlist-track-table thead) { display: none; }
  .daily-page :global(.playlist-track-table tbody tr) { display: grid; grid-template-columns: 44px minmax(0, 1.45fr) minmax(0, 1fr) minmax(0, .85fr) auto 36px; align-items: center; gap: 16px; height: 58px; padding: 0 10px; border: 0; border-radius: var(--radius-md); background: transparent; box-shadow: none; cursor: pointer; transition: background-color .15s ease; }
  .daily-page :global(.playlist-track-table tbody tr:hover) { background: var(--bg-hover); }
  .daily-page :global(.playlist-track-table tbody tr.active) { background: var(--accent-bg); }
  .daily-page :global(.playlist-track-table tbody tr::after) { content: none; }
  .daily-page :global(.playlist-track-table tbody td) { display: block; width: auto; height: auto; min-width: 0; padding: 0; border: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 13px; }
  .daily-page :global(.playlist-track-table tbody td.col-num),
  .daily-page :global(.playlist-track-table tbody td.col-added) { display: none; }
  .daily-page :global(.playlist-track-table tbody td.col-cover) { width: 44px; overflow: hidden; text-overflow: clip; }
  .daily-page :global(.playlist-track-table tbody td.col-cover::after) { content: none; }
  .daily-page :global(.playlist-track-table .track-cover-img),
  .daily-page :global(.playlist-track-table .track-cover-placeholder) { width: 40px; height: 40px; border-radius: var(--radius-sm); }
  .daily-page :global(.playlist-track-table tbody td.col-title) { font-weight: 500; }
  .daily-page :global(.playlist-track-table tbody td.col-dur) { min-width: max-content; text-align: right; color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .daily-page :global(.playlist-track-table tbody td.col-more) { display: grid; place-items: center; width: 36px; overflow: visible; }
  .daily-page :global(.playlist-track-table tbody td.col-more .m-track-more) { position: static; top: auto; right: auto; transform: none; width: 32px; height: 32px; display: grid; place-items: center; }

  .daily-page--mobile { width: auto; margin: -16px calc(-1 * max(var(--mobile-content-gutter), env(safe-area-inset-right))) 0 calc(-1 * max(var(--mobile-content-gutter), env(safe-area-inset-left))); padding-bottom: 12px; }
  .daily-page--mobile .daily-tracks { padding: 14px max(var(--mobile-content-gutter), env(safe-area-inset-left)) 0 max(var(--mobile-content-gutter), env(safe-area-inset-right)); }

  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody tr) { grid-template-columns: 48px minmax(0, 1fr) 36px; grid-template-rows: 22px 18px; gap: 1px 12px; min-height: 64px; height: auto; padding: 10px 0; align-items: center; border-radius: var(--radius-md); }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody tr::after) { content: none; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-cover) { grid-column: 1; grid-row: 1 / 3; width: 48px; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-title) { grid-column: 2; grid-row: 1; font-size: 16px; font-weight: 500; line-height: 22px; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist) { grid-column: 2; grid-row: 2; display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text-secondary); font-size: 12px; line-height: 18px; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist .artist-links) { display: inline; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist .artist-link) { color: inherit; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist .artist-sep) { margin: 0 3px; color: var(--text-tertiary); }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist[data-album]:not([data-album=""])::after) { content: ' – ' attr(data-album); color: var(--text-secondary); }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody :is(td.col-album, td.col-dur)) { display: none; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-more) { display: grid; grid-column: 3; grid-row: 1 / 3; align-self: center; justify-self: end; width: 36px; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist .song-row-quality) { display: inline-flex; align-items: center; height: 16px; margin-right: 5px; padding: 0 4px; border: 1px solid var(--border); border-radius: var(--radius-xs); font-size: 9px; font-style: normal; font-weight: 700; line-height: 1; vertical-align: 1px; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist .song-row-quality[data-quality="Hi-Res"]) { border-color: rgb(245 158 11 / .42); background: rgb(245 158 11 / .14); color: #b45309; }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .playlist-track-table tbody td.col-artist .song-row-quality[data-quality="FLAC"]) { border-color: color-mix(in srgb, var(--md-primary) 42%, transparent); background: color-mix(in srgb, var(--md-primary) 12%, transparent); color: var(--md-primary); }
  :global(html.mobile-runtime body .mobile-page-content .daily-page .daily-empty) { border: 0; border-radius: 0; background: transparent; }

  @media (max-width: 900px) { .daily-page:not(.daily-page--mobile) { --daily-gutter: 16px; } }
  @media (max-height: 560px) { .daily-page:not(.daily-page--mobile) { margin-top: -12px; } }
  @media (prefers-reduced-motion: reduce) { .daily-page :global(.playlist-track-table tbody tr) { transition: none; } }
</style>
