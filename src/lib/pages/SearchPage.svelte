<script module lang="ts">
  import type { SearchResult } from '../types/music.ts'
  import type { BiliSearchResult } from '../player/bilibili-search.ts'
  type CategoryKey = 'all' | 'songs' | 'artists' | 'playlists'
  interface SearchSnapshot { keyword: string; results: SearchResult; biliResults: BiliSearchResult[]; activeCategory: CategoryKey; scrollTop: number; loading: boolean; searchError: string }
  let searchSnapshot: SearchSnapshot | null = null
  let searchSnapshotOwner = 0
</script>

<script lang="ts">
  import { onMount, onDestroy, tick, untrack } from 'svelte'
  import type { Song, HotSearchItem, SongId } from '../types/music.ts'
  import { musicService } from '../music/service.ts'
  import { player } from '../stores/player.svelte.ts'
  import { router } from '../stores/router.svelte.ts'
  import { formatDuration } from '../format.ts'
  import { coverUrl as imageCoverUrl } from '../utils/image.ts'
  import ArtistNames from '../components/ArtistNames.svelte'
  import SongListActions from '../components/SongListActions.svelte'
  import { getScrollViewport } from '../app/scroll-viewport.ts'
  import SongList from '../components/SongList.svelte'
  import { toSongRows } from '../components/song-row.ts'
  import Icon from '../components/ui/Icon.svelte'
  import { searchBilibili } from '../player/bilibili-search.ts'
  import { isTauriRuntime } from '../utils/runtime.ts'
  import { openExternal } from '../utils/open-external.ts'

  interface ArtistRefish { id?: SongId; name: string }
  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let { onOpenArtist, onOpenAlbum, onOpenPlaylist, active = true }: {
    active?: boolean
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onOpenPlaylist?: (id: SongId, push?: boolean, preview?: unknown) => void
  } = $props()

  // 快照与布局无关：换布局、返回本页都保留搜索词、分类与结果
  const scrollViewport = getScrollViewport()
  const initial = searchSnapshot
  const snapshotOwner = ++searchSnapshotOwner
  let keyword = $state(initial?.keyword || '')
  let loading = $state(false)
  let searchError = $state(initial?.searchError || '')
  let biliResults = $state<BiliSearchResult[]>(initial?.biliResults || [])
  let results = $state<SearchResult>(initial?.results || { songs: [], artists: [], playlists: [] })
  let hotList = $state<HotSearchItem[]>([])
  let hotSongs = $state<Song[]>([])
  let hotLoading = $state(true)
  let hotSongsLoading = $state(true)
  let activeCategory = $state<CategoryKey>(initial?.activeCategory || 'all')
  let requestId = 0
  let destroyed = false
  let songActions = $state<{ bindRow: RowBinder } | null>(null)

  function saveSnapshot(): void {
    if (!active || snapshotOwner !== searchSnapshotOwner) return
    searchSnapshot = { keyword, results: $state.snapshot(results), activeCategory, biliResults: $state.snapshot(biliResults),
      scrollTop: scrollViewport?.element()?.scrollTop ?? searchSnapshot?.scrollTop ?? 0, loading, searchError }
  }

  // 外壳可能先创建接替实例，再销毁旧实例；会话不能只在销毁时交接。
  $effect(() => {
    keyword; results; biliResults; activeCategory; loading; searchError
    if (active) untrack(saveSnapshot)
  })
  $effect(() => {
    if (!active) return
    const scroller = scrollViewport?.element()
    scroller?.addEventListener('scroll', saveSnapshot, { passive: true })
    return () => scroller?.removeEventListener('scroll', saveSnapshot)
  })

  onMount(async () => {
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

  $effect(() => {
    hotLoading = true
    hotSongsLoading = true
    musicService.getHotSearch().then(items => {
      hotList = items
    }).catch(() => {}).finally(() => { hotLoading = false })
    musicService.getTopSongs(12).then(songs => {
      hotSongs = songs
    }).catch(() => {}).finally(() => { hotSongsLoading = false })
  })

  function resetResults(): void {
    results = { songs: [], artists: [], playlists: [] }
    biliResults = []
    activeCategory = 'all'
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

  async function doSearch(): Promise<void> {
    const kw = keyword.trim()
    if (!kw) { clearSearch(); return }
    const currentRequest = ++requestId
    loading = true
    searchError = ''
    resetResults()
    if (isTauriRuntime()) {
      void searchBilibili(kw).then(items => {
        if (currentRequest !== requestId) return
        const seen = new Set<string>()
        biliResults = items.filter(item => /^BV[0-9A-Za-z]{10}$/.test(item.bvid) && !seen.has(item.bvid) && !!seen.add(item.bvid))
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

  // 结果展示交给共享列表；搜索词、分类、过滤与请求逻辑仍在本页
  const songRows = $derived(toSongRows(results.songs))
  const previewRows = $derived(songRows.slice(0, 8))

  function playSong(track: Song | null | undefined): void {
    player.playTrack(track, 0)
  }

  function playAllSongs(): void {
    if (results.songs.length) player.playQueue(results.songs, 0)
  }

  function chooseHot(item: HotSearchItem): void {
    keyword = item.keyword || ''
    doSearch()
  }

  function prefetchPlaylist(id: SongId): void {
    router.prefetchPlaylist(Number(id))
  }

  function biliCover(raw: string): string {
    try {
      const url = new URL(raw.startsWith('//') ? `https:${raw}` : raw)
      return url.protocol === 'https:' && (url.hostname === 'hdslb.com' || url.hostname.endsWith('.hdslb.com')) ? url.href : ''
    } catch { return '' }
  }

  const searchCategories = $derived<Array<{ key: CategoryKey; label: string; count: number }>>([
    { key: 'all', label: '综合', count: results.songs.length + biliResults.length + results.artists.length + results.playlists.length },
    { key: 'songs', label: '歌曲', count: results.songs.length + biliResults.length },
    { key: 'artists', label: '歌手', count: results.artists.length },
    { key: 'playlists', label: '歌单', count: results.playlists.length },
  ])
</script>

<div class="search-page fade-in" aria-busy={loading}>
  <form class="search-toolbar" onsubmit={(e) => { e.preventDefault(); doSearch() }}>
    <div class="search-input-wrap">
      <button class="search-icon-button" type="submit" disabled={!keyword.trim() || loading} aria-label="搜索"><Icon name="search" size={18} strokeWidth={1.8} /></button>
      <input
        class="search-input"
        type="search"
        aria-label="搜索音乐"
        enterkeyhint="search"
        placeholder="歌曲、歌手、歌单"
        bind:value={keyword}
        oninput={(event) => { if (!(event.currentTarget as HTMLInputElement).value.trim()) clearSearch() }}
      />
        {#if keyword}
          <button type="button" class="search-clear" onclick={clearSearch} aria-label="清空搜索">
            <Icon name="close" size={15} strokeWidth={2} />
          </button>
        {/if}
    </div>
  </form>

  {#if keyword.trim() !== '' && !loading && !searchError}
    <nav class="search-category-tabs" aria-label="搜索结果分类">
      {#each searchCategories as category (category.key)}
        <button class:active={activeCategory === category.key} aria-current={activeCategory === category.key} onclick={() => activeCategory = category.key}>
          <span>{category.label}</span>
          <em>{category.count}</em>
        </button>
      {/each}
    </nav>
  {/if}

  {#if loading}
    <div class="search-loading"><div class="search-spinner"></div></div>
  {:else if searchError}
    <div class="m-empty-state" role="alert"><p>{searchError}</p><button class="m-primary-btn" onclick={doSearch}>重试</button></div>
  {:else if keyword.trim() === ''}
    <div class="search-empty-layout">
      <section class="search-chart-panel">
        <div class="search-section-header"><h2>热搜榜</h2><span>实时趋势</span></div>
        <div class="search-hot-list">
          {#if hotLoading}
            {#each Array(10) as _, i}
              <div class="search-hot-row search-chart-skeleton" class:top={i < 3} aria-hidden="true">
                <span>{String(i + 1).padStart(2, '0')}</span>
                <strong class="skeleton-line"></strong>
                <em class="skeleton-line tiny"></em>
              </div>
            {/each}
          {:else}
          {#each hotList.slice(0, 10) as item, i}
            <button class="search-hot-row" class:top={i < 3} onclick={() => chooseHot(item)}>
              <span>{String(i + 1).padStart(2, '0')}</span>
              <strong>{item.keyword}</strong>
            </button>
          {/each}
          {/if}
        </div>
      </section>

      <section class="search-chart-panel search-song-chart-panel">
        <div class="search-section-header"><h2>热歌榜</h2><span>新歌热度</span></div>
        <div class="search-chart-songs">
          {#if hotSongsLoading}
            {#each Array(10) as _, i}
              <div class="search-chart-song-row search-chart-skeleton" aria-hidden="true">
                <span class="search-chart-rank">{String(i + 1).padStart(2, '0')}</span>
                <span class="search-chart-cover skeleton-line"></span>
                <span class="search-song-info"><strong class="skeleton-line"></strong><em class="skeleton-line narrow"></em></span>
                <span class="search-song-dur skeleton-line tiny"></span>
              </div>
            {/each}
          {:else}
          {#each hotSongs.slice(0, 10) as track, i (track.id)}
            <button class="search-chart-song-row" onclick={() => playSong(track)}>
              <span class="search-chart-rank">{String(i + 1).padStart(2, '0')}</span>
              {#if track.coverUrl || track.picUrl}<img class="search-chart-cover" src={imageCoverUrl(track.coverUrl || track.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="search-chart-cover" aria-hidden="true"></span>{/if}
              <span class="search-song-info"><strong>{track.name}</strong><em><ArtistNames artists={(track.ar || track.artists || []) as ArtistRefish[]} {onOpenArtist} /></em></span>
              <span class="search-song-dur">{formatDuration(track.dt)}</span>
            </button>
          {/each}
          {/if}
        </div>
      </section>
    </div>
  {:else if results.songs.length === 0 && results.artists.length === 0 && results.playlists.length === 0 && biliResults.length === 0}
    <div class="search-empty">
      <Icon name="search" size={42} strokeWidth={1.2} />
      <p>未找到相关结果</p>
    </div>
  {:else}
    <div class="search-results-layout">
      {#if activeCategory === 'all'}
        {#if results.songs.length > 0}
          <section class="search-top-result">
            <div class="search-section-header"><h2>最佳匹配</h2><button onclick={() => activeCategory = 'songs'}>查看歌曲</button></div>
            <button class="search-feature-song" onclick={() => playSong(results.songs[0]!)}>
              {#if results.songs[0]!.picUrl}<img src={imageCoverUrl(results.songs[0]!.picUrl, 220)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="search-feature-cover search-cover-placeholder">♫</span>{/if}
              <span><small>歌曲</small><strong>{results.songs[0]!.name}</strong><em><ArtistNames artists={(results.songs[0]!.ar || results.songs[0]!.artists || []) as ArtistRefish[]} {onOpenArtist} /></em></span>
            </button>
          </section>
        {/if}

        {#if results.songs.length > 0}
          <section class="search-songs-panel">
            <div class="search-section-header"><h2>歌曲</h2><button onclick={playAllSongs}>播放全部</button></div>
            <SongList rows={previewRows} currentId={player.id} rowActions={songActions?.bindRow ?? null} onPlay={(row) => playSong(row.source as Song)} {onOpenArtist} {onOpenAlbum} />
          </section>
        {/if}

        {#if results.artists.length > 0}
          <section class="search-side-card">
            <div class="search-section-header"><h2>歌手</h2><button onclick={() => activeCategory = 'artists'}>查看全部</button></div>
            <div class="search-compact-list search-result-grid">
              {#each results.artists.slice(0, 8) as artist (artist.id)}
                <button onclick={() => onOpenArtist?.(artist.id)}>
                  {#if artist.picUrl}<img src={imageCoverUrl(artist.picUrl, 120)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="search-avatar-ph">{artist.name?.charAt(0) || '?'}</span>{/if}
                  <span><strong>{artist.name}</strong><em>{artist.musicSize || 0} 首歌曲</em></span>
                </button>
              {/each}
            </div>
          </section>
        {/if}

        {#if results.playlists.length > 0}
          <section class="search-side-card">
            <div class="search-section-header"><h2>歌单</h2><button onclick={() => activeCategory = 'playlists'}>查看全部</button></div>
            <div class="search-playlist-grid">
              {#each results.playlists.slice(0, 8) as pl (pl.id)}
                <button
                  onpointerenter={() => prefetchPlaylist(pl.id)}
                  onpointerdown={() => prefetchPlaylist(pl.id)}
                  onfocus={() => prefetchPlaylist(pl.id)}
                  onclick={() => onOpenPlaylist?.(pl.id, true, pl)}
                >
                  {#if pl.picUrl}<img src={imageCoverUrl(pl.picUrl, 180)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="search-cover-placeholder">♫</span>{/if}
                  <strong>{pl.name}</strong>
                  <em>{pl.creator || '歌单'} · {pl.trackCount} 首</em>
                </button>
              {/each}
            </div>
          </section>
        {/if}
      {:else if activeCategory === 'songs'}
        <section class="search-songs-panel">
          <div class="search-section-header"><h2>歌曲</h2><button onclick={playAllSongs}>播放全部</button></div>
          <SongList rows={songRows} currentId={player.id} rowActions={songActions?.bindRow ?? null} onPlay={(row) => playSong(row.source as Song)} {onOpenArtist} {onOpenAlbum} />
        </section>
      {:else if activeCategory === 'artists'}
        <section class="search-side-card">
          <div class="search-section-header"><h2>歌手</h2><span>{results.artists.length}</span></div>
          <div class="search-compact-list search-result-grid">
            {#each results.artists as artist (artist.id)}
              <button onclick={() => onOpenArtist?.(artist.id)}>
                {#if artist.picUrl}<img src={imageCoverUrl(artist.picUrl, 120)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="search-avatar-ph">{artist.name?.charAt(0) || '?'}</span>{/if}
                <span><strong>{artist.name}</strong><em>{artist.musicSize || 0} 首歌曲</em></span>
              </button>
            {/each}
          </div>
        </section>
      {:else if activeCategory === 'playlists'}
        <section class="search-side-card">
          <div class="search-section-header"><h2>歌单</h2><span>{results.playlists.length}</span></div>
          <div class="search-playlist-grid">
            {#each results.playlists as pl (pl.id)}
              <button
                onpointerenter={() => prefetchPlaylist(pl.id)}
                onpointerdown={() => prefetchPlaylist(pl.id)}
                onfocus={() => prefetchPlaylist(pl.id)}
                onclick={() => onOpenPlaylist?.(pl.id, true, pl)}
              >
                {#if pl.picUrl}<img src={imageCoverUrl(pl.picUrl, 180)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="search-cover-placeholder">♫</span>{/if}
                <strong>{pl.name}</strong>
                <em>{pl.creator || '歌单'} · {pl.trackCount} 首</em>
              </button>
            {/each}
          </div>
        </section>
      {/if}
    </div>
  {/if}
  {#if keyword.trim() && biliResults.length && (activeCategory === 'all' || activeCategory === 'songs')}
    <section class="bili-results" aria-label="B 站搜索结果">
      <div class="search-section-header"><h2>B 站</h2><span>暂在 B 站打开</span></div>
      {#each biliResults as item (item.bvid)}
        <button type="button" class="bili-result" onclick={() => void openExternal(`https://www.bilibili.com/video/${item.bvid}`)}>
          <span class="bili-cover">{#if biliCover(item.cover || '')}<img src={biliCover(item.cover)} alt="" loading="lazy" referrerpolicy="no-referrer" />{:else}♫{/if}<span class="bili-badge" aria-label="Bilibili"><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M8 3l3 3m5-3l-3 3M5 7h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2zm4 5v3m6-3v3" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg></span></span>
          <span class="bili-result-copy"><strong>{String(item.title || '').replace(/<[^>]*>/g, '')}</strong><small>{item.uploader} · {item.duration}</small></span>
          <span class="bili-result-action">在 B 站查看</span>
        </button>
      {/each}
    </section>
  {/if}
  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .bili-results { display: grid; gap: 4px; }
  .bili-result { display: flex; align-items: center; gap: 12px; width: 100%; padding: 6px; border-radius: var(--radius-md); text-align: left; color: var(--text); background: transparent; }
  .bili-result:hover { background: var(--bg-hover); }
  .bili-cover { position: relative; flex: none; display: grid; place-items: center; width: 48px; height: 48px; border-radius: var(--radius-sm); background: var(--bg-surface); }
  .bili-cover img { width: 100%; height: 100%; object-fit: cover; border-radius: inherit; }
  .bili-badge { position: absolute; right: -3px; bottom: -3px; display: grid; place-items: center; width: 19px; height: 19px; color: white; background: #e65c8b; border: 2px solid var(--bg); border-radius: var(--radius-sm); }
  .bili-badge svg { width: 13px; height: 13px; }
  .bili-result-copy { display: grid; gap: 3px; flex: 1; min-width: 0; }
  .bili-result-copy strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 14px; }
  .bili-result-copy small, .bili-result-action { color: var(--text-secondary); font-size: 12px; }
  .search-page { --search-line: color-mix(in srgb, var(--border) 72%, transparent); width: min(100%, 880px); display: grid; gap: 28px; margin: 0 auto; padding-bottom: 24px; }
  .search-chart-cover { display: none; }
  .search-toolbar { position: sticky; top: 0; z-index: 14; display: grid; grid-template-columns: minmax(0, 1fr); align-items: center; margin: -4px -4px -8px; padding: 8px 4px 10px; border: 0; background: color-mix(in srgb, var(--bg) 94%, transparent); backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px); }
  .search-input-wrap { min-width: 0; height: 50px; display: flex; align-items: center; gap: 4px; padding: 0 8px 0 2px; border: 1px solid transparent; border-radius: var(--radius-lg); background: var(--bg-surface); color: var(--text-secondary); transition: border-color var(--dur-fast), background-color var(--dur-fast); }
  .search-input-wrap:focus-within { border-color: color-mix(in srgb, var(--accent) 38%, transparent); background: var(--bg-elevated); color: var(--accent); }
  .search-input { flex: 1; min-width: 0; border: 0; background: none; outline: none; color: var(--text); font-size: 16px; line-height: 22px; }
  .search-input::placeholder { color: var(--text-tertiary); }
  .search-icon-button, .search-clear { border: 0; cursor: pointer; }
  .search-icon-button { flex: none; width: 48px; height: 48px; display: grid; place-items: center; border-radius: var(--radius-md); background: transparent; color: inherit; }
  .search-icon-button:disabled { opacity: 1; cursor: default; }
  .search-icon-button:focus-visible { outline: 2px solid var(--accent); outline-offset: -4px; }
  .search-clear { flex: none; width: 38px; height: 38px; display: grid; place-items: center; margin-right: -7px; border-radius: 999px; background: transparent; color: var(--text-secondary); }
  .search-clear:hover { background: var(--bg-hover); }
  .search-loading { display: flex; justify-content: center; padding: 72px 0; }
  .search-spinner { width: 30px; height: 30px; border: 3px solid var(--border); border-top-color: var(--accent); border-radius: 50%; animation: spin 0.8s linear infinite; }
  .search-category-tabs { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); width: 100%; border-bottom: 1px solid var(--search-line); }
  .search-category-tabs button { position: relative; min-width: 0; min-height: 42px; display: inline-flex; align-items: center; justify-content: center; gap: 5px; padding: 0 3px 8px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 13px; font-weight: 500; white-space: nowrap; }
  .search-category-tabs button::after { content: ''; position: absolute; left: 28%; right: 28%; bottom: -1px; height: 2px; border-radius: 999px; background: transparent; }
  .search-category-tabs button:hover { color: var(--text); }
  .search-category-tabs button.active { color: var(--text); font-weight: 700; }
  .search-category-tabs button.active::after { background: var(--accent); }
  .search-category-tabs em { color: var(--text-tertiary); font-size: 10px; font-style: normal; }
  .search-empty-layout, .search-results-layout { display: grid; grid-template-columns: minmax(0, 1fr); gap: 32px; align-items: start; }
  .search-chart-panel, .search-top-result, .search-songs-panel, .search-side-card { min-width: 0; padding: 0; border: 0; background: transparent; }
  .search-section-header { min-height: 28px; display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 10px; }
  .search-section-header h2 { font-size: 18px; font-weight: 700; letter-spacing: 0; }
  .search-section-header span, .search-section-header button { min-height: 32px; padding: 0; color: var(--text-tertiary); font-size: 12px; font-weight: 500; }
  .search-section-header button { color: var(--accent); border: 0; background: transparent; cursor: pointer; }
  .search-hot-list, .search-compact-list { display: grid; gap: 0; }
  .search-hot-row, .search-compact-list button { display: grid; align-items: center; width: 100%; border: 0; background: transparent; color: var(--text); cursor: pointer; text-align: left; }
  .search-hot-row { grid-template-columns: 34px minmax(0, 1fr) auto; gap: 10px; min-height: 48px; padding: 0 2px; box-shadow: inset 0 -1px var(--search-line); }
  .search-hot-row:hover, .search-compact-list button:hover { background: var(--bg-hover); }
  .search-hot-row.top { background: transparent; }
  .search-hot-row.top span { color: var(--accent); }
  .search-hot-row span { color: var(--text-tertiary); font-weight: 700; }
  .search-hot-row strong, .search-song-info strong, .search-compact-list strong { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .search-hot-row em { justify-self: end; color: var(--text-tertiary); font-size: 11px; font-style: normal; }
  .search-chart-songs { display: grid; gap: 0; }
  .search-chart-song-row { display: grid; grid-template-columns: 34px minmax(0, 1fr) auto; gap: 10px; align-items: center; min-height: 52px; width: 100%; padding: 0 2px; border: 0; background: transparent; box-shadow: inset 0 -1px var(--search-line); color: var(--text); text-align: left; cursor: pointer; }
  .search-chart-song-row:hover { background: var(--bg-hover); }
  .search-chart-skeleton { cursor: default; pointer-events: none; }
  .search-chart-skeleton .skeleton-line { display: block; width: 100%; height: 12px; border-radius: 999px; background: linear-gradient(90deg, color-mix(in srgb, var(--bg-hover) 70%, transparent), color-mix(in srgb, var(--border) 72%, transparent), color-mix(in srgb, var(--bg-hover) 70%, transparent)); background-size: 220% 100%; animation: searchSkeleton 1.15s ease-in-out infinite; }
  .search-chart-skeleton .skeleton-line.narrow { width: 48%; height: 10px; margin-top: 6px; }
  .search-chart-skeleton .skeleton-line.tiny { width: 38px; height: 10px; }
  @keyframes searchSkeleton { 0% { background-position: 100% 0; } 100% { background-position: -120% 0; } }
  .search-chart-rank { color: var(--text-tertiary); font-size: 13px; font-weight: 700; text-align: center; }
  .search-chart-song-row:nth-child(-n + 3) .search-chart-rank { color: var(--accent); }
  .search-feature-song { display: grid; grid-template-columns: 88px minmax(0, 1fr); gap: 14px; align-items: end; width: 100%; text-align: left; color: var(--text); cursor: pointer; border: 0; background: transparent; }
  .search-feature-song img, .search-feature-cover { width: 88px; height: 88px; object-fit: cover; border-radius: var(--radius-lg); }
  .search-feature-song span, .search-song-info, .search-compact-list span { min-width: 0; display: grid; }
  .search-feature-song small { color: var(--accent); font-size: 12px; font-weight: 700; }
  .search-feature-song strong { font-size: 22px; line-height: 1.14; letter-spacing: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .search-feature-song em, .search-song-info em, .search-compact-list em, .search-playlist-grid em { color: var(--text-tertiary); font-size: 12px; font-style: normal; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .search-cover-placeholder, .search-avatar-ph { display: grid; place-items: center; background: var(--bg-surface); color: var(--text-tertiary); }
  .search-song-dur { color: var(--text-tertiary); font-size: 12px; justify-self: end; }
  .search-compact-list button { grid-template-columns: 52px minmax(0, 1fr); gap: 12px; min-height: 68px; padding: 7px 0; box-shadow: inset 0 -1px var(--search-line); }
  .search-compact-list img, .search-avatar-ph { width: 52px; height: 52px; border-radius: 50%; object-fit: cover; }
  .search-result-grid { grid-template-columns: minmax(0, 1fr); }
  .search-playlist-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 20px 12px; }
  .search-playlist-grid button { min-width: 0; text-align: left; cursor: pointer; color: var(--text); border: none; background: transparent; }
  .search-playlist-grid img, .search-playlist-grid .search-cover-placeholder { width: 100%; aspect-ratio: 1; border-radius: var(--radius-md); object-fit: cover; margin-bottom: 8px; }
  .search-playlist-grid strong { display: -webkit-box; min-height: 38px; overflow: hidden; font-size: 13px; line-height: 19px; -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; white-space: normal; }
  .search-empty { display: grid; place-items: center; gap: 10px; min-height: 260px; color: var(--text-tertiary); }
  @media (max-width: 390px) {
    .search-page { gap: 24px; }
    .search-category-tabs button { font-size: 12px; }
    .search-category-tabs em { display: none; }
  }
</style>
