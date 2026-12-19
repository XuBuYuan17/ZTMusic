<script module lang="ts">
  import type { SearchResult, Song as ModuleSong } from '../types/music.ts'
  type CategoryKey = 'all' | 'songs' | 'artists' | 'playlists'
  type SourceKey = 'all' | 'netease' | 'bilibili'
  interface SearchSnapshot { keyword: string; results: SearchResult; biliResults: ModuleSong[]; activeCategory: CategoryKey; sourceFilter: SourceKey; filterLong?: boolean; resultKeyword?: string; scrollTop: number; loading: boolean; searchError: string }
  let searchSnapshot: SearchSnapshot | null = null
  let searchSnapshotOwner = 0
</script>

<script lang="ts">
  import { onMount, onDestroy, tick, untrack } from 'svelte'
  import type { Song, SongId } from '../types/music.ts'
  import type { CompactTrackInput } from '../player/queue.ts'
  import { musicService, searchProvider, BILIBILI_PROVIDER_ID } from '../music/service.ts'
  import { player } from '../stores/player.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'
  import SongListActions from '../components/SongListActions.svelte'
  import { getScrollViewport } from '../app/scroll-viewport.ts'
  import { openArtistRef } from '../app/nav-refs.ts'
  import PageState from '../components/ui/PageState.svelte'
  import { toSongRows, type SongRowData } from '../components/song-row.ts'
  import { biliTrack } from '../player/bilibili-track.ts'
  import { biliPreviewAvailable } from '../player/bilibili-transport.ts'
  import { parseMusicLink } from '../search/links.ts'
  import { rememberSearch, readSearchHistory } from '../search/history.ts'
  import SearchStartView from '../components/search/SearchStartView.svelte'
  import SearchSuggestions from '../components/search/SearchSuggestions.svelte'
  import SearchHeader from '../components/search/SearchHeader.svelte'
  import SearchOverview from '../components/search/SearchOverview.svelte'
  import SearchCollections from '../components/search/SearchCollections.svelte'
  import SearchTrackSurface from '../components/search/SearchTrackSurface.svelte'
  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let { onOpenArtist = openArtistRef, onOpenAlbum, onOpenPlaylist, active = true }: {
    active?: boolean
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onOpenPlaylist?: (id: SongId, push?: boolean, preview?: unknown) => void
  } = $props()

  // 快照与布局无关：换布局、返回本页都保留搜索词、分类、来源与结果
  const scrollViewport = getScrollViewport()
  const initial = searchSnapshot
  const snapshotOwner = ++searchSnapshotOwner
  let keyword = $state(initial?.keyword || '')
  let resultKeyword = $state(initial?.resultKeyword ?? initial?.keyword ?? '')
  let loading = $state(false)
  let searchError = $state(initial?.searchError || '')
  let biliResults = $state<Song[]>(initial?.biliResults || [])
  let results = $state<SearchResult>(initial?.results || { songs: [], artists: [], playlists: [] })
  let activeCategory = $state<CategoryKey>(initial?.activeCategory || 'all')
  let sourceFilter = $state<SourceKey>(initial?.sourceFilter || 'all')
  let filterLong = $state(initial?.filterLong || false)
  let importNotice = $state('')
  let requestId = 0; let destroyed = false
  let songActions = $state<{ bindRow: RowBinder } | null>(null)
  let pageEl = $state<HTMLElement | null>(null)
  let suggesting = $state(false), composing = $state(false)

  function focusSearchInput(): void { pageEl?.querySelector<HTMLInputElement>('.sr-bar__input')?.focus() }

  // 深拷贝只跟结果对象本身有关；滚动/输入/切分类时复用冻结结果，避免每个 scroll 事件克隆整份搜索结果
  let frozenSource: SearchResult | null = null; let frozenResults: SearchResult = { songs: [], artists: [], playlists: [] }
  let frozenBiliSource: Song[] | null = null; let frozenBili: Song[] = []
  let scrollFrame = 0
  let pendingScrollTop = initial?.scrollTop ?? 0

  function saveSnapshot(): void {
    if (!active || snapshotOwner !== searchSnapshotOwner) return
    if (results !== frozenSource) { frozenSource = results; frozenResults = $state.snapshot(results) }
    if (biliResults !== frozenBiliSource) { frozenBiliSource = biliResults; frozenBili = $state.snapshot(biliResults) }
    const liveScroll = scrollViewport?.element()?.scrollTop
    if (typeof liveScroll === 'number') pendingScrollTop = liveScroll
    searchSnapshot = { keyword, results: frozenResults, activeCategory, sourceFilter, biliResults: frozenBili,
      filterLong, resultKeyword, scrollTop: pendingScrollTop, loading, searchError }
  }

  // 滚动只更新 scrollTop，合并到每帧一次，避免每个 scroll 事件都写快照对象
  function saveScrollPosition(): void {
    if (!active || snapshotOwner !== searchSnapshotOwner) return
    if (!scrollViewport?.element() || scrollFrame) return
    scrollFrame = requestAnimationFrame(() => {
      scrollFrame = 0
      if (!active || snapshotOwner !== searchSnapshotOwner) return
      pendingScrollTop = scrollViewport?.element()?.scrollTop ?? pendingScrollTop
      if (searchSnapshot) searchSnapshot = { ...searchSnapshot, scrollTop: pendingScrollTop }
      else saveSnapshot()
    })
  }

  // 外壳可能先创建接替实例，再销毁旧实例；会话不能只在销毁时交接。
  $effect(() => {
    keyword; resultKeyword; results; biliResults; activeCategory; sourceFilter; filterLong; loading; searchError
    if (active) untrack(saveSnapshot)
  })
  $effect(() => {
    if (!active) return
    const scroller = scrollViewport?.element()
    scroller?.addEventListener('scroll', saveScrollPosition, { passive: true })
    return () => scroller?.removeEventListener('scroll', saveScrollPosition)
  })

  onMount(async () => {
    if (!initial) return
    if (initial.loading) await doSearch()
    await tick()
    if (destroyed) return
    const scroller = scrollViewport?.element(); if (scroller) scroller.scrollTop = initial.scrollTop
  })
  onDestroy(() => { destroyed = true; requestId++; if (scrollFrame) cancelAnimationFrame(scrollFrame); saveSnapshot() })

  function resetResults(): void {
    results = { songs: [], artists: [], playlists: [] }; biliResults = []; importNotice = ''
  }

  function resetScrollToTop(): void {
    const scroller = scrollViewport?.element(); if (scroller) scroller.scrollTop = 0
    pendingScrollTop = 0; if (searchSnapshot) searchSnapshot = { ...searchSnapshot, scrollTop: 0 }
  }

  function clearSearch(): void {
    suggesting = false
    // Invalidate an already running search. Its promise may still resolve, but
    // the request id gate below prevents stale results from repopulating UI.
    requestId++
    keyword = ''; resultKeyword = ''; loading = false; searchError = ''
    resetResults(); resetScrollToTop()
  }

  function handleInput(value: string): void {
    if (!value.trim()) clearSearch()
    else { suggesting = true; requestId++; loading = false }
  }
  /** 只凭 BV 号也能进队列：标题用 BV 号兜底，拿到真实元数据后由播放器显示 */
  function importedTrack(bvid: string): Song {
    return biliTrack({ bvid, title: bvid, uploader: 'B 站视频', duration: 0 }) as unknown as Song
  }

  /** 链接导入：识别成功就直接进内容，识别失败只提示，不影响普通搜索 */
  async function importLink(kw: string, currentRequest: number): Promise<boolean> {
    const target = parseMusicLink(kw)
    if (!target) return false
    if (target.kind === 'unsupported') {
      resetResults()
      importNotice = target.reason
      loading = false
      return true
    }
    if (target.kind === 'bilibili') {
      resetResults()
      biliResults = [importedTrack(target.bvid)]
      loading = false
      return true
    }
    if (target.kind === 'netease-playlist') {
      resetResults()
      loading = false
      onOpenPlaylist?.(Number(target.id), true)
      return true
    }
    try {
      const tracks = await musicService.getTracks([Number(target.id)])
      if (currentRequest !== requestId) return true
      resetResults()
      loading = false
      if (!tracks.length) { importNotice = '没有找到这首歌曲'; return true }
      results = { songs: tracks, artists: [], playlists: [] }
      player.playQueue(tracks, 0)
    } catch {
      if (currentRequest !== requestId) return true
      loading = false
      importNotice = '歌曲导入失败，请稍后重试'
    }
    return true
  }

  async function doSearch(): Promise<void> {
    if (composing) return; suggesting = false
    const kw = keyword.trim()
    if (!kw) { clearSearch(); return }
    const currentRequest = ++requestId
    loading = true; resultKeyword = kw
    searchError = ''
    resetResults()
    if (await importLink(kw, currentRequest) || currentRequest !== requestId) return
    // 历史由起始页自己读；这里只负责写入
    rememberSearch(kw, readSearchHistory())
    // B 站并行、不阻塞网易云先出结果；它自己失败就只是少一段结果
    if (biliPreviewAvailable()) {
      void searchProvider(BILIBILI_PROVIDER_ID, kw).then(result => {
        if (currentRequest !== requestId) return
        const seen = new Set<string>()
        biliResults = (result.songs as Song[]).filter(track => seen.has(String(track.id)) ? false : !!seen.add(String(track.id)))
      }).catch(() => {})
    }
    try {
      const searchResults = await musicService.search(kw, { songLimit: 30, artistLimit: 16, playlistLimit: 16 })
      if (currentRequest !== requestId) return
      results = searchResults
      // Give the result list one paint first, then prewarm only the first few playlists.
      // Mobile pointerdown has almost no lead time before click, so passive preheat is
      // what makes the first playlist entry actually hit the shared detail cache.
      setTimeout(() => {
        if (currentRequest !== requestId) return
        router.prefetchPlaylists(searchResults.playlists.map(playlist => playlist.id), 4)
      }, 120)
    } catch {
      if (currentRequest === requestId) { resetResults(); searchError = '搜索失败，请重试' }
    }
    if (currentRequest === requestId) loading = false
  }

  function runQuery(term: string): void {
    keyword = term
    resetScrollToTop()
    void doSearch()
  }

  function trackDurationMs(track: Song): number {
    return Number(track.durationMs || track.dt || 0)
  }

  // filterLong 隐藏 B 站长视频/教程与长音频；其余排序保持原服务结果顺序
  const LONG_AUDIO_LIMIT_MS = 15 * 60 * 1000
  const visibleNeteaseSongs = $derived(filterLong ? results.songs.filter(track => trackDurationMs(track) <= LONG_AUDIO_LIMIT_MS) : results.songs)
  const visibleBili = $derived(filterLong ? biliResults.filter(track => trackDurationMs(track) <= LONG_AUDIO_LIMIT_MS) : biliResults)
  // 结果展示交给搜索专用行组件；搜索词、分类、来源筛选与请求逻辑仍在本页
  const songRows = $derived(toSongRows(visibleNeteaseSongs))
  const biliRows = $derived(toSongRows(visibleBili))
  // 综合与单曲共用同一个混排列表：两个音源交替插入，靠行内微标签分来源，不再按平台分段
  function interleaveRows(a: SongRowData[], b: SongRowData[]): SongRowData[] {
    const merged: SongRowData[] = []
    for (let i = 0; i < Math.max(a.length, b.length); i += 1) {
      const first = a[i]
      const second = b[i]
      if (first) merged.push(first)
      if (second) merged.push(second)
    }
    return merged
  }

  function playSong(track: Song | null | undefined): void {
    player.playTrack(track, 0)
  }

  /** 混排列表播放：整个列表进队列，跨音源也能连着放 */
  function playMixed(index: number): void {
    const tracks = mixedRows.map(row => row.source as Song)
    if (tracks.length) player.playQueue(tracks, Math.max(0, index))
  }

  function playRow(row: SongRowData): void {
    const index = mixedRows.findIndex(entry => entry.id === row.id)
    playMixed(index >= 0 ? index : 0)
  }

  function queueNextTrack(track: CompactTrackInput): void {
    if (!player.queue.length) { player.playQueue([track], 0); toast.info('开始播放') }
    else { player.playNext(track); toast.success('已设为下一首播放') }
  }

  function queueNextRow(row: SongRowData): void {
    queueNextTrack(row.source as CompactTrackInput)
  }

  function prefetchPlaylist(id: SongId): void {
    router.prefetchPlaylist(Number(id))
  }

  // 音源筛选只在 B 站可用时出现：不可用就直接按「网易云」展示，不摆一个点不动的筛选项
  const sourceOptions = $derived<Array<{ key: SourceKey; label: string }>>(biliPreviewAvailable()
    ? [{ key: 'all', label: '全部' }, { key: 'netease', label: '网易云' }, { key: 'bilibili', label: 'B站' }]
    : [])
  const showNetease = $derived(sourceFilter !== 'bilibili')
  const showBilibili = $derived(sourceFilter !== 'netease' && visibleBili.length > 0)
  const mixedRows = $derived(showNetease && showBilibili
    ? interleaveRows(songRows, biliRows)
    : showBilibili ? biliRows : showNetease ? songRows : [])
  const hasAnyResult = $derived(visibleNeteaseSongs.length + results.artists.length + results.playlists.length + visibleBili.length > 0)
  const emptySourceNotice = $derived(sourceFilter === 'bilibili' && !visibleBili.length)

  // 最佳匹配按现有相关性结果取第一条，不强行指定平台；综合单曲网格会去掉与最佳匹配重复的一项
  const heroTrack = $derived<{ kind: 'netease' | 'bilibili'; track: Song } | null>(
    showNetease && visibleNeteaseSongs.length ? { kind: 'netease', track: visibleNeteaseSongs[0]! }
      : showBilibili && visibleBili.length ? { kind: 'bilibili', track: visibleBili[0]! } : null,
  )

  function playHero(): void {
    if (mixedRows.length) playMixed(0)
    else if (heroTrack) playSong(heroTrack.track)
  }

  function queueNextHero(): void {
    if (!heroTrack) return
    queueNextTrack(heroTrack.track as CompactTrackInput)
  }

  function showAll(category: 'songs' | 'artists' | 'playlists'): void {
    activeCategory = category
  }

  function toggleFilterLong(): void {
    filterLong = !filterLong
    toast.info(filterLong ? '已隐藏 >15 分钟的长音频 / 教程' : '已显示全部时长结果')
  }

  // 分类按当前数据动态出现；没有内容的分类不展示（专辑暂无可信数据源，故不出现在列表里）
  const searchCategories = $derived([
    { key: 'all' as CategoryKey, label: '综合', count: visibleNeteaseSongs.length + visibleBili.length + results.artists.length + results.playlists.length },
    { key: 'songs' as CategoryKey, label: '单曲', count: visibleNeteaseSongs.length + visibleBili.length },
    { key: 'artists' as CategoryKey, label: '创作者', count: results.artists.length },
    { key: 'playlists' as CategoryKey, label: '歌单', count: results.playlists.length },
  ].filter(category => category.key === 'all' || category.count > 0))

  function selectSource(key: SourceKey): void {
    sourceFilter = key
    if (key === 'bilibili' && (activeCategory === 'artists' || activeCategory === 'playlists')) activeCategory = 'songs'
    resetScrollToTop()
  }
