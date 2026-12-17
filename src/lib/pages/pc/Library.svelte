<script module lang="ts">
  let libraryReturn: { userId: unknown; group: string; playlistId: string; scrollTop: number; cabinetFocus?: number } | null = null
</script>

<script lang="ts">
  import type { SongId } from '../../types/music.ts'
  import type { Song as ModuleSong } from '../../types/music.ts'
  import type { NormalizedPlaylist } from '../../utils/normalize.ts'
  import { auth } from '../../stores/auth.svelte.ts'
  import { libraryAccount } from '../../stores/library-account.svelte.ts'
  import { summarizeLibraryAccount } from '../../services/library-account.ts'
  import { ncm } from '../../api/client.ts'
  import { apiSession } from '../../api/session.ts'
  import { readPageSnapshot, savePageSnapshot } from '../../utils/storage.ts'
  import { normalizePlaylist, normalizeSong } from '../../utils/normalize.ts'
  import ErrorBlock from '../../components/ui/ErrorBlock.svelte'
  import ConfirmDialog from '../../components/ConfirmDialog.svelte'
  import CreatePlaylistModal from '../../components/CreatePlaylistModal.svelte'
  import PlaylistEditModal from '../../components/PlaylistEditModal.svelte'
  import PlaylistGroupPicker from '../../components/PlaylistGroupPicker.svelte'
  import { PLAYLIST_CHANGE, notifyPlaylistChange, router } from '../../stores/router.svelte.ts'
  import { onDestroy, onMount, tick } from 'svelte'
  import { getScrollViewport } from '../../app/scroll-viewport.ts'
  import { isTouchDevice, responsive } from '../../utils/responsive.ts'
  import Icon from '../../components/ui/Icon.svelte'
  import PageHeading from '../../components/ui/PageHeading.svelte'
  import IconActionButton from '../../components/ui/IconActionButton.svelte'
  import PlaylistActionSheet, { queuePlaylist, sharePlaylist, playlistPortal, type PlaylistAction } from '../../components/PlaylistActionSheet.svelte'
  import LikedCoverFalls from '../../components/LikedCoverFalls.svelte'
  import LibraryAccountCard from '../../components/LibraryAccountCard.svelte'
  import RecentTracksModule from '../../components/RecentTracksModule.svelte'
  import { BILI_LIBRARY_CHANGE, biliCover, loadBiliFolders, visibleBiliFolders, type BiliFolder } from '../../player/bilibili-library.ts'
  import BiliFolderActions from '../../components/BiliFolderActions.svelte'
  import { biliPreviewAvailable } from '../../player/bilibili-transport.ts'
  import { BILI_FOLDERS_CHANGE, hiddenBiliFolders } from '../../player/bilibili-folders.ts'
  import { libraryPlaylistActions, runLibraryPlaylistAction } from '../../components/library-playlist-actions.ts'
  import { coverUrl } from '../../utils/image.ts'
  import { formatPlayCount } from '../../format.ts'
  import { reducedMotion, flyReturnCover } from '../../app/desktop-motion.ts'
  import { mobileLongPress } from '../../app/mobile-interaction.ts'
  import { readPlaylistGroups, PLAYLIST_GROUPS_CHANGE, type PlaylistGroup } from '../../services/playlist-groups.ts'
  import { loadLibraryPlaylists } from '../../services/library-playlists.ts'
  import { createLibraryInsights } from '../../composables/useLibraryInsights.svelte.ts'
  import { player } from '../../stores/player.svelte.ts'
  import type { CompactTrackInput } from '../../player/queue.ts'
  import { sourceStatus } from '../../stores/source-status.svelte.ts'
  import { searchPalette } from '../../app/search-palette.svelte.ts'
  import { extractCoverAccent } from '../../theme/accent.ts'
  import SongListActions from '../../components/SongListActions.svelte'
  import PlaylistCabinet, { type CabinetCard, type CabinetMode } from '../../components/library/PlaylistCabinet.svelte'
  import LibraryBento from '../../components/library/LibraryBento.svelte'
  import LibraryRecentTrack from '../../components/library/LibraryRecentTrack.svelte'
  import SongList from '../../components/SongList.svelte'
  import { withRowKeys } from '../../components/song-row.ts'

  interface LibraryData {
    stats: { follow: number | null; fans: number | null; playlist: number | null }
    createdPlaylists: NormalizedPlaylist[]
    savedPlaylists: NormalizedPlaylist[]
    likedPlaylist: NormalizedPlaylist | null
    /** 资料概览用的最小身份信息；预告/周排行为空，由主页负责 */
    profile: { nickname: string; avatarUrl: string; identityLabel: string; signature: string; level: number | null; listenSongs: number | null }
  }
  interface RawPlaylist {
    specialType?: number
    creator?: { userId?: SongId } | null
  }
  type SafeTimer = ReturnType<typeof setTimeout>

  let { onOpenLogin, onOpenPlaylist, onNavigate }: {
    onOpenLogin?: () => void
    onOpenPlaylist?: (id: SongId, push?: boolean, preview?: unknown) => void
    onNavigate?: (view: string) => void
  } = $props()

  const initialScope = libraryScope()
  const initial = readLibrarySnapshot(initialScope)
  let library = $state<LibraryData | null>(initial?.library ?? null)
  let loading = $state(false)
  let error = $state('')
  let _requestId = 0
  let ownerScope = initialScope
  const returning = $derived(router.routeTransition === 'back' && router.previousView === 'playlist' && libraryReturn?.userId === auth.user?.userId ? libraryReturn : null)
  // 唱片柜视图：browse 扇形 / list 列表 / grid 网格，PC 默认四列网格
  let cabinetMode = $state<CabinetMode>($responsive.isMobile ? 'browse' : 'grid')
  let cabinetFocus = $state(0)
  let groupFilter = $state('all')
  const scrollViewport = getScrollViewport()
  function restoreReturnPosition(saved: { scrollTop: number }): () => void {
    const frame = requestAnimationFrame(() => {
      const viewport = scrollViewport?.element()
      if (viewport && !scrollViewport?.restoresScroll) viewport.scrollTop = saved.scrollTop
      flyReturnCover(collectionRoot?.querySelector<HTMLImageElement>('img[data-shared-cover-return="true"]') ?? null)
    })
    return () => cancelAnimationFrame(frame)
  }
  onMount(() => {
    if (!returning || scrollViewport?.restoresScroll) return
    return restoreReturnPosition(returning)
  })
  // 外壳把资料库缓存在 DOM 里后，返回时不再重挂 —— 重新可见时也要恢复滚动与飞回封面
  let wasActive = router.activeView === 'library'
  $effect(() => {
    const active = router.activeView === 'library'
    const became = active && !wasActive
    wasActive = active
    if (!became) return
    const saved = libraryReturn
    if (router.routeTransition !== 'back' || router.previousView !== 'playlist' || !saved || saved.userId !== auth.user?.userId) return
    return restoreReturnPosition(saved)
  })
  let customGroups = $state<PlaylistGroup[]>([])
  let groupLoadError = $state('')
  let collectionRoot = $state<HTMLElement | null>(null)
  // ── B 站收藏夹：并入同一个唱片柜，点开走同一个歌单详情页 ──
  let biliFolders = $state<BiliFolder[]>([])
  let biliHidden = $state(hiddenBiliFolders())
  let biliState = $state<'idle' | 'loading' | 'loggedOut' | 'ready' | 'error'>('idle')
  // 公网网页版没有 B 站歌单这条通道，未登录时也就别给一个点了没用/登不了的入口
  const biliAvailable = biliPreviewAvailable()
