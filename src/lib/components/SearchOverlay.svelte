<script lang="ts">
  import { fade } from 'svelte/transition'
  import { dialogFocus, desktopFeedback, desktopPanel, reducedMotion } from '../app/desktop-motion.ts'
  import type { Song, ProviderArtist, ProviderPlaylist, SearchResult, SongId } from '../types/music.ts'
  import { tick } from 'svelte'
  import { musicService, searchProvider, BILIBILI_PROVIDER_ID } from '../music/service.ts'
  import { biliPreviewAvailable } from '../player/bilibili-transport.ts'
  import { player } from '../stores/player.svelte.ts'
  import { coverUrl } from '../utils/image.ts'
  import { formatDuration } from '../format.ts'
  import ArtistNames from './ArtistNames.svelte'
  import Spinner from './Spinner.svelte'
  import Icon from './ui/Icon.svelte'
  import { openArtistRef } from '../app/nav-refs.ts'

  type TabId = 'all' | 'songs' | 'artists' | 'playlists'
  interface ArtistRefish { id?: SongId; name: string }

  let {
    show = false,
    onClose,
    onOpenArtist = openArtistRef,
    onOpenAlbum,
    onOpenPlaylist,
  }: {
    show?: boolean
    onClose?: () => void
    onOpenArtist?: (id: SongId) => void
    onOpenAlbum?: (id: SongId) => void
    onOpenPlaylist?: (id: SongId, push?: boolean, preview?: unknown) => void
  } = $props()

  let keyword = $state('')
  let loading = $state(false)
  let results = $state<SearchResult>({ songs: [], artists: [], playlists: [] })
  let biliResults = $state<Song[]>([])
  let activeType = $state<TabId>('all')
  let error = $state('')
  let inputEl = $state<HTMLInputElement | null>(null)
  let requestId = 0
  let _debounceTimer: ReturnType<typeof setTimeout> | null = null

  // ---- 定时器管理器 ----
  const timers = new Set<ReturnType<typeof setTimeout>>()
  function safeTimeout(fn: () => void, ms: number): ReturnType<typeof setTimeout> {
    const id = setTimeout(() => {
      timers.delete(id)
      fn()
    }, ms)
    timers.add(id)
    return id
  }

  let songTotal = $derived(results.songs.length + biliResults.length)
  let total = $derived(songTotal + results.artists.length + results.playlists.length)

  const categories = $derived<Array<{ id: TabId; label: string; count: number }>>([
    { id: 'all', label: '综合', count: total },
    { id: 'songs', label: '歌曲', count: songTotal },
    { id: 'artists', label: '歌手', count: results.artists.length },
    { id: 'playlists', label: '歌单', count: results.playlists.length },
  ])

  /** 最佳匹配：优先网易云第一首，没有时取 B 站第一首 */
  let topEntry = $derived<{ kind: 'netease' | 'bilibili'; track: Song } | null>(
    results.songs[0] ? { kind: 'netease', track: results.songs[0] } : biliResults[0] ? { kind: 'bilibili', track: biliResults[0] } : null,
  )
  let neteaseRest = $derived(results.songs.slice(topEntry?.kind === 'netease' ? 1 : 0, 6))

  function withTimeout<T>(promise: Promise<T>, fallback: T, timeout = 4500): Promise<T> {
    return Promise.race([
      promise.catch(() => fallback),
      new Promise<T>(resolve => safeTimeout(() => resolve(fallback), timeout)),
    ])
  }

  $effect(() => {
    if (show) {
      tick().then(() => inputEl?.focus())
    } else {
      // 关闭时清理定时器、防抖和进行中的请求，避免旧结果回填
      requestId++
      loading = false
      timers.forEach(id => clearTimeout(id))
      if (_debounceTimer) clearTimeout(_debounceTimer)
      _debounceTimer = null
      keyword = ''
      results = { songs: [], artists: [], playlists: [] }
      biliResults = []
      activeType = 'all'
      error = ''
    }
    return () => timers.forEach(id => clearTimeout(id))
  })

  function clearSearch(): void {
    requestId++
    loading = false
    if (_debounceTimer) {
      clearTimeout(_debounceTimer)
      timers.delete(_debounceTimer)
      _debounceTimer = null
    }
    keyword = ''
    results = { songs: [], artists: [], playlists: [] }
    biliResults = []
    error = ''
  }

  function handleInput(): void {
    if (_debounceTimer) {
      clearTimeout(_debounceTimer)
      timers.delete(_debounceTimer)
    }
    _debounceTimer = safeTimeout(() => doSearch(), 250)
  }

  async function doSearch(): Promise<void> {
    const query = keyword.trim()
    if (!query) {
      requestId++
      results = { songs: [], artists: [], playlists: [] }
      biliResults = []
      loading = false
      error = ''
      return
    }
    const currentRequest = ++requestId
    loading = true
    error = ''
    results = { songs: [], artists: [], playlists: [] }
    biliResults = []
    if (biliPreviewAvailable()) {
      void searchProvider(BILIBILI_PROVIDER_ID, query).then(result => {
        if (currentRequest !== requestId) return
        const seen = new Set<string>()
        biliResults = (result.songs as Song[]).filter(track => seen.has(String(track.id)) ? false : !!seen.add(String(track.id))).slice(0, 8)
      }).catch(() => {})
    }
    try {
      const searchResults = await withTimeout(
        musicService.search(query, { songLimit: 20, artistLimit: 12, playlistLimit: 12 }),
        { songs: [], artists: [], playlists: [] },
      )
      if (currentRequest !== requestId) return
      results = searchResults
      activeType = 'all'
    } catch (err) {
      if (currentRequest === requestId) error = (err as { message?: string } | null | undefined)?.message || '搜索失败'
    } finally {
      if (currentRequest === requestId) loading = false
    }
  }

  function handleKeydown(event: KeyboardEvent): void {
    if (event.key === 'Enter') {
      if (_debounceTimer) clearTimeout(_debounceTimer)
      doSearch()
    }
    // 桌面 Escape 由 dialogFocus 按弹层栈处理；移动保留输入框级关闭
    if (event.key === 'Escape' && document.documentElement.classList.contains('mobile-runtime')) onClose?.()
  }

  function playTrack(track: Song): void {
    player.playTrack(track, 0)
    onClose?.()
  }

  function playBiliTrack(track: Song): void {
    const index = biliResults.findIndex(item => String(item.id) === String(track.id))
    if (index >= 0) player.playQueue(biliResults, index)
    else player.playTrack(track, 0)
    onClose?.()
  }

  function openArtist(artist: ProviderArtist): void {
    if (!artist?.id) return
    onOpenArtist?.(artist.id)
    onClose?.()
  }

  function openPlaylist(playlist: ProviderPlaylist): void {
    if (!playlist?.id) return
    onOpenPlaylist?.(playlist.id, true, playlist)
    onClose?.()
  }
