<script module lang="ts">
  let libraryReturn: { userId: unknown; group: string; playlistId: string; scrollTop: number; cabinetFocus?: number } | null = null
  // 从歌单页返回时资料库会整页重挂，最近播放先用上一次的行渲染，别再闪一次空列表
  let recentRowsCache: SongRowData[] = []
</script>

<script lang="ts">
  import type { SongId } from '../../types/music.ts'
  import type { Song as ModuleSong } from '../../types/music.ts'
  import type { LocalListeningStats } from '../../services/listening-stats.ts'
  import type { NormalizedPlaylist } from '../../utils/normalize.ts'
  import { auth } from '../../stores/auth.svelte.ts'
  import { ncm } from '../../api/client.ts'
  import { apiSession } from '../../api/session.ts'
  import { readPageSnapshot, savePageSnapshot } from '../../utils/storage.ts'
  import { normalizePlaylist } from '../../utils/normalize.ts'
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
  import PlaylistActionSheet, { queuePlaylist, sharePlaylist, playlistPortal, type PlaylistAction } from '../../components/PlaylistActionSheet.svelte'
  import LikedCoverFalls from '../../components/LikedCoverFalls.svelte'
  import LibraryAccountCard from '../../components/LibraryAccountCard.svelte'
  import RecentTracksModule from '../../components/RecentTracksModule.svelte'
  import { biliCover, createBiliFolder, deleteBiliFolder, loadBiliFolders, visibleBiliFolders, type BiliFolder } from '../../player/bilibili-library.ts'
  import BiliPromptModal from '../../components/BiliPromptModal.svelte'
  import { biliCall, biliPreviewAvailable } from '../../player/bilibili-transport.ts'
  import { BILI_FOLDERS_CHANGE, hiddenBiliFolders } from '../../player/bilibili-folders.ts'
  import { libraryPlaylistActions, runLibraryPlaylistAction } from '../../components/library-playlist-actions.ts'
  import { coverUrl, normalizeImageUrl } from '../../utils/image.ts'
  import { formatPlayCount } from '../../format.ts'
  import { reducedMotion, flyReturnCover } from '../../app/desktop-motion.ts'
  import { mobileLongPress } from '../../app/mobile-interaction.ts'
  import { readPlaylistGroups, PLAYLIST_GROUPS_CHANGE, type PlaylistGroup } from '../../services/playlist-groups.ts'
  import { loadLibraryPlaylists } from '../../services/library-playlists.ts'
  import { loadLocalRecentTracks } from '../../services/home.ts'
  import { cloudTracks } from '../../services/cloud-disk.ts'
  import { loadDailyHistoryDatesData, loadDailyHistoryDetailData } from '../../services/dailyHistory.ts'
  import { EMPTY_LOCAL_LISTENING_STATS, loadLocalListeningStats, loadWeeklyPlayCounts } from '../../services/listening-stats.ts'
  import { player } from '../../stores/player.svelte.ts'
  import SongListActions from '../../components/SongListActions.svelte'
  import PlaylistCabinet, { type CabinetCard, type CabinetMode } from '../../components/library/PlaylistCabinet.svelte'
  import SongList from '../../components/SongList.svelte'
  import { toSongRows, type SongRowData } from '../../components/song-row.ts'

  interface LibraryData {
    stats: { follow: number | null; fans: number | null; playlist: number | null }
    createdPlaylists: NormalizedPlaylist[]
    savedPlaylists: NormalizedPlaylist[]
    likedPlaylist: NormalizedPlaylist | null
    /** 资料概览用的最小身份信息；预告/周排行为空，由主页负责 */
    profile: { nickname: string; avatarUrl: string; backgroundUrl: string; identityLabel: string; signature: string; level: number | null; listenSongs: number | null }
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
  const returning = router.routeTransition === 'back' && router.previousView === 'playlist' && libraryReturn?.userId === auth.user?.userId ? libraryReturn : null
  // 唱片柜视图：stack 收纳 / browse 翻阅 / grid 网格，PC 与移动端共用同一份状态
  let cabinetMode = $state<CabinetMode>('stack')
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
  // 资料库内搜索：只过滤已收藏的歌单/收藏夹名称，不发请求
  let libSearchOpen = $state(false)
  let libQuery = $state('')
  /** 未登录网易云时只要知道 B 站连没连，不去拉整个收藏夹 */
  async function probeBili(): Promise<void> {
    try {
      const session = await biliCall<{ status: string }>('bili_session')
      biliState = session.status === 'success' ? 'ready' : 'loggedOut'
    } catch {
      biliState = 'error'
    }
  }

  async function loadBili(): Promise<void> {
    if (!biliPreviewAvailable()) return
    biliState = 'loading'
    const result = await loadBiliFolders()
    if (result.status === 'ok') { biliFolders = result.value; biliState = 'ready' }
    else biliState = result.status === 'loggedOut' ? 'loggedOut' : 'error'
  }

  // ── B 站收藏夹管理：建、删（视频的加入/移出/移动在收藏夹详情页的曲目菜单里） ──
  let showBiliCreate = $state(false)
  let biliDeleteTarget = $state<BiliFolder | null>(null)
  async function submitBiliCreate(title: string, privacy: boolean): Promise<void> {
    const result = await createBiliFolder(title, privacy)
    if (!result.ok) throw new Error(result.message)
    await loadBili()
    showNotice('已新建收藏夹')
  }
  async function confirmBiliDelete(): Promise<void> {
    const folder = biliDeleteTarget
    if (!folder) return
    const result = await deleteBiliFolder(folder.id)
    biliDeleteTarget = null
    if (!result.ok) { showNotice(result.message); return }
    showNotice('已删除收藏夹')
    await loadBili()
  }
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
    profile: { nickname: '', avatarUrl: '', backgroundUrl: '', identityLabel: '', signature: '', level: null, listenSongs: null },
  }

  let data = $derived(library || emptyLibrary)
  let savedPlaylists = $derived(data.savedPlaylists || [])
  let createdPlaylists = $derived(data.createdPlaylists || [])
  let likedPlaylist = $derived(data.likedPlaylist)
  // “我喜欢的音乐”同时出现在 savedPlaylists 里，网格首位单独渲染后排除
  let otherSavedPlaylists = $derived(
    likedPlaylist ? savedPlaylists.filter(p => p.id !== likedPlaylist.id) : savedPlaylists,
  )
  const allGroupPlaylists = $derived([...createdPlaylists.map(pl => ({ pl, kind: 'owned' as const })), ...otherSavedPlaylists.map(pl => ({ pl, kind: 'saved' as const }))])
  // 分组只用来筛选唱片柜，不再一层套一层地铺卡片
  const groupOptions = $derived([
    { id: 'all', title: '全部' },
    { id: 'netease', title: '网易云歌单' },
    { id: 'bili', title: 'B站歌单' },
    ...customGroups.map(group => ({ id: `custom:${group.id}`, title: group.name })),
  ])
  const libFilter = $derived(libQuery.trim().toLowerCase())
  const matchedPlaylists = $derived(allGroupPlaylists.filter(item => {
    if (groupFilter === 'bili') return false
    if (libFilter && !String(item.pl.name ?? '').toLowerCase().includes(libFilter)) return false
    if (groupFilter.startsWith('custom:')) {
      const group = customGroups.find(entry => `custom:${entry.id}` === groupFilter)
      return !!group && group.playlistIds.includes(String(item.pl.id))
    }
    return true
  }))
  const showBiliCards = $derived(groupFilter === 'all' || groupFilter === 'bili')
  const matchedBiliFolders = $derived(showBiliCards ? biliVisible.filter(folder => !libFilter || folder.title.toLowerCase().includes(libFilter)) : [])
  // 唱片柜卡片：自己创建 / 收藏 / B 站收藏夹共用一个牌堆
  const cabinetCards = $derived<CabinetCard[]>([
    ...matchedPlaylists.map(item => ({
      id: String(item.pl.id),
      name: String(item.pl.name ?? '未命名歌单'),
      cover: String(item.pl.picUrl ?? ''),
      count: Number(item.pl.trackCount ?? 0),
      kind: item.kind,
    })),
    ...(showBiliCards ? matchedBiliFolders.map(folder => ({
      id: `bili:${folder.id}`,
      name: folder.title,
      cover: biliCover(folder.cover) ?? '',
      count: folder.count,
      kind: 'bili' as const,
    })) : []),
  ])

  // ── 历史日推 / 听歌统计 / 最近播放：全部读真实数据，拿不到就显示占位 ──
  let dailyDates = $state<string[]>([])
  let listenStats = $state<LocalListeningStats>({ ...EMPTY_LOCAL_LISTENING_STATS })
  let weekly = $state<number[]>([0, 0, 0, 0, 0, 0, 0])
  let recentRows = $state<SongRowData[]>(recentRowsCache)
  let songActions = $state<{ bindRow: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void } } | null>(null)

  const weeklyBars = $derived.by(() => {
    const max = Math.max(1, ...weekly)
    return weekly.map(value => Math.max(6, Math.round((value / max) * 100)))
  })
  const weekPlayTotal = $derived(weekly.reduce((sum, value) => sum + value, 0))
  // 「19 小时 8 分钟」拆成主数字 + 单位，统计卡才有主次
  const statsParts = $derived.by(() => {
    const label = listenStats.durationLabel || '0 分钟'
    const matched = /^([\d.,]+)\s*(.*)$/.exec(label)
    return matched ? { value: matched[1], unit: (matched[2] ?? '').split(' ')[0] } : { value: label, unit: '' }
  })

  async function loadInsights(): Promise<void> {
    try {
      const dates = await loadDailyHistoryDatesData(ncm as never)
      dailyDates = dates.map(item => String((item as { date?: unknown }).date ?? '')).filter(Boolean).slice(0, 7)
      // 取最近 3 天，每天 2 首的封面交错排列，入口卡的瀑布流才是这几天真实推过的歌
      const days = await Promise.all(dailyDates.slice(0, 3).map(date => loadDailyHistoryDetailData(ncm as never, date).catch(() => [])))
      dailyEntryCovers = Array.from({ length: 6 }, (_, index) => days[index % days.length]?.[Math.floor(index / days.length)]?.picUrl ?? '').filter(Boolean)
    } catch {
      dailyDates = []
      dailyEntryCovers = []
    }
    if (auth.user?.userId) {
      try {
        const cloud = await ncm.userCloud(6, 0)
        cloudEntryCovers = cloudTracks(cloud).map(track => track.al.picUrl ?? '').filter(Boolean).slice(0, 6)
        cloudCount = Number((cloud as { count?: number } | null)?.count) || cloudEntryCovers.length
      } catch {
        cloudEntryCovers = []
        cloudCount = 0
      }
    } else {
      cloudEntryCovers = []
      cloudCount = 0
    }
    try {
      listenStats = await loadLocalListeningStats()
      weekly = await loadWeeklyPlayCounts()
    } catch {
      listenStats = { ...EMPTY_LOCAL_LISTENING_STATS }
    }
    try {
      const tracks = await loadLocalRecentTracks(8)
      recentRows = toSongRows(tracks)
      recentRowsCache = recentRows
    } catch {
      recentRows = []
    }
  }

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
      if (folder) biliDeleteTarget = folder
      return
    }
    const item = allGroupPlaylists.find(entry => String(entry.pl.id) === card.id)
    if (!item) return
    openOptions(item.pl, item.kind, event.currentTarget as HTMLElement)
  }

  // 返回资料库时把牌堆停回原来那张（位置随卡片一起存，卡片异步到位也不怕）
  let returnRestored = false
  $effect(() => {
    if (returnRestored || !returning || !cabinetCards.length) return
    if (typeof returning.cabinetFocus === 'number' && returning.cabinetFocus >= 0) {
      cabinetFocus = Math.min(returning.cabinetFocus, cabinetCards.length - 1)
    } else {
      const index = cabinetCards.findIndex(card => card.id === returning.playlistId)
      if (index >= 0) cabinetFocus = index
    }
    if (returning.group === 'stack' || returning.group === 'browse' || returning.group === 'grid') cabinetMode = returning.group
    returnRestored = true
  })

  // 喜爱歌曲：九宫格封面（按专辑去重，最多 9 张）
  let likedCovers = $state<string[]>(initial?.likedCovers ?? [])
  const mosaicCells = $derived(Array.from({ length: 9 }, (_, index) => likedCovers[index] ?? ''))
  // 三列各自高度比例不同，整块才是瀑布流而不是九宫格
  const mosaicColumns = $derived([mosaicCells.slice(0, 3), mosaicCells.slice(3, 6), mosaicCells.slice(6, 9)])
  // 云盘和日推入口拿各自真实的封面做瀑布流底图；统计卡不要封面
  let cloudEntryCovers = $state<string[]>([])
  let dailyEntryCovers = $state<string[]>([])
  let cloudCount = $state(0)
  // 按列切分，列数不整除时列高不同，配合不等高行才是瀑布流
  function mosaicColumnsOf(covers: string[], count: number): string[][] {
    return Array.from({ length: count }, (_, column) => covers.filter((_, index) => index % count === column))
  }
  const likedCount = $derived(likedPlaylist ? displayCount(likedPlaylist.trackCount) : '0')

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
          backgroundUrl: freshProfile
            ? normalizeImageUrl(profile.backgroundUrl) || normalizeImageUrl(profile.backgroundImageUrl)
            : previous?.profile.backgroundUrl ?? '',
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
    if (auth.isLoggedIn && uid) { void load(); void loadBili() }
    else if (biliAvailable) { void probeBili() }
    void loadInsights()
    // 歌单在别处被改名 / 删除 / 取消收藏时跟着刷新。不监听的话这份列表会一直拿着旧名字
    const reload = () => { void load() }
    const syncBili = () => { biliHidden = hiddenBiliFolders(); if (auth.isLoggedIn) void loadBili() }
    window.addEventListener(PLAYLIST_CHANGE, reload)
    window.addEventListener(BILI_FOLDERS_CHANGE, syncBili)
    return () => {
      _requestId++
      window.removeEventListener(PLAYLIST_CHANGE, reload)
      window.removeEventListener(BILI_FOLDERS_CHANGE, syncBili)
      timers.forEach(id => clearTimeout(id))
    }
  })