</script>

<div class="sr-page" aria-busy={loading} bind:this={pageEl}>
  <SearchHeader
    bind:keyword
    {loading}
    showControls={keyword.trim() !== '' && !loading && !searchError && !suggesting}
    {sourceOptions}
    {sourceFilter}
    categories={searchCategories}
    {activeCategory}
    {filterLong}
    onSearch={() => { resetScrollToTop(); void doSearch() }}
    onClear={clearSearch}
    onInput={handleInput}
    onCompositionStart={() => { composing = true }}
    onCompositionEnd={() => { composing = false; suggesting = true }}
    onSelectSource={(key) => selectSource(key as SourceKey)}
    onSelectCategory={(key) => { activeCategory = key as CategoryKey; resetScrollToTop() }}
    onToggleFilterLong={toggleFilterLong}
  />
  <SearchSuggestions {keyword} active={active && suggesting && !composing} onSelect={runQuery} />

  {#if loading}
    <PageState kind="loading" message="正在搜索…" />
  {:else if searchError}
    <PageState kind="error" icon="search" message={searchError} onRetry={() => { resetScrollToTop(); void doSearch() }} />
  {:else if keyword.trim() === ''}
    <SearchStartView onQuery={runQuery} onFocusInput={focusSearchInput} {importNotice} />
  {:else if suggesting}
    <div class="sr-suggest-blank" aria-hidden="true"></div>
  {:else if emptySourceNotice}
    <PageState icon="search" message={filterLong && biliResults.length ? '当前筛选条件下暂无结果' : 'B 站暂无可播放结果'} />
  {:else if !hasAnyResult}
    <PageState icon="search" message="未找到相关结果" />
  {:else}
    {#if importNotice}<p class="sr-notice" role="alert">{importNotice}</p>{/if}
    {#if activeCategory === 'all'}
      <SearchOverview
        {heroTrack}
        tracks={mixedRows}
        artists={results.artists}
        playlists={results.playlists}
        keyword={resultKeyword}
        rowActions={songActions?.bindRow ?? null}
        onPlayHero={playHero}
        onNextHero={queueNextHero}
        onNextTrack={queueNextRow}
        onPlayRow={playRow}
        {onOpenArtist}
        {onOpenAlbum}
        {onOpenPlaylist}
        onPrefetchPlaylist={prefetchPlaylist}
        onShowAll={showAll}
      />
    {:else if activeCategory === 'songs'}
      <div class="sr-canvas">
        <SearchTrackSurface rows={mixedRows} variant="full" keyword={resultKeyword} rowActions={songActions?.bindRow ?? null} onPlay={playRow} onNext={queueNextRow} {onOpenArtist} />
      </div>
    {:else if activeCategory === 'artists'}
      <div class="sr-canvas">
        <SearchCollections artists={results.artists} category="artists" {onOpenArtist} />
      </div>
    {:else if activeCategory === 'playlists'}
      <div class="sr-canvas">
        <SearchCollections playlists={results.playlists} category="playlists" {onOpenPlaylist} onPrefetchPlaylist={prefetchPlaylist} />
      </div>
    {/if}
  {/if}
  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .sr-page { width: min(100%, 1080px); display: grid; gap: 0; margin: 0 auto; padding-bottom: 28px; min-width: 0; overflow-x: clip; }
  .sr-canvas { display: grid; gap: 28px; min-width: 0; }
  .sr-notice { margin: 0 0 14px; color: var(--danger); font-size: 13px; }
  :global(html.mobile-runtime) .sr-page { width: 100%; }
  :global(html.mobile-runtime) .sr-canvas { gap: 22px; }
</style>
