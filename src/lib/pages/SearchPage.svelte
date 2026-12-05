<script module lang="ts">
  import type { SearchResult, Song as ModuleSong } from '../types/music.ts'
  type CategoryKey = 'all' | 'songs' | 'artists' | 'playlists'
  type SourceKey = 'all' | 'netease' | 'bilibili'
  interface SearchSnapshot { keyword: string; results: SearchResult; biliResults: ModuleSong[]; activeCategory: CategoryKey; sourceFilter: SourceKey; scrollTop: number; loading: boolean; searchError: string }
  let searchSnapshot: SearchSnapshot | null = null
  let searchSnapshotOwner = 0
</script>

<script lang="ts">
  import { onMount, onDestroy, tick, untrack } from 'svelte'
  import type { Song, SongId } from '../types/music.ts'
  import { musicService, searchProvider, BILIBILI_PROVIDER_ID } from '../music/service.ts'
  import { player } from '../stores/player.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { formatDuration } from '../format.ts'
  import { coverUrl as imageCoverUrl } from '../utils/image.ts'
  import ArtistNames from '../components/ArtistNames.svelte'
  import SongListActions from '../components/SongListActions.svelte'
  import { getScrollViewport } from '../app/scroll-viewport.ts'
  import SongList from '../components/SongList.svelte'
  import { toSongRows, type SongRowData } from '../components/song-row.ts'
  import Icon from '../components/ui/Icon.svelte'
  import { biliTrack } from '../player/bilibili-track.ts'
  import { biliPreviewAvailable } from '../player/bilibili-transport.ts'
  import { parseMusicLink } from '../search/links.ts'
  import { clearSearchHistory, forgetSearch, readSearchHistory, rememberSearch } from '../search/history.ts'

  interface ArtistRefish { id?: SongId; name: string }
  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  /** 分类入口都是真实搜索词，点了就搜；不做装饰性按钮 */
  const DISCOVER: Array<{ label: string; hint: string; query: string; tone: string }> = [
    { label: 'ACG', hint: '游戏与动漫', query: 'ACG', tone: '#7a6da8' },
    { label: '纯音乐', hint: '专注与放松', query: '纯音乐', tone: '#4f7d86' },
    { label: 'Live', hint: '现场演出', query: 'Live', tone: '#9a7350' },
    { label: '同人音乐', hint: '创作者作品', query: '同人音乐', tone: '#6f6aa0' },
    { label: '翻唱', hint: '不同的声音', query: '翻唱', tone: '#5b7d5f' },
    { label: '游戏 OST', hint: '游戏原声', query: '游戏原声', tone: '#56688f' },
  ]

  let { onOpenArtist, onOpenAlbum, onOpenPlaylist, active = true }: {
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
  let loading = $state(false)
  let searchError = $state(initial?.searchError || '')
  let biliResults = $state<Song[]>(initial?.biliResults || [])
  // 网易云音乐热歌榜；搜索起始页给一个不用打字就能听的入口
  const HOT_CHART_ID = '3778678'
  let hotSongs = $state<Song[]>([])
  let hotState = $state<'idle' | 'loading' | 'ready' | 'error'>('idle')
  let results = $state<SearchResult>(initial?.results || { songs: [], artists: [], playlists: [] })
  let activeCategory = $state<CategoryKey>(initial?.activeCategory || 'all')
  let sourceFilter = $state<SourceKey>(initial?.sourceFilter || 'all')
  let history = $state<string[]>(readSearchHistory())
  let importNotice = $state('')
  let requestId = 0
  let destroyed = false
  let songActions = $state<{ bindRow: RowBinder } | null>(null)
  let searchInput = $state<HTMLInputElement | null>(null)

  function focusSearchInput(): void {
    searchInput?.focus()
  }

  function saveSnapshot(): void {
    if (!active || snapshotOwner !== searchSnapshotOwner) return
    searchSnapshot = { keyword, results: $state.snapshot(results), activeCategory, sourceFilter, biliResults: $state.snapshot(biliResults),
      scrollTop: scrollViewport?.element()?.scrollTop ?? searchSnapshot?.scrollTop ?? 0, loading, searchError }
  }

  // 外壳可能先创建接替实例，再销毁旧实例；会话不能只在销毁时交接。
  $effect(() => {
    keyword; results; biliResults; activeCategory; sourceFilter; loading; searchError
    if (active) untrack(saveSnapshot)
  })
  $effect(() => {
    if (!active) return
    const scroller = scrollViewport?.element()
    scroller?.addEventListener('scroll', saveSnapshot, { passive: true })
    return () => scroller?.removeEventListener('scroll', saveSnapshot)
  })

  onMount(async () => {
    void loadHotSongs()
    if (!initial) return
    if (initial.loading) await doSearch()
    await tick()
    if (destroyed) return
    const scroller = scrollViewport?.element()
    if (scroller) scroller.scrollTop = initial.scrollTop
  })
  onDestroy(() => {
    destroyed = true
    requestId++
    saveSnapshot()
  })

  function resetResults(): void {
    results = { songs: [], artists: [], playlists: [] }
    biliResults = []
    importNotice = ''
  }

  function clearSearch(): void {
    // Invalidate an already running search. Its promise may still resolve, but
    // the request id gate below prevents stale results from repopulating UI.
    requestId++
    keyword = ''
    loading = false
    searchError = ''
    resetResults()
  }

  /** 只凭 BV 号也能进队列：标题用 BV 号兜底，拿到真实元数据后由播放器显示 */
  function importedTrack(bvid: string): Song {
    return biliTrack({ bvid, title: bvid, uploader: 'B 站视频', duration: 0 }) as unknown as Song
  }

  /** 链接导入：识别成功就直接进内容，识别失败只提示，不影响普通搜索 */
  async function importLink(kw: string): Promise<boolean> {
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
      resetResults()
      loading = false
      if (!tracks.length) { importNotice = '没有找到这首歌曲'; return true }
      results = { songs: tracks, artists: [], playlists: [] }
      player.playQueue(tracks, 0)
    } catch {
      loading = false
      importNotice = '歌曲导入失败，请稍后重试'
    }
    return true
  }

  async function doSearch(): Promise<void> {
    const kw = keyword.trim()
    if (!kw) { clearSearch(); return }
    const currentRequest = ++requestId
    loading = true
    searchError = ''
    resetResults()
    if (await importLink(kw)) return
    history = rememberSearch(kw, history)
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
    void doSearch()
  }

  function removeHistory(term: string): void {
    history = forgetSearch(term, history)
  }

  function clearHistory(): void {
    history = clearSearchHistory()
  }

  // 结果展示交给共享列表；搜索词、分类、来源筛选与请求逻辑仍在本页
  const songRows = $derived(toSongRows(results.songs))
  const biliRows = $derived(toSongRows(biliResults))
  const hotRows = $derived(toSongRows(hotSongs))
  // 综合与单曲共用同一个混排列表：两个音源交替插入，靠行内图标分来源，不再按平台分段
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

  async function loadHotSongs(): Promise<void> {
    if (hotState !== 'idle') return
    hotState = 'loading'
    try {
      const chart = await musicService.getPlaylist(HOT_CHART_ID as SongId)
      hotSongs = (chart?.tracks ?? []).slice(0, 10)
      hotState = hotSongs.length ? 'ready' : 'error'
    } catch {
      hotState = 'error'
    }
  }

  function playSong(track: Song | null | undefined): void {
    player.playTrack(track, 0)
  }

  // 热榜整榜进队列，从点的这首开始
  function playHot(index: number): void {
    if (hotSongs.length) player.playQueue(hotSongs, Math.max(0, index))
  }

  /** 混排列表播放：整个列表进队列，跨音源也能连着放 */
  function playMixed(index: number): void {
    const tracks = mixedRows.map(row => row.source as Song)
    if (tracks.length) player.playQueue(tracks, Math.max(0, index))
  }

  function playAllSongs(): void {
    playMixed(0)
  }

  /** B 站视频格 / 音乐视频页：按 B 站结果自身排队 */
  function playBili(index: number): void {
    if (biliResults.length) player.playQueue(biliResults, Math.max(0, index))
  }

  function prefetchPlaylist(id: SongId): void {
    router.prefetchPlaylist(Number(id))
  }

  // 音源筛选只在 B 站可用时出现：不可用就直接按「网易云」展示，不摆一个点不动的筛选项
  const sourceOptions = $derived<Array<{ key: SourceKey; label: string }>>(biliPreviewAvailable()
    ? [{ key: 'all', label: '全部音源' }, { key: 'netease', label: '网易云音乐' }, { key: 'bilibili', label: 'Bilibili' }]
    : [])
  const showNetease = $derived(sourceFilter !== 'bilibili')
  const showBilibili = $derived(sourceFilter !== 'netease' && biliResults.length > 0)
  // 综合与单曲共用同一个混排列表：两个音源交替插入，靠行内图标区分来源，不按平台分段
  const mixedRows = $derived(showNetease && showBilibili
    ? interleaveRows(songRows, biliRows)
    : showBilibili ? biliRows : songRows)
  const hasAnyResult = $derived(results.songs.length + results.artists.length + results.playlists.length + biliResults.length > 0)
  const emptySourceNotice = $derived(sourceFilter === 'bilibili' && !biliResults.length)

  // 最佳匹配按现有相关性结果取第一条，不强行指定平台
  const heroTrack = $derived<{ kind: 'netease' | 'bilibili'; track: Song } | null>(
    showNetease && results.songs.length ? { kind: 'netease', track: results.songs[0]! } : biliResults.length ? { kind: 'bilibili', track: biliResults[0]! } : null,
  )

  // 分类按当前数据动态出现；没有内容的分类不展示（专辑暂无可信数据源，故不出现在列表里）
  const searchCategories = $derived([
    { key: 'all' as CategoryKey, label: '综合', count: results.songs.length + biliResults.length + results.artists.length + results.playlists.length },
    { key: 'songs' as CategoryKey, label: '单曲', count: results.songs.length + biliResults.length },
    { key: 'artists' as CategoryKey, label: '创作者', count: results.artists.length },
    { key: 'playlists' as CategoryKey, label: '歌单', count: results.playlists.length },
  ].filter(category => category.key === 'all' || category.count > 0))

  function selectSource(key: SourceKey): void {
    sourceFilter = key
    if (key === 'bilibili' && (activeCategory === 'artists' || activeCategory === 'playlists')) activeCategory = 'songs'
  }