</script>

<div class="library-page fade-in">
  {#if !auth.isLoggedIn}
    <div class="library-unified">
      <header class="library-topline">
        <h1>资料库</h1>
        <div class="library-topline__tools">
          <button type="button" aria-label="音乐服务" title="音乐服务" onclick={() => onNavigate?.('settings-sources')}><Icon name="settings" size={18} /></button>
        </div>
      </header>

      <div class="library-guest-login">
        <div><h2>登录后同步你的歌单</h2><p>网易云歌单和「我喜欢的音乐」，登录一次就都在这里</p></div>
        <div class="library-guest-actions">
          <button class="library-login-btn" type="button" onclick={onOpenLogin}>登录网易云</button>
          {#if biliAvailable}<button class="library-guest-ghost" type="button" onclick={onOpenLogin}>{biliState === 'ready' ? 'B 站已连接' : '连接 B 站'}</button>{/if}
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
        <div class="library-guest-shelf">
          {#each [0, 1, 2] as slot (slot)}
            <span class="library-guest-shelf__slot" aria-hidden="true"><Icon name="disc" size={28} /></span>
          {/each}
          <p class="library-guest-shelf__note">登录网易云后，你创建和收藏的歌单会显示在这里</p>
        </div>
      </section>
    </div>
  {:else}
    {#if notice}<div class="library-notice" role="status">{notice}</div>{/if}

    <div class="library-unified">
      <header class="library-topline">
        <h1>资料库</h1>
        <div class="library-topline__tools">
          <button type="button" aria-label="搜索资料库" title="搜索资料库" aria-pressed={libSearchOpen} class:active={libSearchOpen} onclick={() => { libSearchOpen = !libSearchOpen; if (!libSearchOpen) libQuery = '' }}><Icon name="search" size={18} /></button>
          <button type="button" aria-label="音乐服务" title="音乐服务" onclick={() => onNavigate?.('settings-sources')}><Icon name="settings" size={18} /></button>
        </div>
      </header>
      {#if libSearchOpen}
        <input class="library-filter" type="search" placeholder="搜索已收藏的歌单与收藏夹" aria-label="搜索资料库" bind:value={libQuery} />
      {/if}
      <LibraryAccountCard
        compact
        profile={{ ...data.profile, nickname: data.profile.nickname || auth.user?.nickname || '我的资料库',
          avatarUrl: data.profile.avatarUrl || auth.user?.avatarUrl || '' }}
        connections={[
          { id: 'netease', label: '网易云', connected: auth.isLoggedIn && auth.cookieOk, onOpen: () => onNavigate?.('settings-sources') },
          { id: 'bilibili', label: 'B站', connected: biliState === 'ready', onOpen: () => onNavigate?.('settings-sources') },
        ]}
        follow={displayCount(data.stats.follow)}
        fans={displayCount(data.stats.fans)}
        stats={[
          { label: '累计听歌', value: displayCount(data.profile.listenSongs) },
          { label: '喜欢歌曲', value: displayCount(likedPlaylist?.trackCount) },
          { label: '我的歌单', value: displayCount(library ? createdPlaylists.length + otherSavedPlaylists.length : null) },
        ]}
      />

      <div class="library-hero">
        <button type="button" class="library-favorite" data-motion="card" aria-label={`打开我喜欢的音乐，${likedCount} 首歌曲`} onclick={openLikedPlaylist}>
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

        <div class="library-hero__entries">
        <button class="library-entry library-entry--cloud" type="button" onclick={() => onNavigate?.('cloud')}>
          {@render entryMosaic(cloudEntryCovers, true)}
          <span class="library-entry__head"><Icon name="cloud" size={16} /><strong>网易云云盘</strong></span>
          <span class="library-entry__meta">{cloudCount ? `${cloudCount} 首上传歌曲` : '我的上传'}</span>
          <span class="library-entry__cta" aria-hidden="true">打开<Icon name="chevron-right" size={12} /></span>
        </button>

        <button class="library-entry" type="button" onclick={() => onNavigate?.('dailyHistory')}>
          {@render entryMosaic(dailyEntryCovers)}
          <span class="library-entry__head"><Icon name="calendar" size={16} fill="none" strokeWidth={1.6} /><strong>历史日推</strong></span>
          <span class="library-entry__meta">{dailyDates.length ? `${dailyDates.length} 天可回看` : '暂无可回看的推荐'}</span>
          <span class="library-entry__days" aria-hidden="true">
            {#each Array.from({ length: 7 }, (_, index) => dailyDates[index] ?? '') as day, index (index)}
              <i class:on={Boolean(day)}></i>
            {/each}
          </span>
        </button>

        <button class="library-entry library-entry--stats" type="button" onclick={() => onNavigate?.('listeningStats')}>
          <span class="library-entry__head"><Icon name="audio-quality" size={16} /><strong>听歌统计</strong></span>
          <span class="library-entry__stat">
            <b>{statsParts.value}</b>
            <small>{statsParts.unit}</small>
          </span>
          <span class="library-entry__meta">{weekPlayTotal} 次 / 近 7 天</span>
          <span class="library-entry__chart" aria-hidden="true">
            {#each weeklyBars as height, index (index)}<b style={`height:${height}%`} class:peak={height >= 100}></b>{/each}
          </span>
        </button>
        </div>
      </div>

      <section class="library-playlists" aria-label="我的歌单">        {#if error && !library}<ErrorBlock message={error} onRetry={load} />
        {:else if loading && !library}<p class="library-section-empty">正在整理歌单…</p>
        {:else}
          {#if error}<div class="collection-error" role="alert">歌单更新失败，仍显示上次的数据：{error} <button type="button" onclick={() => void load()}>重试</button></div>{/if}
          {#if groupLoadError}<p class="collection-error" role="alert">{groupLoadError}</p>{/if}
          {#if groupOptions.length > 2}
            <div class="library-groups" role="group" aria-label="歌单分组">
              {#each groupOptions as option (option.id)}
                <button type="button" class:active={groupFilter === option.id} onclick={() => { groupFilter = option.id; cabinetFocus = 0 }}>{option.title}</button>
              {/each}
            </div>
          {/if}
          <div bind:this={collectionRoot}>
            <PlaylistCabinet
              cards={cabinetCards}
              bind:mode={cabinetMode}
              bind:focus={cabinetFocus}
              returnId={returning?.playlistId ?? ''}
              createOptions={showBiliCards && biliState === 'ready'
                ? [
                  { label: '新建歌单', onSelect: () => (showCreateModal = true) },
                  { label: '新建 B 站收藏夹', onSelect: () => (showBiliCreate = true) },
                ]
                : []}
              onOpen={openCabinetCard}
              onManage={manageCabinetCard}
              onCreate={() => (showCreateModal = true)}
            />
          </div>
          {#if biliState === 'loggedOut' || biliState === 'error'}
            <button type="button" class="library-bili-hint" onclick={() => (biliState === 'error' ? void loadBili() : onNavigate?.('settings-sources'))}>
              {biliState === 'loggedOut' ? 'B 站未登录 · 去音源设置登录后可在这里看到收藏夹' : 'B 站收藏夹加载失败 · 点此重试'}
            </button>
          {/if}
        {/if}
      </section>

      <section class="library-recents" aria-label="最近播放">
        <header class="library-recents__head"><h2>最近播放</h2><button type="button" onclick={() => onNavigate?.('recent')}>查看全部<Icon name="chevron-right" size={13} /></button></header>
        <div class="playlist-track-surface">
          <SongList rows={recentRows} currentId={player.id} rowActions={songActions?.bindRow ?? null} emptyText="还没有播放记录"
            onPlay={(row) => player.playTrack(row.source as never, 0)} />
        </div>
      </section>
      <SongListActions onBindRow={(fn) => { songActions = { bindRow: fn } }} />

      <div class="library-service">
        <button type="button" onclick={() => onNavigate?.('settings-sources')}><Icon name="settings" size={14} />管理连接</button>
      </div>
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

  <!-- B 站收藏夹：新建 / 删除 -->
  {#if showBiliCreate}
    <BiliPromptModal
      title="新建 B 站收藏夹"
      placeholder="收藏夹名称"
      maxlength={20}
      privacyLabel="设为私密收藏夹"
      confirmText="创建"
      onClose={() => showBiliCreate = false}
      onSubmit={submitBiliCreate}
    />
  {/if}
  <ConfirmDialog
    show={!!biliDeleteTarget}
    title="删除 B 站收藏夹"
    message="确定要删除「{biliDeleteTarget?.title}」吗？收藏夹里的视频会一并移除。"
    confirmText="删除"
    danger={true}
    onConfirm={() => void confirmBiliDelete()}
    onCancel={() => biliDeleteTarget = null}
  />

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

{#snippet entryMosaic(covers: string[], wide = false)}
  {#if covers.length}
    <span class="library-entry__mosaic" class:wide aria-hidden="true">
      {#each mosaicColumnsOf(covers, wide ? 4 : 2) as column, columnIndex (columnIndex)}
        <span class="library-entry__mosaic-col">
          {#each column as cover, index (cover + index)}
            <img src={coverUrl(cover, 200)} alt="" loading="lazy" referrerpolicy="no-referrer" />
          {/each}
        </span>
      {/each}
      <span class="library-entry__scrim"></span>
    </span>
  {/if}
{/snippet}

<style>
  .library-unified { display: grid; gap: 28px; }
  .library-topline { display: flex; align-items: center; justify-content: space-between; gap: 12px; min-width: 0; }
  .library-topline h1 { margin: 0; font-size: 26px; line-height: 1.2; letter-spacing: -.02em; }
  .library-topline__tools { display: flex; gap: 6px; }
  .library-topline__tools button { width: 36px; height: 36px; display: grid; place-items: center; border: 0; border-radius: 50%; background: transparent; color: var(--text-secondary); cursor: pointer; }
  .library-topline__tools button:hover, .library-topline__tools button.active { background: var(--bg-hover); color: var(--text); }
  .library-filter { width: 100%; min-height: 42px; padding: 0 14px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-surface); color: var(--text); font-size: 14px; }
  .library-filter:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }
  .library-service { display: flex; justify-content: flex-end; padding-top: 10px; border-top: 1px solid var(--border); }
  .library-service button { display: inline-flex; align-items: center; gap: 6px; min-height: 32px; padding: 0 12px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; font-weight: 500; cursor: pointer; transition: background-color 150ms ease, color 150ms ease, border-color 150ms ease; }
  .library-service button:hover { border-color: color-mix(in srgb, var(--text) 18%, var(--border)); background: var(--bg-hover); color: var(--text); }
  /* 我喜欢的音乐：固定正方形，封面铺满整卡，标题压在底部渐变上 */
  .library-hero { display: grid; grid-template-columns: clamp(220px, 38%, 420px) minmax(0, 1fr); gap: 14px; align-items: stretch; }
  .library-hero__entries { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: repeat(2, minmax(0, 1fr)); gap: 10px; align-self: stretch; min-width: 0; }
  .library-hero__entries .library-entry--cloud { grid-column: 1 / -1; }
  .library-favorite { position: relative; display: block; aspect-ratio: 1; width: 100%; min-width: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); color: #fff; font: inherit; text-align: left; overflow: hidden; cursor: pointer; transition: border-color 150ms ease; }
  .library-favorite:hover { border-color: color-mix(in srgb, var(--text) 26%, var(--border)); }
  .library-favorite:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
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
  .library-favorite__info { position: absolute; inset: auto 0 0 0; display: grid; gap: 2px; padding: 16px; background: linear-gradient(to top, rgb(0 0 0 / .8), rgb(0 0 0 / .34) 62%, transparent); }
  .library-favorite__info strong { font-size: clamp(18px, 1.9vw, 24px); font-weight: 700; line-height: 1.25; text-shadow: 0 1px 3px rgb(0 0 0 / .45); }
  .library-favorite__info small { color: rgb(255 255 255 / .82); font-size: 12px; }
  .library-entry { position: relative; isolation: isolate; display: grid; grid-template-rows: auto auto 1fr; align-content: stretch; gap: 4px; min-width: 0; padding: 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: linear-gradient(180deg, color-mix(in srgb, var(--text) 3%, var(--bg-surface)), var(--bg-surface)); color: var(--text); text-align: left; overflow: hidden; cursor: pointer; transition: border-color 150ms ease, background 150ms ease; }
  .library-entry:hover { border-color: color-mix(in srgb, var(--text) 20%, var(--border)); background: linear-gradient(180deg, color-mix(in srgb, var(--text) 6%, var(--bg-surface)), var(--bg-surface)); }
  /* 入口卡也铺封面瀑布流：两列错落，云盘横条铺四列，压一层渐变保证文字可读 */
  .library-entry__mosaic { position: absolute; inset: 0; z-index: -1; display: grid; grid-template-columns: repeat(2, 1fr); gap: 1px; }
  .library-entry__mosaic.wide { grid-template-columns: repeat(4, 1fr); }
  .library-entry__mosaic-col { display: flex; flex-direction: column; gap: 1px; min-height: 0; }
  .library-entry__mosaic-col > img { flex: 1 1 0; min-height: 0; }
  .library-entry__mosaic-col > img:nth-child(2n) { flex-grow: 1.5; }
  .library-entry__mosaic-col > img:nth-child(3n) { flex-grow: .7; }
  .library-entry__mosaic img { width: 100%; object-fit: cover; animation: mosaicFade 220ms ease both; }
  /* 左上压一层底色保证文字可读，右下留出透明让瀑布流露出来 */
  /* 窄卡：上密下疏的竖向渐变，文字压在顶部干净区，封面在中下部露出来 */
  .library-entry__scrim { position: absolute; inset: 0; background: linear-gradient(180deg, color-mix(in srgb, var(--bg-surface) 95%, transparent) 0%, color-mix(in srgb, var(--bg-surface) 80%, transparent) 34%, color-mix(in srgb, var(--bg-surface) 44%, transparent) 72%, color-mix(in srgb, var(--bg-surface) 60%, transparent) 100%); }
  /* 云盘是横条：左侧给文字让出干净面板，右侧留封面，标题竖排居中 */
  .library-entry--cloud { align-content: center; grid-template-rows: none; padding-inline-end: 46%; }
  .library-entry--cloud .library-entry__scrim { background: linear-gradient(100deg, color-mix(in srgb, var(--bg-surface) 96%, transparent) 0%, color-mix(in srgb, var(--bg-surface) 84%, transparent) 30%, color-mix(in srgb, var(--bg-surface) 24%, transparent) 60%, transparent 90%); }
  .library-entry__cta { position: absolute; right: 14px; bottom: 14px; display: inline-flex; align-items: center; gap: 2px; padding: 0 9px; border-radius: 999px; background: color-mix(in srgb, var(--bg-surface) 68%, transparent); color: var(--text-secondary); font-size: 11px; line-height: 22px; opacity: 0; transition: opacity 150ms ease; }
  .library-entry--cloud:hover .library-entry__cta, .library-entry--cloud:focus-visible .library-entry__cta { opacity: 1; }
  .library-entry:hover .library-entry__mosaic { scale: 1.02; }
  .library-entry__mosaic { transition: scale 240ms var(--ease-out); }
  .library-entry__head { position: relative; display: flex; align-items: center; gap: 7px; min-width: 0; color: var(--text-secondary); }
  .library-entry__head :global(svg:first-child) { color: color-mix(in srgb, var(--accent) 70%, var(--text-secondary)); }
  .library-entry__head strong { flex: 1; min-width: 0; overflow: hidden; color: var(--text); font-size: 14px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .library-entry__meta { position: relative; overflow: hidden; color: var(--text-secondary); font-size: 12px; white-space: nowrap; text-overflow: ellipsis; }
  /* 统计卡主数字：时长拆成数值 + 单位，比一整行长文案更像数据卡 */
  .library-entry__stat { position: relative; display: flex; align-items: baseline; gap: 5px; min-width: 0; margin-top: 2px; }
  .library-entry__stat b { color: var(--text); font-size: 26px; font-weight: 500; line-height: 1.05; letter-spacing: -.02em; font-variant-numeric: tabular-nums; }
  .library-entry__stat small { overflow: hidden; color: var(--text-secondary); font-size: 12px; white-space: nowrap; text-overflow: ellipsis; }
  /* 文案成组贴顶，底部视觉（日推日期条 / 统计柱状图）压到底边，三张卡节奏一致 */
  .library-entry__days { display: flex; align-self: end; gap: 4px; height: 7px; }
  .library-entry__days i { flex: 1; border-radius: 999px; background: color-mix(in srgb, var(--bg-surface) 62%, transparent); }
  .library-entry__days i.on { background: var(--accent); }
  .library-entry__chart { display: flex; align-self: end; align-items: end; gap: 3px; height: 42px; }
  .library-entry__chart b { flex: 1; min-height: 5px; border-radius: 4px 4px 0 0; background: color-mix(in srgb, var(--accent) 20%, transparent); }
  .library-entry__chart b.peak { background: color-mix(in srgb, var(--accent) 76%, transparent); }
  .library-groups { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 12px; }
  .library-groups button { min-height: 28px; padding: 0 12px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text-secondary); font-size: 12px; cursor: pointer; }
  .library-groups button.active { border-color: transparent; background: var(--accent-bg); color: var(--accent); }
  .library-bili-hint { width: 100%; margin-top: 12px; padding: 10px 12px; border: 1px dashed var(--border); border-radius: var(--radius-md); background: transparent; color: var(--text-tertiary); font-size: 12px; text-align: left; cursor: pointer; }
  .library-bili-hint:hover { color: var(--text); }
  .library-recents { min-width: 0; display: grid; gap: 10px; }
  .library-recents__head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .library-recents__head h2 { margin: 0; font-size: 18px; line-height: 1.3; }
  .library-recents__head button { display: inline-flex; align-items: center; gap: 2px; min-height: 30px; padding: 0 2px; border: 0; background: transparent; color: var(--text-tertiary); font-size: 12px; cursor: pointer; }
  .library-recents__head button:hover { color: var(--text); }
  /* 最近播放：照搬移动端列表——圆角容器 + 40px 封面 + 标题/歌手两行，PC 表格列不再出现 */
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-surface) { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated); overflow: hidden; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table thead) { display: none; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table),
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table tbody) { display: block; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table tbody tr) { display: grid; grid-template-columns: 40px minmax(0, 1fr); grid-template-rows: 20px 16px; align-items: center; gap: 1px 10px; min-height: 58px; padding: 8px 10px 8px 8px; border-bottom: 1px solid color-mix(in srgb, var(--border) 70%, transparent); }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table tbody tr:hover) { background: var(--bg-hover); }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table tbody tr.active) { background: var(--accent-bg); }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table tbody tr:last-child) { border-bottom: 0; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table tbody td) { display: block; width: auto; height: auto; min-width: 0; padding: 0; font-size: 13px; line-height: 18px; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table :is(.col-num, .col-added, .col-album, .col-dur)) { display: none; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table .col-cover) { grid-column: 1; grid-row: 1 / 3; width: 40px; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table :is(.track-cover-img, .track-cover-placeholder)) { width: 40px; height: 40px; border-radius: var(--radius-sm); }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table .col-title) { grid-column: 2; grid-row: 1; overflow: hidden; font-size: 15px; font-weight: 500; line-height: 20px; text-overflow: ellipsis; white-space: nowrap; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table .col-artist) { grid-column: 2; grid-row: 2; display: flex; align-items: center; gap: 4px; overflow: hidden; color: var(--text-tertiary); white-space: nowrap; }
  :global(html:not(.mobile-runtime) .library-recents .playlist-track-table .track-empty-row) { display: block; }

  :global(html.mobile-runtime) .library-page { max-width: 560px; }
  :global(html.mobile-runtime) .library-topline { display: none; }
  :global(html.mobile-runtime) .library-unified { gap: 18px; }
  :global(html.mobile-runtime) .library-hero { grid-template-columns: minmax(0, 1fr); }
  /* 手机上正方向太占屏，压成横幅，封面继续铺满 */
  :global(html.mobile-runtime) .library-favorite { aspect-ratio: 2 / 1; }
  :global(html.mobile-runtime) .library-hero__entries { grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: auto; }
  :global(html.mobile-runtime) .library-entry { padding: 12px; }
  :global(html.mobile-runtime) .library-entry__head strong { font-size: 13px; }
  :global(html.mobile-runtime) .library-entry--cloud { grid-column: 1 / -1; align-content: center; gap: 4px; }
  @media (max-width: 1200px) and (min-width: 701px) {
    /* 桌面窄窗口（侧栏展开时内容区只有 ~500–650px）：正方形收窄，右侧入口继续纵向排 */
    .library-hero { grid-template-columns: clamp(180px, 44%, 320px) minmax(0, 1fr); gap: 12px; }
  }
  @media (max-width: 700px) {
    .library-hero { grid-template-columns: minmax(0, 1fr); }
    .library-favorite { aspect-ratio: 2 / 1; }
    .library-hero__entries { grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: auto; }
    .library-entry--cloud { grid-column: 1 / -1; }
  }
  /* 窄屏（手机）再收一档：标题缩小、日推/统计文字单行省略，避免卡片把控件挤出屏幕 */
  @media (max-width: 430px) {
    .library-hero { gap: 10px; }
    .library-favorite__info { padding: 12px; }
    .library-favorite__info strong { font-size: 18px; }
    .library-favorite__info small { font-size: 11px; }
    .library-entry { gap: 5px; padding: 10px 12px; }
    .library-entry--cloud { padding: 10px 12px; }
    .library-entry__head strong { font-size: 12.5px; }
    .library-entry__meta { font-size: 11px; }
    .library-entry__days { height: 16px; }
    .library-entry__chart { height: 24px; }
  }
  .library-management-portal { display: contents; }
</style>