const biliVisible = $derived(visibleBiliFolders(biliFolders, biliHidden))
  let biliRequestId = 0
  async function loadBili(): Promise<void> {
    if (!biliAvailable) return
    const request = ++biliRequestId
    biliState = 'loading'
    const result = await loadBiliFolders()
    if (request !== biliRequestId) return
    if (result.status === 'ok') { biliFolders = result.value; biliState = 'ready' }
    else { biliFolders = []; biliState = result.status === 'loggedOut' ? 'loggedOut' : 'error' }
  }

  let showBiliCreate = $state(false)
  let biliManageTarget = $state<BiliFolder | null>(null)
  onMount(() => {
    void loadBili()
    const syncVisibility = () => { biliHidden = hiddenBiliFolders() }
    window.addEventListener(BILI_FOLDERS_CHANGE, syncVisibility)
    window.addEventListener(BILI_LIBRARY_CHANGE, loadBili)
    return () => {
      biliRequestId++
      window.removeEventListener(BILI_FOLDERS_CHANGE, syncVisibility)
      window.removeEventListener(BILI_LIBRARY_CHANGE, loadBili)
    }
  })
  function openGroupPlaylist(pl: NormalizedPlaylist): void {
    libraryReturn = { userId: auth.user?.userId, group: cabinetMode, playlistId: String(pl.id), scrollTop: scrollViewport?.element()?.scrollTop ?? 0, cabinetFocus }
    onOpenPlaylist?.(pl.id as SongId, true, pl)
  }
  function refreshGroups(): void {
    if (!auth.user?.userId) { customGroups = []; groupLoadError = ''; return }
    try { customGroups = readPlaylistGroups(auth.user.userId); groupLoadError = '' }
    catch (error) { customGroups = []; groupLoadError = error instanceof Error ? error.message : '读取分组失败' }
  }

  $effect(() => {
    auth.user?.userId
    refreshGroups()
    window.addEventListener(PLAYLIST_GROUPS_CHANGE, refreshGroups)
    return () => window.removeEventListener(PLAYLIST_GROUPS_CHANGE, refreshGroups)
  })

  // 创建歌单
  let showCreateModal = $state(false)

  // 取消收藏确认
  let unsubscribeTarget = $state<NormalizedPlaylist | null>(null)
  let unsubscribing = $state(false)

  // 自建歌单：编辑 / 删除
  let editTarget = $state<NormalizedPlaylist | null>(null)
  let editBusy = $state(false)
  let groupTarget = $state<NormalizedPlaylist | null>(null)
  let deleteTarget = $state<NormalizedPlaylist | null>(null)
  let deleting = $state(false)
  type PlaylistKind = 'liked' | 'owned' | 'saved'
  let optionsTarget = $state<{ pl: NormalizedPlaylist; kind: PlaylistKind } | null>(null)
  let optionsClosing = $state(false)
  let optionsOrigin: HTMLElement | null = null
  let pendingAction: (() => void) | null = null
  function openOptions(pl: NormalizedPlaylist, kind: PlaylistKind, origin: HTMLElement) {
    optionsClosing = false
    optionsOrigin = origin
    pendingAction = null
    optionsTarget = { pl, kind }
  }
  function groupLongPress(node: HTMLElement, item: { pl: NormalizedPlaylist; kind: 'owned' | 'saved' }) {
    let current = item
    const action = mobileLongPress(node, { enabled: () => isTouchDevice(), open: () => openOptions(current.pl, current.kind, node) })
    return { update(next: typeof item) { current = next }, destroy() { action.destroy() } }
  }
  function closeOptions(action: (() => void) | null = null) {
    pendingAction = action
    if (optionsTarget) {
      if ($responsive.isMobile) { editTarget = null; groupTarget = null }
      optionsClosing = true
    }
  }
  function dismissOptions(): void {
    if ($responsive.isMobile && editTarget) { if (!editBusy) editTarget = null }
    else if ($responsive.isMobile && groupTarget) groupTarget = null
    else closeOptions()
  }
  function finishOptions() {
    optionsTarget = null
    const action = pendingAction
    pendingAction = null
    if (action) tick().then(() => { optionsOrigin?.focus({ preventScroll: true }); action() })
  }
  $effect(() => { if (!auth.isLoggedIn) closeOptions() })

  // 轻提示
  let notice = $state('')

  const emptyLibrary: LibraryData = {
    stats: { follow: null, fans: null, playlist: null },
    createdPlaylists: [],
    savedPlaylists: [],
    likedPlaylist: null,
    profile: { nickname: '', avatarUrl: '', identityLabel: '', signature: '', level: null, listenSongs: null },
  }

  let data = $derived(library || emptyLibrary)
  let savedPlaylists = $derived(data.savedPlaylists || [])
  let createdPlaylists = $derived(data.createdPlaylists || [])
  let likedPlaylist = $derived(data.likedPlaylist)
  // “我喜欢的音乐”同时出现在 savedPlaylists 里，网格首位单独渲染后排除
  let otherSavedPlaylists = $derived(likedPlaylist ? savedPlaylists.filter(p => p.id !== likedPlaylist.id) : savedPlaylists)
  const allGroupPlaylists = $derived([...createdPlaylists.map(pl => ({ pl, kind: 'owned' as const })), ...otherSavedPlaylists.map(pl => ({ pl, kind: 'saved' as const }))])
  // 分组只用来筛选唱片柜，不再一层套一层地铺卡片
  const groupOptions = $derived([
    { id: 'all', title: '全部' },
    { id: 'netease', title: '网易云歌单' },
    { id: 'bili', title: 'B站歌单' },
    ...customGroups.map(group => ({ id: `custom:${group.id}`, title: group.name })),
  ])
  const matchedPlaylists = $derived(allGroupPlaylists.filter(item => {
    if (groupFilter === 'bili') return false
    if (groupFilter.startsWith('custom:')) {
      const group = customGroups.find(entry => `custom:${entry.id}` === groupFilter)
      return !!group && group.playlistIds.includes(String(item.pl.id))
    }
    return true
  }))
  const showBiliCards = $derived(groupFilter === 'all' || groupFilter === 'bili')
  const biliConnected = $derived(biliState === 'ready')
  const biliNeedsConnect = $derived(!biliConnected && biliState !== 'loading')
  const matchedBiliFolders = $derived(!auth.isLoggedIn || showBiliCards ? biliVisible : [])
  // 唱片柜卡片：自己创建 / 收藏 / B 站收藏夹共用一个牌堆
  const cabinetCards = $derived<CabinetCard[]>([
    ...matchedPlaylists.map(item => ({
      id: String(item.pl.id),
      name: String(item.pl.name ?? '未命名歌单'),
      cover: String(item.pl.picUrl ?? ''),
      count: Number(item.pl.trackCount ?? 0),
      kind: item.kind,
    })),
    ...matchedBiliFolders.map(folder => ({
      id: `bili:${folder.id}`,
      name: folder.title,
      cover: biliCover(folder.cover) ?? '',
      count: folder.count,
      kind: 'bili' as const,
    })),
  ])

  // ── 历史日推 / 听歌统计 / 云盘 / 最近播放：全部读真实数据，拿不到就显示占位 ──
  const insights = createLibraryInsights()
  const dailyDates = $derived(insights.dailyDates)
  const dailySlots = $derived(insights.dailySlots)
  const dailySelectedDate = $derived(insights.dailySelectedDate)
  const dailySelectedSlot = $derived(insights.dailySelectedSlot)
  const dailySelectedCount = $derived(insights.dailySelectedCount)
  const dailyLoading = $derived(insights.dailyLoading)
  const weekly = $derived(insights.weekly)
  const weeklyBars = $derived(insights.weeklyBars)
  const weekPlayTotal = $derived(insights.weekPlayTotal)
  const statsSelectedDay = $derived(insights.statsSelectedDay)
  const statsSelected = $derived(insights.statsSelected)
  const statsParts = $derived(insights.statsParts)
  const recentRows = $derived(insights.recentRows)
  const cloudCount = $derived(insights.cloudCount)
  const cloudLatest = $derived(insights.cloudLatest)
  const cloudCapacity = $derived(insights.cloudCapacity)
  const cloudProgress = $derived(insights.cloudProgress)
  const loadInsights = insights.loadInsights
  const selectDaily = insights.selectDaily
  let songActions = $state<{ bindRow: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void } } | null>(null)

  function openCabinetCard(card: CabinetCard, element?: HTMLElement | null): void {
    if (card.kind === 'bili') {
      const folder = biliVisible.find(entry => `bili:${entry.id}` === card.id)
      if (folder) void router.goBiliFolder(folder)
      return
    }
    const item = allGroupPlaylists.find(entry => String(entry.pl.id) === card.id)
    if (item) openGroupPlaylist(item.pl)
  }

  function manageCabinetCard(card: CabinetCard, event: MouseEvent | KeyboardEvent): void {
    if (card.kind === 'bili') {
      const folder = biliVisible.find(entry => `bili:${entry.id}` === card.id)
      if (folder) biliManageTarget = folder
      return
    }
    const item = allGroupPlaylists.find(entry => String(entry.pl.id) === card.id)
    if (!item) return
    openOptions(item.pl, item.kind, event.currentTarget as HTMLElement)
  }

  // 返回资料库时把牌堆停回原来那张（位置随卡片一起存，卡片异步到位也不怕）
  let returnRestored = false
  $effect(() => {
    if (!returning) { returnRestored = false; return }
    if (returnRestored || !cabinetCards.length) return
    if (typeof returning.cabinetFocus === 'number' && returning.cabinetFocus >= 0) {
      cabinetFocus = Math.min(returning.cabinetFocus, cabinetCards.length - 1)
    } else {
      const index = cabinetCards.findIndex(card => card.id === returning.playlistId)
      if (index >= 0) cabinetFocus = index
    }
    if (returning.group === 'stack' || returning.group === 'browse') cabinetMode = 'browse'
    else if (returning.group === 'list' || returning.group === 'grid') cabinetMode = returning.group
    returnRestored = true
  })

  // 喜爱歌曲：九宫格封面（按专辑去重，最多 9 张）
  let likedCovers = $state<string[]>(initial?.likedCovers ?? [])
  const mosaicCells = $derived(Array.from({ length: 9 }, (_, index) => likedCovers[index] ?? ''))
  // 三列各自高度比例不同，整块才是瀑布流而不是九宫格
  const mosaicColumns = $derived([mosaicCells.slice(0, 3), mosaicCells.slice(3, 6), mosaicCells.slice(6, 9)])
  const likedCount = $derived(likedPlaylist ? displayCount(likedPlaylist.trackCount) : '0')
  const accountSummary = $derived(summarizeLibraryAccount(String(auth.user?.userId ?? ''), library, {
    nickname: auth.user?.nickname,
    avatarUrl: auth.user?.avatarUrl,
  }, {
    cloudCount,
    biliPlaylistCount: biliConnected ? biliVisible.length : 0,
  }))
  $effect(() => {
    if (biliState === 'ready' || biliState === 'loggedOut' || biliState === 'error') sourceStatus.setBiliConnected(biliState === 'ready')
    if (!auth.isLoggedIn) return
    const bilibiliConnected = biliState === 'ready' ? true : biliState === 'loggedOut' || biliState === 'error' ? false : null
    libraryAccount.publish({ ...accountSummary, bilibiliConnected })
  })

  // 资料库顶部随当前封面主色变化的柔和氛围光
  let ambientRgb = $state('225 59 75')
  $effect(() => {
    const cover = player.cover
    if (!cover) { ambientRgb = '225 59 75'; return }
    let cancelled = false
    void extractCoverAccent(coverUrl(cover, 96)).then(color => {
      if (!cancelled && color) ambientRgb = `${color.r} ${color.g} ${color.b}`
    })
    return () => { cancelled = true }
  })

  let likedBusy = $state(false)
  let syncing = $state(false)

  async function playLiked(): Promise<void> {
    const id = likedPlaylist?.id
    if (!id || likedBusy) return
    likedBusy = true
    try {
      const res = await ncm.playlistTracks(id as SongId, 200, 0)
      const r = rec(res)
      const songs = Array.isArray(r?.songs) ? r.songs : []
      const normalized = songs.map(normalizeSong).filter((song): song is NonNullable<typeof song> => song !== null)
      if (!normalized.length) { showNotice('我喜欢的音乐里还没有歌曲'); return }
      player.playQueue(normalized as unknown as CompactTrackInput[], 0)
      showNotice('开始播放我喜欢的音乐')
    } catch {
      showNotice('读取喜欢的歌曲失败')
    } finally {
      likedBusy = false
    }
  }

  async function syncLibrary(): Promise<void> {
    if (syncing) return
    syncing = true
    try {
      await Promise.all([
        auth.isLoggedIn && auth.user?.userId ? load() : Promise.resolve(),
        loadInsights(),
        sourceStatus.refresh(),
      ])
      showNotice(error ? '同步失败，请稍后重试' : '资料库已同步')
    } finally {
      syncing = false
    }
  }

  function openLikedPlaylist(): void {
    if (!likedPlaylist) { onNavigate?.('liked'); return }
    onOpenPlaylist?.(likedPlaylist.id as SongId, true, { ...likedPlaylist, specialType: 5, coverTiles: [...likedCovers] })
  }

  function libraryScope(): string | null {
    const uid = auth.user?.userId
    return auth.isLoggedIn && uid ? JSON.stringify([apiSession.getBase(), String(uid)]) : null
  }

  function readLibrarySnapshot(scope: string | null) {
    if (!scope) return null
    const snapshot = readPageSnapshot<{ library: LibraryData; likedCovers: string[] }>('startup-library-v1', scope)
    return snapshot?.library?.profile && snapshot.library.stats &&
      Array.isArray(snapshot.library.createdPlaylists) && Array.isArray(snapshot.library.savedPlaylists) &&
      Array.isArray(snapshot.likedCovers) ? snapshot : null
  }

  function save(scope: string): void {
    savePageSnapshot('startup-library-v1', scope, { library, likedCovers })
  }

  async function loadLikedCovers(liked: NormalizedPlaylist | null, rid: number, scope: string): Promise<void> {
    const id = liked?.id
    if (!id) { likedCovers = []; return }
    try {
      const res = await ncm.playlistTracks(id as SongId, 12, 0)
      if (rid !== _requestId || scope !== libraryScope()) return
      const r = rec(res)
      const songs = Array.isArray(r?.songs) ? r.songs : []
      const seen = new Set<string>()
      const covers: string[] = []
      for (const song of songs) {
        const x = rec(song)
        const pic = rec(x?.al)?.picUrl ?? rec(x?.album)?.picUrl
        if (typeof pic !== 'string' || !pic || seen.has(pic)) continue
        seen.add(pic)
        covers.push(pic)
        if (covers.length >= 9) break
      }
      likedCovers = covers
      save(scope)
    } catch {
      // 拉不到就回退灰底红星
    }
  }

  function rec(v: unknown): Record<string, unknown> | null {
    return typeof v === 'object' && v !== null && !Array.isArray(v) ? v as Record<string, unknown> : null
  }

  function count(v: unknown): number | null {
    if (v === null || v === undefined || v === '') return null
    const n = Number(v)
    return Number.isFinite(n) && n >= 0 ? n : null
  }

  function displayCount(value: number | null | undefined): string {
    return value == null ? '—' : formatPlayCount(value) || '0'
  }

  function isOwnPlaylist(p: unknown, uid: SongId): boolean {
    const r = rec(p) as RawPlaylist | null
    return String(r?.creator?.userId ?? '') === String(uid) && r?.specialType !== 5
  }

  async function load(): Promise<void> {
    const rid = ++_requestId; loading = true; error = ''
    const scope = libraryScope()
    if (!scope) { loading = false; library = null; return }
    try {
      const rawUid: unknown = auth.user?.userId || auth.user?.id
      const uid: SongId = typeof rawUid === 'number' || typeof rawUid === 'string' ? rawUid : 0
      const [all, subRes, detailRes] = await Promise.all([
        loadLibraryPlaylists(ncm.userPlaylist, uid, () => rid === _requestId && scope === libraryScope()),
        ncm.userSubcount().catch(() => ({})),
        ncm.userDetail(uid, { refresh: true }).catch(() => ({})),
      ])
      // 请求期间换号时，过期结果不得写进新账号的状态与快照
      if (rid !== _requestId || scope !== libraryScope()) return

      const saved = all.filter(p => !isOwnPlaylist(p, uid)).map(normalizePlaylist).filter((p): p is NormalizedPlaylist => p !== null)
      const created = all.filter(p => isOwnPlaylist(p, uid)).map(normalizePlaylist).filter((p): p is NormalizedPlaylist => p !== null)
      const liked = normalizePlaylist(all.find(p => {
        const r = rec(p) as RawPlaylist | null
        return String(r?.creator?.userId ?? '') === String(uid) && r?.specialType === 5
      }))

      const subR = rec(subRes)
      const sub = rec(subR?.data) || subR || {}
      const detailR = rec(detailRes)
      const detail = rec(detailR?.data) || detailR || {}
      const freshProfile = rec(detail.profile) ?? rec(detailR?.profile)
      const profile = freshProfile ?? {}
      const identify = rec(detailR?.identify) || rec(detail.identify) || {}
      const mainAuth = rec(profile.mainAuthType) || {}
      const createdCount = count(sub.createdPlaylistCount)
      const savedCount = count(sub.subPlaylistCount)

      const previous = library
      if (!liked || String(liked.id) !== String(previous?.likedPlaylist?.id)) likedCovers = []
      library = {
        stats: {
          follow: count(profile.follows ?? detail.follows ?? sub.followCount) ?? previous?.stats.follow ?? null,
          fans: count(profile.followeds ?? detail.followeds ?? sub.followedCount) ?? previous?.stats.fans ?? null,
          playlist: createdCount !== null && savedCount !== null ? createdCount + savedCount : count(profile.playlistCount ?? detail.playlistCount) ?? previous?.stats.playlist ?? null,
        },
        createdPlaylists: created,
        savedPlaylists: saved,
        likedPlaylist: liked,
        profile: {
          nickname: String(profile.nickname ?? auth.user?.nickname ?? ''),
          avatarUrl: String(profile.avatarUrl ?? auth.user?.avatarUrl ?? ''),
          identityLabel: String(mainAuth.desc ?? identify.imageDesc ?? profile.detailDescription ?? previous?.profile.identityLabel ?? ''),
          signature: String(profile.signature ?? previous?.profile.signature ?? ''),
          level: count(detail.level ?? profile.level) ?? previous?.profile.level ?? null,
          listenSongs: count(detail.listenSongs ?? profile.listenSongs) ?? previous?.profile.listenSongs ?? null,
        },
      }
      save(scope)
      void loadLikedCovers(liked, rid, scope)
    } catch (e) {
      if (rid === _requestId) error = ((e as { message?: unknown } | null | undefined)?.message || '加载失败') as string
    } finally {
      if (rid === _requestId) loading = false
    }
  }

  const timers = new Set<SafeTimer>()
  function safeTimeout(fn: () => void, ms: number): SafeTimer {
    const id = setTimeout(() => { timers.delete(id); fn() }, ms)
    timers.add(id)
    return id
  }

  function showNotice(text: string): void {
    notice = text
    safeTimeout(() => { if (notice === text) notice = '' }, 1800)
  }

  function confirmUnsubscribe(pl: NormalizedPlaylist): void {
    unsubscribeTarget = pl
  }

  function closeUnsubscribe(): void {
    if (unsubscribing) return
    unsubscribeTarget = null
  }

  async function submitUnsubscribe(): Promise<void> {
    const pl = unsubscribeTarget
    if (!pl?.id || unsubscribing) return
    unsubscribing = true
    try {
      const result = await runLibraryPlaylistAction('unsubscribe', pl.id as SongId, ncm)
      // 失败时不关弹窗、不动列表，只提示
      if (!result.ok) { showNotice(result.message); return }
      unsubscribeTarget = null
      showNotice(result.message)
      notifyPlaylistChange(pl.id as SongId)
    } finally {
      unsubscribing = false
    }
  }

  function confirmDelete(pl: NormalizedPlaylist): void {
    deleteTarget = pl
  }

  function closeDelete(): void {
    if (deleting) return
    deleteTarget = null
  }

  async function submitDelete(): Promise<void> {
    const pl = deleteTarget
    if (!pl?.id || deleting) return
    deleting = true
    try {
      const result = await runLibraryPlaylistAction('delete', pl.id as SongId, ncm)
      if (!result.ok) { showNotice(result.message); return }
      deleteTarget = null
      showNotice(result.message)
      notifyPlaylistChange(pl.id as SongId)
    } finally {
      deleting = false
    }
  }

  $effect(() => {
    const uid = auth.user?.userId ?? null
    const scope = libraryScope()
    if (scope !== ownerScope) {
      const snapshot = readLibrarySnapshot(scope)
      _requestId++; library = snapshot?.library ?? null; likedCovers = snapshot?.likedCovers ?? []; ownerScope = scope
      libraryReturn = null
      closeOptions(); showCreateModal = false; editTarget = null; groupTarget = null; deleteTarget = null; unsubscribeTarget = null
    }
    if (auth.isLoggedIn && uid) void load()
    void loadInsights()
    // 歌单在别处被改名 / 删除 / 取消收藏时跟着刷新。不监听的话这份列表会一直拿着旧名字
    const reload = () => { void load() }
    window.addEventListener(PLAYLIST_CHANGE, reload)
    return () => {
      _requestId++
      window.removeEventListener(PLAYLIST_CHANGE, reload)
      timers.forEach(id => clearTimeout(id))
    }
  })