</script>

{#snippet songRow(track: Song)}
  <button type="button" class="so-row" class:active={player.id === track.id} onclick={() => playTrack(track)}>
    {#if track.picUrl}
      <img class="so-art" src={coverUrl(track.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <span class="so-art so-art--ph">♫</span>
    {/if}
    <span class="so-copy">
      <strong>{track.name}</strong>
      <em><ArtistNames artists={(track.ar || []) as ArtistRefish[]} {onOpenArtist} />{#if track.al?.name} · {track.al.name}{/if}</em>
    </span>
    {#if track.dt}<span class="so-dur">{formatDuration(track.dt)}</span>{/if}
  </button>
{/snippet}

{#snippet biliRow(track: Song)}
  <button type="button" class="so-row" class:active={player.id === track.id} onclick={() => playBiliTrack(track)}>
    {#if track.picUrl}
      <img class="so-art" src={coverUrl(track.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <span class="so-art so-art--ph">♫</span>
    {/if}
    <span class="so-copy">
      <strong>{track.name}</strong>
      <em><span class="so-source so-source--bili">B站</span> <ArtistNames artists={(track.ar || []) as ArtistRefish[]} /></em>
    </span>
    {#if track.dt}<span class="so-dur">{formatDuration(track.dt)}</span>{/if}
  </button>
{/snippet}

{#snippet artistRow(artist: ProviderArtist)}
  <button type="button" class="so-row" onclick={() => openArtist(artist)}>
    {#if artist.picUrl}
      <img class="so-art so-art--round" src={coverUrl(artist.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <span class="so-art so-art--round so-art--ph">{artist.name?.charAt(0) || '?'}</span>
    {/if}
    <span class="so-copy">
      <strong>{artist.name}</strong>
      <em>歌手 · {artist.musicSize || 0} 首歌曲</em>
    </span>
  </button>
{/snippet}

{#snippet playlistRow(playlist: ProviderPlaylist)}
  <button type="button" class="so-row" onclick={() => openPlaylist(playlist)}>
    {#if playlist.picUrl}
      <img class="so-art" src={coverUrl(playlist.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <span class="so-art so-art--ph">♫</span>
    {/if}
    <span class="so-copy">
      <strong>{playlist.name}</strong>
      <em>歌单 · {playlist.creator || '未知'} · {playlist.trackCount || 0} 首</em>
    </span>
  </button>
{/snippet}

{#if show}
  <div class="search-overlay" role="dialog" aria-modal="true" aria-label="搜索音乐" transition:fade={{ duration: reducedMotion() ? 0 : 180 }}>
    <button class="search-overlay__scrim" type="button" aria-label="关闭搜索" onclick={onClose}></button>
    <section class="search-overlay__panel" transition:desktopPanel use:dialogFocus={() => onClose?.()} use:desktopFeedback tabindex="-1">
      <div class="so-head">
        <label class="so-field" aria-label="搜索音乐">
          <Icon name="search" size={18} />
          <input bind:this={inputEl} bind:value={keyword} oninput={handleInput} onkeydown={handleKeydown} placeholder="搜索歌曲、歌手或歌单（网易云 · B站）" />
          {#if keyword}
            <button type="button" class="so-clear" aria-label="清空搜索" onclick={clearSearch}>
              <Icon name="close" size={15} />
            </button>
          {/if}
        </label>
        <button type="button" class="so-cancel" onclick={onClose}>取消</button>
      </div>

      {#if total > 0 && !loading}
        <nav class="so-tabs" aria-label="搜索结果分类">
          {#each categories as category (category.id)}
            <button type="button" class:active={activeType === category.id} disabled={category.count === 0} onclick={() => activeType = category.id}>
              {category.label}
            </button>
          {/each}
        </nav>
      {/if}

      <div class="search-overlay__body">
        {#if loading}
          <div class="so-state"><Spinner size="sm" /> 搜索中…</div>
        {:else if error}
          <div class="so-state">{error}</div>
        {:else if keyword.trim() && total === 0}
          <div class="so-state">没有找到「{keyword.trim()}」的相关结果</div>
        {:else if total > 0}
          {#if activeType === 'all'}
            {#if topEntry}
              {@const top = topEntry}
              <section class="so-section">
                <h3>最佳匹配</h3>
                <button type="button" class="so-top" onclick={() => (top.kind === 'bilibili' ? playBiliTrack(top.track) : playTrack(top.track))}>
                  {#if top.track.picUrl}
                    <img src={coverUrl(top.track.picUrl, 240)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
                  {:else}
                    <span class="so-top__ph">♫</span>
                  {/if}
                  <span class="so-top__copy">
                    <small>{top.kind === 'bilibili' ? '歌曲 · B站' : '歌曲'}</small>
                    <strong>{top.track.name}</strong>
                    <em><ArtistNames artists={(top.track.ar || []) as ArtistRefish[]} {onOpenArtist} /></em>
                  </span>
                </button>
              </section>
            {/if}

            {#if neteaseRest.length}
              <section class="so-section">
                <h3>网易云音乐</h3>
                <div class="so-list">
                  {#each neteaseRest as track (track.id)}{@render songRow(track)}{/each}
                </div>
                {#if results.songs.length > 6}
                  <button type="button" class="so-more" onclick={() => activeType = 'songs'}>查看全部 {results.songs.length} 首歌曲</button>
                {/if}
              </section>
            {/if}

            {#if biliResults.length}
              <section class="so-section">
                <h3>B 站音乐</h3>
                <div class="so-list">
                  {#each biliResults.slice(0, 4) as track (track.id)}{@render biliRow(track)}{/each}
                </div>
                {#if biliResults.length > 4}
                  <button type="button" class="so-more" onclick={() => activeType = 'songs'}>查看全部 {biliResults.length} 首 B 站歌曲</button>
                {/if}
              </section>
            {/if}

            {#if results.artists.length}
              <section class="so-section">
                <h3>歌手</h3>
                <div class="so-list">
                  {#each results.artists.slice(0, 4) as artist (artist.id)}{@render artistRow(artist)}{/each}
                </div>
                {#if results.artists.length > 4}
                  <button type="button" class="so-more" onclick={() => activeType = 'artists'}>查看全部 {results.artists.length} 位歌手</button>
                {/if}
              </section>
            {/if}

            {#if results.playlists.length}
              <section class="so-section">
                <h3>歌单</h3>
                <div class="so-list">
                  {#each results.playlists.slice(0, 4) as playlist (playlist.id)}{@render playlistRow(playlist)}{/each}
                </div>
                {#if results.playlists.length > 4}
                  <button type="button" class="so-more" onclick={() => activeType = 'playlists'}>查看全部 {results.playlists.length} 个歌单</button>
                {/if}
              </section>
            {/if}
          {:else if activeType === 'songs'}
            <div class="so-list">
              {#each results.songs as track (track.id)}{@render songRow(track)}{/each}
              {#each biliResults as track (track.id)}{@render biliRow(track)}{/each}
            </div>
          {:else if activeType === 'artists'}
            <div class="so-list">
              {#each results.artists as artist (artist.id)}{@render artistRow(artist)}{/each}
            </div>
          {:else}
            <div class="so-list">
              {#each results.playlists as playlist (playlist.id)}{@render playlistRow(playlist)}{/each}
            </div>
          {/if}
        {:else}
          <div class="so-state">输入关键词搜索歌曲、歌手或歌单</div>
        {/if}
      </div>
      <footer class="so-foot">
        <span>回车立即搜索</span>
        <span>跨源检索：网易云 · B站</span>
      </footer>
    </section>
  </div>
{/if}

<style>
  .so-source { display: inline-flex; align-items: center; padding: 0 5px; border: 1px solid var(--border); border-radius: 999px; font-size: 10px; line-height: 1.5; }
  .so-source--bili { border-color: rgb(56 169 240 / .3); background: rgb(56 169 240 / .12); color: rgb(125 211 252); }
  .so-foot { flex: none; display: flex; align-items: center; justify-content: space-between; gap: 10px; padding: 8px 16px; border-top: 1px solid var(--border); color: var(--text-tertiary); font-size: 11px; }
</style>