</script>

<div class="sr-page" aria-busy={loading}>
  <header class="sr-intro">
    <span class="sr-eyebrow">SEARCH</span>
    <h1>搜索</h1>
    <p>网易云与 B 站，一起找</p>
  </header>

  <form class="sr-bar" onsubmit={(e) => { e.preventDefault(); void doSearch() }}>
    <button class="sr-bar__submit" type="submit" disabled={!keyword.trim() || loading} aria-label="搜索"><Icon name="search" size={18} strokeWidth={1.8} /></button>
    <input
      class="sr-bar__input"
      type="search"
      aria-label="搜索音乐"
      enterkeyhint="search"
      placeholder="搜索歌曲、歌手、专辑或粘贴 BV 链接"
      bind:this={searchInput}
      bind:value={keyword}
      oninput={(event) => { if (!(event.currentTarget as HTMLInputElement).value.trim()) clearSearch() }}
    />
    {#if keyword}
      <button type="button" class="sr-bar__clear" onclick={clearSearch} aria-label="清空搜索"><Icon name="close" size={15} strokeWidth={2} /></button>
    {/if}
  </form>

  {#if keyword.trim() !== '' && !loading && !searchError}
    <div class="sr-controls">
      {#if sourceOptions.length}
        <div class="sr-sources" role="group" aria-label="音源筛选">
          {#each sourceOptions as option (option.key)}
            <button type="button" class:active={sourceFilter === option.key} aria-pressed={sourceFilter === option.key} onclick={() => selectSource(option.key)}>{option.label}</button>
          {/each}
        </div>
      {/if}
      <div class="sr-cats" role="group" aria-label="内容分类">
        {#each searchCategories as category (category.key)}
          <button type="button" class:active={activeCategory === category.key} aria-current={activeCategory === category.key} onclick={() => activeCategory = category.key}>
            {category.label}<em>{category.count}</em>
          </button>
        {/each}
      </div>
    </div>
  {/if}

  {#if loading}
    <div class="sr-loading"><span class="sr-spinner" aria-hidden="true"></span><span>正在搜索…</span></div>
  {:else if searchError}
    <div class="sr-state" role="alert"><p>{searchError}</p><button type="button" class="sr-state__action" onclick={() => void doSearch()}>重试</button></div>
  {:else if keyword.trim() === ''}
    <section class="sr-start" aria-label="搜索起始页">
      {#if history.length}
        <header class="sr-block-head"><h2>最近搜索</h2><button type="button" onclick={clearHistory}>清空</button></header>
        <ul class="sr-history">
          {#each history as term (term)}
            <li>
              <button type="button" class="sr-history__term" onclick={() => runQuery(term)}>
                <Icon name="clock" size={16} strokeWidth={1.6} />
                <span>{term}</span>
              </button>
              <button type="button" class="sr-history__remove" aria-label={`删除搜索记录 ${term}`} onclick={() => removeHistory(term)}>
                <Icon name="close" size={14} strokeWidth={2} />
              </button>
            </li>
          {/each}
        </ul>
      {/if}

      {#if hotState !== 'error'}
        <header class="sr-block-head">
          <h2>歌曲热榜</h2>
          {#if hotState === 'ready'}<button type="button" onclick={() => playHot(0)}>播放全部</button>{/if}
        </header>
        {#if hotState === 'ready'}
          <ol class="sr-heat">
            {#each hotRows as row, index (row.id ?? index)}
              <li>
                <button type="button" class="sr-heat__item" onclick={() => playHot(index)}>
                  <span class="sr-heat__rank" aria-hidden="true">{index + 1}</span>
                  <span class="sr-heat__copy">
                    <strong>{row.name || '未知歌曲'}</strong>
                    <small>{row.artists.map(artist => artist.name).filter(Boolean).join(' / ') || '未知歌手'}</small>
                  </span>
                </button>
              </li>
            {/each}
          </ol>
        {:else}
          <p class="sr-heat-loading">正在加载热歌榜…</p>
        {/if}
      {/if}

      <header class="sr-block-head"><h2>探索音乐</h2></header>
      <div class="sr-discover">
        {#each DISCOVER as item (item.label)}
          <button type="button" class="sr-discover__tile" style={`--tile:${item.tone}`} onclick={() => runQuery(item.query)}>
            <strong>{item.label}</strong>
            <small>{item.hint}</small>
          </button>
        {/each}
      </div>

      <button type="button" class="sr-import" onclick={focusSearchInput}>
        <span class="sr-import__icon" aria-hidden="true"><Icon name="link" size={18} strokeWidth={1.6} /></span>
        <span class="sr-import__copy"><strong>从链接导入音乐</strong><small>支持网易云音乐链接与 Bilibili 视频链接</small></span>
        <Icon name="chevron-right" size={18} strokeWidth={1.6} />
      </button>
      {#if importNotice}<p class="sr-notice" role="alert">{importNotice}</p>{/if}
    </section>
  {:else if emptySourceNotice}
    <div class="sr-state"><Icon name="search" size={42} strokeWidth={1.2} /><p>B 站暂无可播放结果</p></div>
  {:else if !hasAnyResult}
    <div class="sr-state"><Icon name="search" size={42} strokeWidth={1.2} /><p>未找到相关结果</p></div>
  {:else}
    {#if importNotice}<p class="sr-notice" role="alert">{importNotice}</p>{/if}

    {#if activeCategory === 'all'}
      <div class="sr-canvas">
        {#if heroTrack}
          <section class="sr-hero" aria-label="最佳匹配">
            <div class="sr-hero__feature">
              <button type="button" class="sr-hero__art" onclick={() => mixedRows.length ? playMixed(0) : playSong(heroTrack.track)}>
                {#if heroTrack.track.al?.picUrl || heroTrack.track.picUrl}
                  <img src={imageCoverUrl(heroTrack.track.al?.picUrl || heroTrack.track.picUrl, 300)} alt="" loading="lazy" referrerpolicy="no-referrer" />
                {:else}
                  <span class="sr-ph">♫</span>
                {/if}
              </button>
              <div class="sr-hero__copy">
                <span class="sr-kicker">最佳匹配{heroTrack.kind === 'bilibili' ? ' · B 站' : ''}</span>
                <strong>{heroTrack.track.name}</strong>
                <em><ArtistNames artists={(heroTrack.track.ar || heroTrack.track.artists || []) as ArtistRefish[]} {onOpenArtist} /></em>
                <div class="sr-hero__actions">
                  <button type="button" class="sr-play" onclick={() => mixedRows.length ? playMixed(0) : playSong(heroTrack.track)}><Icon name="play" size={14} />播放</button>
                  {#if mixedRows.length > 1}<button type="button" class="sr-ghost" onclick={playAllSongs}>播放全部</button>{/if}
                </div>
              </div>
            </div>
          </section>
        {/if}

        {#if mixedRows.length}
          <section class="sr-block">
            <header class="sr-block-head"><h2>音乐</h2>{#if mixedRows.length > 20}<button type="button" onclick={() => activeCategory = 'songs'}>查看全部</button>{/if}</header>
            <div class="playlist-track-surface">
            <SongList rows={mixedRows.slice(0, 20)} currentId={player.id} rowActions={songActions?.bindRow ?? null} showSource onPlay={(row) => playMixed(mixedRows.findIndex(entry => entry.id === row.id))} {onOpenArtist} {onOpenAlbum} />
            </div>
          </section>
        {/if}

        {#if showBilibili}
          <section class="sr-block">
            <header class="sr-block-head"><h2>B 站音乐</h2><button type="button" onclick={() => { selectSource('bilibili'); activeCategory = 'songs' }}>查看全部</button></header>
            <div class="sr-videos">
              {#each biliResults.slice(0, 3) as track, i (track.id)}
                <button type="button" class="sr-video" onclick={() => playBili(i)}>
                  <span class="sr-video__cover">
                    {#if track.al?.picUrl}
                      <img src={imageCoverUrl(track.al.picUrl, 400)} alt="" loading="lazy" referrerpolicy="no-referrer" />
                    {:else}
                      <span class="sr-ph"><Icon name="music" size={20} /></span>
                    {/if}
                    <em class="sr-video__dur">{formatDuration(track.dt)}</em>
                  </span>
                  <strong>{track.name}</strong>
                  <small>{track.ar?.[0]?.name || 'B 站'}</small>
                </button>
              {/each}
            </div>
          </section>
        {/if}

        <div class="sr-split">
          {#if showNetease && results.artists.length}
            <section class="sr-block">
              <header class="sr-block-head"><h2>相关创作者</h2><button type="button" onclick={() => activeCategory = 'artists'}>查看全部</button></header>
              <div class="sr-people">
                {#each results.artists.slice(0, 8) as artist (artist.id)}
                  <button type="button" class="sr-person" onclick={() => onOpenArtist?.(artist.id)}>
                    {#if artist.picUrl}<img src={imageCoverUrl(artist.picUrl, 160)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="sr-person__ph">{artist.name?.charAt(0) || '?'}</span>{/if}
                    <strong>{artist.name}</strong>
                    <small>{artist.musicSize || 0} 首</small>
                  </button>
                {/each}
              </div>
            </section>
          {/if}

          {#if showNetease && results.playlists.length}
            <section class="sr-block">
              <header class="sr-block-head"><h2>相关歌单</h2><button type="button" onclick={() => activeCategory = 'playlists'}>查看全部</button></header>
              <div class="sr-playlists">
                {#each results.playlists.slice(0, 8) as pl (pl.id)}
                  <button type="button" class="sr-playlist"
                    onpointerenter={() => prefetchPlaylist(pl.id)}
                    onpointerdown={() => prefetchPlaylist(pl.id)}
                    onfocus={() => prefetchPlaylist(pl.id)}
                    onclick={() => onOpenPlaylist?.(pl.id, true, pl)}
                  >
                    {#if pl.picUrl}<img src={imageCoverUrl(pl.picUrl, 200)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="sr-ph">♫</span>{/if}
                    <strong>{pl.name}</strong>
                    <small>{pl.creator || '歌单'} · {pl.trackCount} 首</small>
                  </button>
                {/each}
              </div>
            </section>
          {/if}
        </div>
      </div>
    {:else if activeCategory === 'songs'}
      <div class="sr-canvas">
        <section class="sr-block">
          <header class="sr-block-head"><h2>全部单曲</h2><button type="button" onclick={playAllSongs}>播放全部</button></header>
          <div class="playlist-track-surface">
          <SongList rows={mixedRows} currentId={player.id} rowActions={songActions?.bindRow ?? null} showSource onPlay={(row) => playMixed(mixedRows.findIndex(entry => entry.id === row.id))} {onOpenArtist} {onOpenAlbum} />
          </div>
        </section>
      </div>
    {:else if activeCategory === 'artists'}
      <div class="sr-canvas">
        <section class="sr-block">
          <header class="sr-block-head"><h2>创作者</h2><span>{results.artists.length}</span></header>
          <div class="sr-people sr-people--grid">
            {#each results.artists as artist (artist.id)}
              <button type="button" class="sr-person" onclick={() => onOpenArtist?.(artist.id)}>
                {#if artist.picUrl}<img src={imageCoverUrl(artist.picUrl, 160)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="sr-person__ph">{artist.name?.charAt(0) || '?'}</span>{/if}
                <strong>{artist.name}</strong>
                <small>{artist.musicSize || 0} 首</small>
              </button>
            {/each}
          </div>
        </section>
      </div>
    {:else if activeCategory === 'playlists'}
      <div class="sr-canvas">
        <section class="sr-block">
          <header class="sr-block-head"><h2>歌单</h2><span>{results.playlists.length}</span></header>
          <div class="sr-playlists sr-playlists--grid">
            {#each results.playlists as pl (pl.id)}
              <button type="button" class="sr-playlist"
                onpointerenter={() => prefetchPlaylist(pl.id)}
                onpointerdown={() => prefetchPlaylist(pl.id)}
                onfocus={() => prefetchPlaylist(pl.id)}
                onclick={() => onOpenPlaylist?.(pl.id, true, pl)}
              >
                {#if pl.picUrl}<img src={imageCoverUrl(pl.picUrl, 200)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="sr-ph">♫</span>{/if}
                <strong>{pl.name}</strong>
                <small>{pl.creator || '歌单'} · {pl.trackCount} 首</small>
              </button>
            {/each}
          </div>
        </section>
      </div>
    {/if}
  {/if}
  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .sr-page { width: min(100%, 1080px); display: grid; gap: 22px; margin: 0 auto; padding-bottom: 28px; min-width: 0; overflow-x: clip; }
  /* 搜索结果没有「添加时间」，去掉这一列，避免整列都是 — */
  .sr-page :global(.playlist-track-table .col-added) { display: none; }
  .sr-intro { display: grid; gap: 4px; padding: 2px 2px 0; }
  .sr-eyebrow { color: var(--accent); font-size: 10px; font-weight: 700; letter-spacing: .16em; }
  .sr-intro h1 { margin: 0; color: var(--text); font-size: clamp(26px, 2.2vw, 34px); line-height: 1.15; letter-spacing: -.03em; }
  .sr-intro p { margin: 0; color: var(--text-secondary); font-size: 13px; }

  .sr-bar { position: sticky; top: 0; z-index: 12; display: flex; align-items: center; gap: 4px; height: 56px; margin: 0; padding: 0 10px 0 2px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: color-mix(in srgb, var(--bg-surface) 96%, transparent); backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px); transition: border-color var(--dur-fast); }
  .sr-bar:focus-within { border-color: color-mix(in srgb, var(--border) 70%, var(--text-tertiary)); }
  .sr-bar__submit { flex: none; display: grid; place-items: center; width: 46px; height: 46px; border: 0; border-radius: var(--radius-md); background: transparent; color: var(--text-secondary); cursor: pointer; }
  .sr-bar__submit:disabled { cursor: default; }
  .sr-bar__input { flex: 1; min-width: 0; border: 0; background: none; outline: none; color: var(--text); font-size: 15px; line-height: 22px; -webkit-appearance: none; appearance: none; }
  .sr-bar__input:focus, .sr-bar__input:focus-visible { outline: none; }
  :global(html.mobile-runtime) .sr-bar__input:focus-visible { outline: none; }
  /* 全局 input:focus-visible 的红框优先级更高（html:not(.mobile-runtime) ...），这里用更高特指度压回去 */
  :global(html:not(.mobile-runtime) .sr-bar .sr-bar__input:focus-visible) { outline: none; }
  .sr-bar__input::-webkit-search-cancel-button, .sr-bar__input::-webkit-search-decoration { display: none; -webkit-appearance: none; }
  .sr-bar__clear { flex: none; display: grid; place-items: center; width: 34px; height: 34px; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; }
  .sr-bar__clear:hover { background: var(--bg-hover); color: var(--text); }

  .sr-controls { display: grid; gap: 10px; min-width: 0; }
  .sr-sources { display: flex; flex-wrap: wrap; gap: 6px; }
  .sr-sources button { padding: 5px 13px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; cursor: pointer; }
  .sr-sources button:hover { color: var(--text); }
  .sr-sources button.active { border-color: transparent; background: var(--accent-bg); color: var(--accent); }
  .sr-cats { display: flex; gap: 20px; overflow-x: auto; border-bottom: 1px solid var(--border); }
  .sr-cats::-webkit-scrollbar { display: none; }
  .sr-cats button { position: relative; flex: none; display: inline-flex; align-items: center; gap: 5px; min-height: 36px; padding: 0 0 8px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 13px; font-weight: 500; cursor: pointer; }
  .sr-cats button::after { content: ''; position: absolute; left: 0; right: 0; bottom: -1px; height: 2px; border-radius: 999px; background: transparent; }
  .sr-cats button:hover { color: var(--text); }
  .sr-cats button.active { color: var(--text); font-weight: 700; }
  .sr-cats button.active::after { background: var(--accent); }
  .sr-cats em { color: var(--text-tertiary); font-size: 10px; font-style: normal; }

  .sr-canvas { display: grid; gap: 30px; min-width: 0; }
  .sr-block { min-width: 0; display: grid; gap: 10px; align-content: start; }

  /* PC 搜索结果：与移动端同一套行（封面 + 歌名/歌手 + 更多），不再铺 7 列表格。
     整段 :global —— 行与单元格在 SongRow/SongList 里，Svelte 的作用域类挂不到它们。 */
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface) {
    border: 1px solid var(--border);
    border-radius: var(--radius-lg);
    background: var(--bg-surface);
    overflow: hidden;
  }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .track-table),
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .track-table tbody) {
    display: block;
    width: 100%;
    table-layout: fixed;
    border-collapse: separate;
    border-spacing: 0;
  }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface thead),
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface :is(.col-num, .col-album, .col-dur)) { display: none; }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface td) {
    display: block;
    width: auto;
    height: auto;
    padding: 0;
    overflow: visible;
    white-space: normal;
  }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface tbody tr) {
    position: relative;
    display: grid;
    grid-template-columns: 48px minmax(0, 1fr);
    grid-template-rows: 20px 18px;
    align-content: center;
    align-items: center;
    gap: 2px 12px;
    height: auto;
    min-height: 64px;
    padding: 10px 52px 10px 10px;
    border: 0;
  }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface tbody tr::after) {
    content: '';
    position: absolute;
    left: 70px;
    right: 12px;
    bottom: 0;
    height: 1px;
    background: var(--border);
  }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface tbody tr:last-child::after) { content: none; }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .col-cover) { grid-column: 1; grid-row: 1 / 3; width: 48px; }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface :is(.track-cover-img, .track-cover-placeholder)) { width: 48px; height: 48px; border-radius: var(--radius-sm); }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .col-title) { grid-column: 2; grid-row: 1; overflow: hidden; font-size: 15px; font-weight: 500; line-height: 20px; text-overflow: ellipsis; white-space: nowrap; }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .col-artist) { grid-column: 2; grid-row: 2; display: flex; align-items: center; overflow: hidden; color: var(--text-secondary); font-size: 13px; line-height: 18px; white-space: nowrap; }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .m-track-more) {
    position: absolute;
    right: 4px;
    top: 50%;
    translate: 0 -50%;
    display: grid;
    place-items: center;
    width: 36px;
    height: 36px;
  }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .track-empty-row) { display: block; min-height: 96px; }
  :global(html:not(.mobile-runtime) .sr-page .playlist-track-surface .track-empty-row td) { display: flex; align-items: center; justify-content: center; height: 100%; color: var(--text-tertiary); }
  .sr-block-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; min-width: 0; }
  .sr-block-head h2 { margin: 0; font-size: 17px; font-weight: 700; line-height: 1.3; }
  .sr-heat-loading { margin: 0; padding: 18px 4px; color: var(--text-tertiary); font-size: 13px; }
  .sr-heat { display: grid; grid-auto-flow: column; grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: repeat(5, auto); gap: 0 16px; margin: 0; padding: 0; list-style: none; }
  .sr-heat__item { display: flex; align-items: baseline; gap: 8px; width: 100%; min-width: 0; padding: 5px 4px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text); text-align: left; cursor: pointer; transition: background-color var(--dur-fast) var(--ease-out); }
  .sr-heat__item:hover { background: var(--bg-hover); }
  .sr-heat__item:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .sr-heat__rank { flex: none; width: 15px; color: var(--text-tertiary); font-size: 11px; font-variant-numeric: tabular-nums; text-align: right; }
  /* 歌名靠左、歌手靠右对齐，长名字各自省略，不会互相挤掉 */
  .sr-heat__copy { flex: 1; display: flex; align-items: baseline; gap: 8px; min-width: 0; }
  .sr-heat__copy strong { flex: 0 1 auto; min-width: 0; overflow: hidden; font-size: 13px; font-weight: 500; line-height: 1.45; text-overflow: ellipsis; white-space: nowrap; }
  .sr-heat__copy small { flex: 1 1 auto; min-width: 0; overflow: hidden; color: var(--text-tertiary); font-size: 11px; text-align: right; text-overflow: ellipsis; white-space: nowrap; }
  /* 手机上只留前 5 首，单列 */
  :global(html.mobile-runtime) .sr-heat { grid-auto-flow: row; grid-template-columns: minmax(0, 1fr); grid-template-rows: none; gap: 0; }
  :global(html.mobile-runtime) .sr-heat li:nth-child(n + 6) { display: none; }
  .sr-block-head span, .sr-block-head button { flex: none; min-height: 30px; padding: 0; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12px; }
  .sr-block-head button { color: var(--accent); cursor: pointer; }

  .sr-hero { display: grid; gap: 14px; min-width: 0; }
  .sr-hero__feature { display: grid; grid-template-columns: 64px minmax(0, 1fr); gap: 14px; align-items: center; min-width: 0; max-width: 640px; padding: 12px 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: linear-gradient(150deg, color-mix(in srgb, var(--accent) 7%, var(--bg-surface)), var(--bg-surface) 70%); }
  .sr-hero__art { width: 64px; height: 64px; padding: 0; border: 0; border-radius: var(--radius-md); overflow: hidden; background: var(--bg-surface); color: var(--text-tertiary); cursor: pointer; }
  .sr-hero__art img { width: 100%; height: 100%; object-fit: cover; }
  .sr-hero__copy { display: grid; gap: 2px; min-width: 0; align-content: center; }
  .sr-kicker { color: var(--accent); font-size: 10px; font-weight: 700; letter-spacing: .04em; }
  .sr-hero__copy strong { overflow: hidden; font-size: 16px; line-height: 1.25; text-overflow: ellipsis; white-space: nowrap; }
  .sr-hero__copy em { overflow: hidden; color: var(--text-secondary); font-size: 12px; font-style: normal; text-overflow: ellipsis; white-space: nowrap; }
  .sr-hero__actions { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 6px; }
  .sr-play { display: inline-flex; align-items: center; gap: 5px; min-height: 28px; padding: 0 13px; border: 0; border-radius: 999px; background: var(--accent); color: #fff; font-size: 12px; font-weight: 500; cursor: pointer; }
  .sr-ghost { min-height: 28px; padding: 0 11px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; cursor: pointer; }


  .sr-videos { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; min-width: 0; }
  .sr-video { display: grid; gap: 5px; min-width: 0; padding: 0; border: 0; background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .sr-video__cover { position: relative; display: grid; place-items: center; aspect-ratio: 16 / 9; overflow: hidden; border-radius: var(--radius-md); background: var(--bg-surface); color: var(--text-tertiary); }
  .sr-video__cover img { width: 100%; height: 100%; object-fit: cover; }
  .sr-video__dur { position: absolute; right: 6px; bottom: 6px; padding: 0 5px; border-radius: var(--radius-sm); background: rgb(0 0 0 / .62); color: #fff; font-size: 11px; font-style: normal; line-height: 16px; font-variant-numeric: tabular-nums; }
  .sr-video strong { overflow: hidden; display: -webkit-box; font-size: 13px; font-weight: 500; line-height: 18px; overflow-wrap: anywhere; -webkit-box-orient: vertical; -webkit-line-clamp: 2; line-clamp: 2; }
  .sr-video small { overflow: hidden; color: var(--text-tertiary); font-size: 12px; text-overflow: ellipsis; white-space: nowrap; }

  .sr-split { display: grid; gap: 30px; min-width: 0; }
  .sr-people { display: grid; grid-auto-flow: column; grid-auto-columns: 92px; gap: 14px; overflow-x: auto; padding-bottom: 4px; min-width: 0; }
  .sr-people::-webkit-scrollbar { height: 0; }
  .sr-people--grid { grid-auto-flow: row; grid-template-columns: repeat(auto-fill, minmax(96px, 1fr)); grid-auto-columns: auto; overflow: visible; }
  /* 桌面没有「左右滑」这回事：一行排满就换行，别把第 7、8 个藏在横向滚动里 */
  :global(html:not(.mobile-runtime)) .sr-people { grid-auto-flow: row; grid-template-columns: repeat(auto-fill, minmax(96px, 1fr)); overflow: visible; }
  .sr-person { display: grid; justify-items: center; gap: 6px; min-width: 0; padding: 0; border: 0; background: transparent; color: var(--text); cursor: pointer; }
  .sr-person img, .sr-person__ph { width: 76px; height: 76px; border-radius: 50%; object-fit: cover; display: grid; place-items: center; background: var(--bg-surface); color: var(--text-secondary); font-size: 24px; }
  .sr-person strong { overflow: hidden; max-width: 100%; font-size: 13px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .sr-person small { color: var(--text-tertiary); font-size: 11px; }

  .sr-playlists { display: grid; grid-template-columns: repeat(auto-fill, minmax(128px, 1fr)); gap: 18px 12px; min-width: 0; }
  .sr-playlists--grid { grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); }
  .sr-playlist { display: grid; gap: 6px; min-width: 0; padding: 0; border: 0; background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .sr-playlist img, .sr-playlist .sr-ph { width: 100%; aspect-ratio: 1; border-radius: var(--radius-md); object-fit: cover; }
  .sr-playlist strong { overflow: hidden; display: -webkit-box; font-size: 13px; line-height: 19px; -webkit-box-orient: vertical; -webkit-line-clamp: 2; line-clamp: 2; }
  .sr-playlist small { overflow: hidden; color: var(--text-tertiary); font-size: 12px; text-overflow: ellipsis; white-space: nowrap; }

  .sr-start { display: grid; gap: 12px; }
  .sr-history { display: grid; margin: 0; padding: 0; list-style: none; }
  .sr-history li { display: flex; align-items: center; gap: 8px; box-shadow: inset 0 -1px var(--border); }
  .sr-history__term { display: flex; align-items: center; gap: 12px; flex: 1; min-width: 0; min-height: 44px; padding: 0 2px; border: 0; background: transparent; color: var(--text); font-size: 14px; text-align: left; cursor: pointer; }
  .sr-history__term span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .sr-history__term :global(svg) { flex: none; color: var(--text-tertiary); }
  .sr-history__term:hover { color: var(--accent); }
  .sr-history__remove { display: grid; place-items: center; width: 36px; height: 36px; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; }
  .sr-history__remove:hover { background: var(--bg-hover); color: var(--text); }
  .sr-discover { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
  .sr-discover__tile { display: grid; gap: 3px; align-content: center; min-height: 72px; padding: 12px 14px; border: 1px solid transparent; border-radius: var(--radius-md); background: color-mix(in srgb, var(--tile) 26%, var(--bg-surface)); color: var(--text); text-align: left; cursor: pointer; transition: background-color var(--dur-fast); }
  .sr-discover__tile:hover { background: color-mix(in srgb, var(--tile) 38%, var(--bg-surface)); }
  .sr-discover__tile strong { font-size: 15px; font-weight: 700; }
  .sr-discover__tile small { color: color-mix(in srgb, var(--text) 62%, transparent); font-size: 12px; }
  .sr-import { display: flex; align-items: center; gap: 12px; width: 100%; min-height: 62px; margin-top: 4px; padding: 12px 4px; border: 0; border-top: 1px solid var(--border); background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .sr-import__icon { display: grid; place-items: center; flex: none; width: 34px; height: 34px; border-radius: 50%; background: var(--bg-surface); color: var(--text-secondary); }
  .sr-import__copy { display: grid; flex: 1; min-width: 0; gap: 2px; }
  .sr-import__copy strong { font-size: 14px; font-weight: 500; }
  .sr-import__copy small { color: var(--text-tertiary); font-size: 12px; }
  .sr-import :global(svg:last-child) { flex: none; color: var(--text-tertiary); }
  .sr-import:hover .sr-import__copy strong { color: var(--accent); }

  .sr-loading { display: flex; align-items: center; justify-content: center; gap: 10px; padding: 64px 0; color: var(--text-tertiary); font-size: 13px; }
  .sr-spinner { width: 22px; height: 22px; border: 2px solid var(--border); border-top-color: var(--accent); border-radius: 50%; animation: srSpin .8s linear infinite; }
  @keyframes srSpin { to { transform: rotate(360deg); } }
  .sr-state { display: grid; place-items: center; gap: 10px; min-height: 240px; color: var(--text-tertiary); }
  .sr-state p { margin: 0; }
  .sr-state__action { min-height: 34px; padding: 0 16px; border: 0; border-radius: 999px; background: var(--accent-bg); color: var(--accent); font-size: 13px; cursor: pointer; }
  .sr-notice { margin: 0; color: var(--danger); font-size: 13px; }
  .sr-ph { display: grid; place-items: center; width: 100%; height: 100%; background: var(--bg-surface); color: var(--text-tertiary); }

  /* 桌面：创作者与歌单并排；够宽才启用，窄屏自动单列 */
  @media (min-width: 1120px) {
    .sr-split { grid-template-columns: minmax(0, 1fr) minmax(0, 1.25fr); gap: 28px; }
    .sr-discover { grid-template-columns: repeat(3, minmax(0, 1fr)); }
  }

  /* 移动端：shell 已有大标题，去掉重复；分类改成条形控件；横向轨道贴边可滑 */
  :global(html.mobile-runtime) .sr-page { width: 100%; gap: 18px; }
  :global(html.mobile-runtime) .sr-videos { grid-template-columns: minmax(0, 1fr); gap: 14px; }
  :global(html.mobile-runtime) .sr-intro { display: none; }
  :global(html.mobile-runtime) .sr-bar { position: static; height: 52px; border-color: transparent; background: var(--bg-surface); backdrop-filter: none; -webkit-backdrop-filter: none; }
  :global(html.mobile-runtime) .sr-bar__input { font-size: 16px; }
  /* 移动端胶囊按内容宽度收缩；窗口变宽时不把四个标签拉成一整条 */
  :global(html.mobile-runtime) .sr-cats { width: fit-content; max-width: 100%; gap: 2px; padding: 3px; overflow-x: auto; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); }
  :global(html.mobile-runtime) .sr-cats button { flex: 0 0 auto; justify-content: center; gap: 4px; min-height: 34px; padding: 0 12px; border-radius: var(--radius-md); font-size: 13px; white-space: nowrap; }
  :global(html.mobile-runtime) .sr-cats button.active { background: var(--accent-bg); }
  :global(html.mobile-runtime) .sr-cats button::after { display: none; }
  :global(html.mobile-runtime) .sr-canvas { gap: 24px; }
  :global(html.mobile-runtime) .sr-block-head h2 { font-size: 16px; }
  :global(html.mobile-runtime) .sr-hero__feature { max-width: 100%; }
  :global(html.mobile-runtime) .sr-playlists { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  :global(html.mobile-runtime) .sr-playlists--grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  :global(html.mobile-runtime) .sr-person img, :global(html.mobile-runtime) .sr-person__ph { width: 68px; height: 68px; }
  @media (prefers-reduced-motion: reduce) {
    .sr-spinner { animation: none; }
  }
</style>