</script>

{#snippet libraryHeading()}
  <PageHeading class="library-topline" title="资料库" actionsClass="library-topline__tools">
    {#snippet actions()}
      <button type="button" class="library-quick-search" onclick={() => searchPalette.show()} aria-label="全局搜索：网易云、B 站" title="全局搜索（⌘K / Ctrl+K）">
        <Icon name="search" size={15} />
        <span>搜索曲库、歌单…</span>
        <kbd>⌘K</kbd>
      </button>
      <IconActionButton icon="refresh" label={syncing ? '正在同步资料库' : '同步资料库'} disabled={syncing} onclick={() => void syncLibrary()} />
    {/snippet}
  </PageHeading>
{/snippet}

{#snippet playlistFilters()}
  <div class="library-groups" role="group" aria-label="歌单分组">
    {#each groupOptions as option (option.id)}
      <button type="button" class:active={groupFilter === option.id} onclick={() => { groupFilter = option.id; cabinetFocus = 0 }}>{option.title}</button>
    {/each}
  </div>
{/snippet}

{#snippet biliEmptyState()}
  {#if biliState === 'loading'}
    <div class="library-bili-empty library-bili-empty--loading" role="status"><p>正在读取 B 站收藏夹…</p></div>
  {:else}
    <div class="library-bili-empty">
      <span class="library-bili-empty__mark" aria-hidden="true">B</span>
      <strong>尚未连接 B 站账号</strong>
      <p>连接后可直接导入 B 站收藏夹与多 P 音频，与网易云曲库混排播放</p>
      <button type="button" onclick={() => onNavigate?.('settings-sources')}>去连接</button>
    </div>
  {/if}
{/snippet}

<div class="library-page fade-in" style={`--ambient-rgb:${ambientRgb}`}>
  <div class="library-ambient" aria-hidden="true"></div>
  {#if !auth.isLoggedIn}
    <div class="library-unified">
      {@render libraryHeading()}

      <div class="library-guest-login">
        <div><h2>登录后同步你的歌单</h2><p>网易云歌单和「我喜欢的音乐」，登录一次就都在这里</p></div>
        <div class="library-guest-actions">
          <button class="library-login-btn" type="button" onclick={onOpenLogin}>登录网易云</button>
          {#if biliAvailable}<button class="library-guest-ghost" type="button" onclick={() => onNavigate?.('settings-sources')}>{biliState === 'ready' ? '管理 B 站账号' : '连接 B 站'}</button>{/if}
        </div>
      </div>

      <div class="library-guest-content">
        <div class="library-guest-recent"><RecentTracksModule limit={$responsive.isMobile ? 3 : 4} onOpenAll={() => onNavigate?.('recent')} /></div>
        <div class="library-guest-links">
          <button class="library-entry" type="button" onclick={() => onNavigate?.('localMusic')}>
            <span class="library-entry__head"><Icon name="music" size={16} /><strong>本地音乐</strong></span>
            <span class="library-entry__meta">扫描并管理本机音乐</span>
          </button>
          <button class="library-entry" type="button" onclick={() => onNavigate?.('listeningStats')}>
            <span class="library-entry__head"><Icon name="audio-quality" size={16} /><strong>听歌统计</strong></span>
            <span class="library-entry__meta">最近 7 天的聆听时长</span>
          </button>
        </div>
      </div>

      <section class="library-playlists" aria-label="我的歌单">
        {#if biliState === 'ready'}
          <PlaylistCabinet cards={cabinetCards.filter(card => card.kind === 'bili')} title="B 站收藏夹" createLabel="新建收藏夹" bind:mode={cabinetMode} bind:focus={cabinetFocus}
            onOpen={openCabinetCard} onManage={manageCabinetCard} onCreate={() => showBiliCreate = true} />
        {:else if biliState === 'loading'}<p class="library-section-empty">正在读取 B 站收藏夹…</p>
        {:else if biliState === 'error'}<ErrorBlock message="B 站收藏夹加载失败" onRetry={loadBili} />
        {:else}
        <div class="library-guest-shelf">
          {#each [0, 1, 2] as slot (slot)}
            <span class="library-guest-shelf__slot" aria-hidden="true"><Icon name="disc" size={28} /></span>
          {/each}
          <p class="library-guest-shelf__note">登录音乐服务后，你的歌单和收藏夹会显示在这里</p>
        </div>
        {/if}
      </section>
    </div>
  {:else}
    {#if notice}<div class="library-notice" role="status">{notice}</div>{/if}

    <div class="library-unified">
      {@render libraryHeading()}
      <LibraryAccountCard
        compact
        profile={accountSummary.profile}
        onSearch={() => searchPalette.show()}
        connections={[
          { id: 'netease', label: '网易云', connected: auth.isLoggedIn && auth.cookieOk, onOpen: () => onNavigate?.('settings-sources') },
          { id: 'bilibili', label: 'B站', connected: biliConnected, onOpen: () => onNavigate?.('settings-sources') },
        ]}
        follow={accountSummary.follow}
        fans={accountSummary.fans}
        stats={accountSummary.stats}
      />

      <LibraryBento
        {likedCount}
        {likedBusy}
        {mosaicColumns}
        onOpenLiked={openLikedPlaylist}
        onPlayLiked={() => void playLiked()}
        cloudCountLabel={cloudCount == null ? '—' : displayCount(cloudCount) || '0'}
        {cloudCapacity}
        {cloudProgress}
        {cloudLatest}
        {onNavigate}
        dailyDatesCount={dailyDates.length}
        {dailySlots}
        {dailySelectedDate}
        {dailySelectedSlot}
        {dailySelectedCount}
        {dailyLoading}
        onSelectDaily={selectDaily}
        statsValue={statsParts.value}
        statsUnit={statsParts.unit}
        {weekPlayTotal}
        {weekly}
        {weeklyBars}
        {statsSelectedDay}
        {statsSelected}
        onSelectStatsDay={(index) => { insights.statsSelectedDay = index }}
      />

      <section class="library-playlists" aria-label="我的歌单">
        {#if error && !library}<ErrorBlock message={error} onRetry={load} />
        {:else if loading && !library}<p class="library-section-empty">正在整理歌单…</p>
        {:else}
          {#if error}<div class="collection-error" role="alert">歌单更新失败，仍显示上次的数据：{error} <button type="button" onclick={() => void load()}>重试</button></div>{/if}
          {#if groupLoadError}<p class="collection-error" role="alert">{groupLoadError}</p>{/if}
          <div bind:this={collectionRoot}>
            <PlaylistCabinet
              cards={cabinetCards}
              bind:mode={cabinetMode}
              bind:focus={cabinetFocus}
              returnId={returning?.playlistId ?? ''}
              title={groupFilter === 'bili' ? 'B 站收藏夹' : '私人歌单'}
              createLabel={groupFilter === 'bili' ? '新建收藏夹' : '新建歌单'}
              createOptions={groupFilter === 'all' && biliConnected
                ? [
                  { label: '新建歌单', onSelect: () => (showCreateModal = true) },
                  { label: '新建 B 站收藏夹', onSelect: () => (showBiliCreate = true) },
                ]
                : []}
              filters={groupOptions.length > 2 ? playlistFilters : undefined}
              empty={groupFilter === 'bili' && !biliConnected ? biliEmptyState : undefined}
              onOpen={openCabinetCard}
              onManage={manageCabinetCard}
              onCreate={groupFilter === 'bili' ? (biliConnected ? () => showBiliCreate = true : undefined) : () => showCreateModal = true}
            />
          </div>
          {#if groupFilter !== 'bili' && biliNeedsConnect}
            <div class="library-bili-guide">
              <span class="library-bili-guide__dot" aria-hidden="true"></span>
              <span class="library-bili-guide__text">连接 B 站账号，即可同步收藏夹与多 P 音频歌单</span>
              <button type="button" onclick={() => onNavigate?.('settings-sources')}>去连接</button>
            </div>
          {/if}
        {/if}
      </section>

      <section class="library-recents" aria-label="最近播放">
        <header class="library-recents__head"><h2>最近播放</h2><button type="button" onclick={() => onNavigate?.('recent')}>查看全部<Icon name="chevron-right" size={13} /></button></header>
        {#if $responsive.isMobile}
          <div class="playlist-track-surface library-recents__mobile">
            <SongList variant="rows" rows={recentRows} currentId={player.id} currentTrack={player.currentTrack} playing={player.playing} rowActions={songActions?.bindRow ?? null} emptyText="还没有播放记录"
              onPlay={(row) => player.playTrack(row.source as never, 0)} />
          </div>
        {:else}
          <div class="library-recents__grid">
            {#each withRowKeys(recentRows) as { key, row } (key)}
              <LibraryRecentTrack {row} current={player.id != null && String(player.id) === String(row.id)} playing={player.playing}
                rowActions={songActions?.bindRow ?? null} onPlay={(item) => player.playTrack(item.source as never, 0)} />
            {/each}
            {#if !recentRows.length}<p class="library-section-empty">还没有播放记录</p>{/if}
          </div>
        {/if}
      </section>
      <SongListActions onBindRow={(fn) => { songActions = { bindRow: fn } }} />
    </div>
  {/if}
</div>

<div class="library-management-portal" use:playlistPortal>
  <!-- 创建歌单弹窗 -->
  {#if showCreateModal}
    <CreatePlaylistModal
      onClose={() => showCreateModal = false}
      onCreated={load}
      onNotice={showNotice}
    />
  {/if}

  {#if showBiliCreate || biliManageTarget}
    <BiliFolderActions folder={biliManageTarget} onClose={() => { showBiliCreate = false; biliManageTarget = null }} />
  {/if}

  <!-- 编辑歌单（改名 / 改简介） -->
  {#if editTarget && !$responsive.isMobile}
    <PlaylistEditModal pl={editTarget} onClose={() => editTarget = null} onNotice={showNotice} />
  {/if}
  {#if groupTarget && !$responsive.isMobile}
    <PlaylistGroupPicker playlist={groupTarget} onClose={() => groupTarget = null} onNotice={showNotice} />
  {/if}

  <!-- 取消收藏确认 -->
  <ConfirmDialog
    show={!!unsubscribeTarget}
    title="取消收藏"
    message="确定要取消收藏「{unsubscribeTarget?.name}」吗？"
    confirmText="取消收藏"
    danger={true}
    onConfirm={submitUnsubscribe}
    onCancel={closeUnsubscribe}
  />

  <!-- 删除歌单确认 -->
  <ConfirmDialog
    show={!!deleteTarget}
    title="删除歌单"
    message="确定要删除「{deleteTarget?.name}」吗？删除后无法恢复。"
    confirmText="删除"
    danger={true}
    onConfirm={submitDelete}
    onCancel={closeDelete}
  />
</div>

{#if optionsTarget}
  {@const selected = optionsTarget}
  {@const actions: PlaylistAction[] = [
    { label: '打开歌单', icon: 'folder', onSelect: () => closeOptions(() => openGroupPlaylist(selected.pl)) },
    { label: '加入播放队列', icon: 'add', onSelect: () => closeOptions(() => void queuePlaylist(selected.pl.id, 'append')) },
    { label: '下一首插播', icon: 'queue', onSelect: () => closeOptions(() => void queuePlaylist(selected.pl.id, 'next')) },
    { label: '分享歌单', icon: 'share', onSelect: () => closeOptions(() => void sharePlaylist(selected.pl.id, String(selected.pl.name))) },
    { label: '整理分组', icon: 'folder', onSelect: () => {
      if ($responsive.isMobile) groupTarget = selected.pl
      else closeOptions(() => { groupTarget = selected.pl })
    } },
    // 管理项由策略模块决定：非本人歌单不会出现编辑/删除
    ...libraryPlaylistActions(selected.kind).map(action => ({
      label: action.label,
      icon: action.icon,
      danger: action.danger,
      onSelect: () => {
        if (action.id === 'edit' && $responsive.isMobile) { editTarget = selected.pl; return }
        closeOptions(() => {
          if (action.id === 'edit') editTarget = selected.pl
          else if (action.id === 'delete') confirmDelete(selected.pl)
          else confirmUnsubscribe(selected.pl)
        })
      },
    })),
  ]}
  <div class="library-options-portal" use:playlistPortal>
  <PlaylistActionSheet show={!optionsClosing} title={String(selected.pl.name)} cover={selected.pl.picUrl || ''} {actions} bottomOnDesktop
    onPlay={() => closeOptions(() => void queuePlaylist(selected.pl.id, 'play'))} onClose={() => closeOptions()} onDismiss={dismissOptions} onClosed={finishOptions}>
    {#snippet nested()}
      {#if $responsive.isMobile && editTarget}
        <PlaylistEditModal nested pl={editTarget} bind:saving={editBusy} onClose={() => editTarget = null} onNotice={showNotice} />
      {:else if $responsive.isMobile && groupTarget}
        <PlaylistGroupPicker nested playlist={groupTarget} onClose={() => groupTarget = null} onNotice={showNotice} />
      {/if}
    {/snippet}
  </PlaylistActionSheet>
  </div>
{/if}

<style>
  .library-page { position: relative; isolation: isolate; }
  .library-ambient {
    position: absolute; inset: -14px 0 auto 0; height: 320px; z-index: 0; pointer-events: none;
    background-color: rgb(var(--ambient-rgb, 225 59 75) / .14);
    -webkit-mask-image: radial-gradient(ellipse 68% 240px at 50% 0%, #000, transparent 72%);
    mask-image: radial-gradient(ellipse 68% 240px at 50% 0%, #000, transparent 72%);
    transition: background-color 500ms ease;
  }
  .library-unified { position: relative; z-index: 1; display: grid; gap: 22px; }
  .library-quick-search {
    display: inline-flex; align-items: center; gap: 8px; min-height: 34px; padding: 0 10px 0 12px;
    border: 1px solid var(--border); border-radius: 999px; background: color-mix(in srgb, var(--text) 4%, var(--bg-surface));
    color: var(--text-tertiary); font: inherit; font-size: 12px; cursor: pointer;
    transition: border-color 150ms ease, color 150ms ease, background-color 150ms ease;
  }
  .library-quick-search:hover { color: var(--text-secondary); border-color: var(--border-strong); background: var(--bg-hover); }
  .library-quick-search:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-quick-search kbd { padding: 1px 5px; border: 1px solid var(--border); border-radius: var(--radius-xs); background: var(--bg-elevated); color: var(--text-secondary); font: inherit; font-size: 10px; line-height: 1.5; white-space: nowrap; }
  .library-guest-links .library-entry { display: flex; flex-direction: column; gap: 4px; padding: 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); color: var(--text); text-align: left; cursor: pointer; box-shadow: var(--card-highlight); }
  .library-guest-links .library-entry__head { display: flex; align-items: center; gap: 7px; }
  .library-guest-links .library-entry__meta { color: var(--text-secondary); font-size: 12px; }
  .library-groups { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 0; }
  .library-groups button { min-height: 28px; padding: 0 12px; border: 1px solid var(--border); border-radius: 999px; background: color-mix(in srgb, var(--text) 3%, transparent); color: var(--text-secondary); font: inherit; font-size: 12px; cursor: pointer; white-space: nowrap; }
  .library-groups button:hover { color: var(--text); border-color: var(--border-strong); }
  .library-groups button.active { border-color: color-mix(in srgb, var(--accent) 35%, transparent); background: var(--accent-bg); color: var(--accent); }
  .library-groups button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-bili-guide { display: flex; align-items: center; gap: 10px; margin-top: 12px; padding: 10px 12px; border: 1px solid var(--border); border-radius: var(--radius-md); background: linear-gradient(180deg, color-mix(in srgb, var(--text) 2%, var(--bg-surface)), var(--bg-surface)); box-shadow: var(--card-highlight); color: var(--text-secondary); font-size: 12px; }
  .library-bili-guide__dot { flex: none; width: 8px; height: 8px; border-radius: 50%; background: #38a9f0; box-shadow: 0 0 0 3px rgb(56 169 240 / .18); }
  .library-bili-guide__text { flex: 1; min-width: 0; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
  .library-bili-guide button { flex: none; min-height: 30px; padding: 0 12px; border: 0; border-radius: 999px; background: var(--accent-bg); color: var(--accent); font: inherit; font-size: 11px; font-weight: 500; cursor: pointer; }
  .library-bili-guide button:hover { background: var(--accent-bg-hover); }
  .library-bili-guide button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-bili-empty { display: grid; justify-items: center; gap: 8px; padding: 32px 20px; border: 1px dashed color-mix(in srgb, #38a9f0 32%, var(--border)); border-radius: var(--radius-lg); background: linear-gradient(180deg, color-mix(in srgb, var(--text) 2%, var(--bg-surface)), var(--bg-surface)); box-shadow: var(--card-highlight); text-align: center; }
  .library-bili-empty__mark { display: grid; place-items: center; width: 40px; height: 40px; border: 1px solid rgb(56 169 240 / .3); border-radius: 50%; background: rgb(56 169 240 / .12); color: rgb(125 211 252); font-size: 14px; font-weight: 700; }
  .library-bili-empty strong { color: var(--text); font-size: 14px; font-weight: 700; }
  .library-bili-empty p { max-width: 360px; margin: 0; color: var(--text-secondary); font-size: 12px; line-height: 1.55; }
  .library-bili-empty button { margin-top: 4px; min-height: 34px; padding: 0 16px; border: 0; border-radius: 999px; background: var(--accent); color: #fff; font: inherit; font-size: 12px; font-weight: 500; cursor: pointer; }
  .library-bili-empty button:hover { background: var(--accent-hover); }
  .library-bili-empty--loading { min-height: 150px; align-content: center; }
  .library-recents { min-width: 0; display: grid; gap: 10px; }
  .library-recents__grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; align-items: stretch; }
  .library-recents__grid .library-section-empty { grid-column: 1 / -1; }
  .library-recents__head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .library-recents__head h2 { margin: 0; font-size: 18px; line-height: 1.3; }
  .library-recents__head button { display: inline-flex; align-items: center; gap: 2px; min-height: 30px; padding: 0 2px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12px; cursor: pointer; }
  .library-recents__head button:hover { color: var(--text); }

  :global(html.mobile-runtime) .library-page { max-width: 560px; }
  :global(html.mobile-runtime) .library-page :global(.library-topline) { display: none; }
  :global(html.mobile-runtime) .library-unified { gap: 14px; }
  :global(html.mobile-runtime) .library-ambient { inset: -8px 0 auto 0; height: 240px; }
  :global(html.mobile-runtime) .library-bili-guide { font-size: 11px; }
  :global(html.mobile-runtime) .library-bili-guide__text { white-space: normal; }
  /* 移动端最近播放保留单列，当前行左侧 2px 红色高亮条，动态音波由共享 SongRow 提供 */
  :global(html.mobile-runtime) .library-recents__mobile :global(.track-table tbody tr.active) { box-shadow: inset 2px 0 0 var(--accent); }
  :global(html.mobile-runtime) .library-recents__mobile :global(.track-table tbody tr.active .col-title) { color: var(--accent); }
  @media (max-width: 700px) {
    .library-recents__grid { grid-template-columns: minmax(0, 1fr); }
  }
  @media (max-width: 430px) {
    .library-quick-search span { display: none; }
  }
  @media (prefers-reduced-motion: reduce) {
    .library-ambient { transition: none; }
  }
  .library-management-portal { display: contents; }
</style>
