/**
 * Router — 导航路由 + 共享详情视图（歌单/专辑/歌手）。
 * 各独立页面（首页、探索、日推等）的数据由页面组件自加载。
 *
 * 使用: import { router } from './stores/router.svelte.ts'
 */
import type { SongId } from '../types/music.ts'
import { ncm } from '../api/client.ts'
import { player } from './player.svelte.ts'
import { discoveryPlaylists, type DiscoveryPlaylistKey } from '../app/discovery-playlists.ts'
import { loadDailyRecommendations, loadHeartMode, loadRoaming, PRIVATE_RADAR_ID } from '../services/discovery-recommendations.ts'
import { discoveryPlayback } from './discovery-playback.svelte.ts'
import { compactTrack, type CompactTrack, type CompactTrackInput } from '../player/queue.ts'
import { auth } from './auth.svelte.ts'
import { extractColor } from '../player/colors.ts'
import {
  loadAlbumDetail,
  loadArtistDetail,
  loadPlaylistDetail,
  loadPlaylistMore,
  playlistLoadCursor as getPlaylistLoadCursor,
  type PlaylistDetailRecord,
  type PlaylistDetailResult,
} from '../services/details.ts'
import { isMobileDevice } from '../utils/responsive.ts'
import { createLruCache } from '../utils/lru-cache.ts'
import { coverUrl, normalizeImageUrl, preloadCover } from '../utils/image.ts'
import { LIMITS } from '../utils/constants.ts'
import { bannerDestination } from '../app/banner-target.ts'
import { musicService } from '../music/service.ts'
import { biliTrack } from '../player/bilibili-track.ts'
import { biliCover, loadBiliFolderItems, type BiliFolder } from '../player/bilibili-library.ts'
import { openExternal } from '../utils/open-external.ts'
import { queueOrigin } from '../app/queue-origin.svelte.ts'
import { toast } from './toast.svelte.ts'

// 详情曲目兼容播放器队列输入，另带歌单内的附加字段
interface DetailTrack extends CompactTrackInput {
  id: SongId
  addTime?: number
  playlistIndex?: number
}

interface PlaylistDetail {
  id: SongId
  name: string
  coverImgUrl: string
  picUrl: string
  creator?: unknown
  subscribed?: boolean
  specialType?: unknown
  coverTiles?: string[]
  trackCount: number
  description: string
  tracks: DetailTrack[]
  trackIds?: Array<{ id: SongId; at?: number; addTime?: number; time?: number }>
  tracksPartial?: boolean
  trackLoadCursor?: number
  /** 数据来自 B 站收藏夹：同一个详情页，但收藏/分享等网易云操作要关掉 */
  biliFolder?: boolean
}

interface PlaylistPreviewInput {
  id?: SongId
  name?: string
  coverImgUrl?: string
  picUrl?: string
  cover?: string
  specialType?: unknown
  coverTiles?: string[]
  creator?: unknown
  trackCount?: number
  size?: number
  description?: string
  copywriter?: string
  updateFrequency?: string
}

interface ArtistInfo {
  id: SongId
  followed: boolean
  [key: string]: unknown
}

interface PlaylistResult {
  detail: PlaylistDetail | null
  heroColor: string
}

interface ArtistResult {
  artist: ArtistInfo | null
  songs: DetailTrack[]
  albums: unknown[]
}

interface PlaylistRequestEntry {
  promise: Promise<PlaylistResult>
  progressListeners: Set<(partial: PlaylistDetailResult) => void>
  refresh?: boolean
}

// 缓存按 key 前缀区分歌单/专辑与歌手，读取处按前缀收窄
type DetailCacheValue = PlaylistResult | ArtistResult

interface RouteEntry {
  view: string
  id: number | null
}

interface BannerTarget {
  targetId?: number
  targetType?: number
  url?: string
}

function pickErrorMessage(error: unknown, fallback: string): string {
  if (error && typeof error === 'object' && 'message' in error) {
    const message = (error as { message?: unknown }).message
    if (typeof message === 'string' && message) return message
  }
  return fallback
}

// 侧边栏可直达的顶层视图；不在这个集合里的（歌单/专辑/歌手/用户/喜欢/听歌报告/历史日推）算二级页
const TOP_LEVEL_VIEWS = new Set(['home', 'explore', 'search', 'library', 'recent', 'localMusic', 'messages', 'settings', 'about'])
const PLAYLIST_CACHE_TTL_MS = 10 * 60 * 1000, PLAYLIST_REVALIDATE_AFTER_MS = 90 * 1000, PLAYLIST_PREFETCH_CONCURRENCY = 2, PLAYLIST_PREFETCH_BURST = 4

// ── 导航状态 ──
let _activeView = $state('library')
let _previousView = $state('library')
let _selectedId = $state<number | null>(null)
let _routeStack = $state<RouteEntry[]>([])
let _routeTransition = $state('soft')
let _refreshKey = $state(Date.now())

// ── 共享详情视图（导航共享） ──
let _heroColor = $state('#141414')
let _playlistDetail = $state<PlaylistDetail | null>(null)
let _playlistDetailLoading = $state(false)
let _playlistLoadingMore = $state(false)
let _playlistDetailError = $state('')
// B 站收藏夹复用同一个歌单详情页：只换数据来源，视图/动画/返回全走同一条路
let _biliFolder = $state<{ folder: BiliFolder; page: number; hasMore: boolean } | null>(null)
function returnToPlaylist(): boolean { return queueOrigin.resolve({ playlist: id => void goPlaylist(id, false), bili: folder => void goBiliFolder(folder, false), recommendation: key => void goRecommendation(key, false) }) }

let _artistDetail = $state<ArtistInfo | null>(null)
let _artistSongs = $state<DetailTrack[]>([])
let _artistAlbums = $state<unknown[]>([])
let _artistLoading = $state(false)
let _artistError = $state('')

let recommendationOwner: unknown = null
let recommendationNext: ((id: SongId) => Promise<CompactTrack[]>) | null = null
const recommendationCache = new Map<DiscoveryPlaylistKey, { owner: unknown; at: number; seedId?: SongId; detail: PlaylistDetail; next: ((id: SongId) => Promise<CompactTrack[]>) | null }>()
type RecommendationResult = NonNullable<ReturnType<typeof recommendationCache.get>>
const recommendationRequests = new Map<DiscoveryPlaylistKey, { owner: unknown; seedId?: SongId; token: object; promise: Promise<RecommendationResult> }>()
let recommendationCacheOwner: unknown = null, _recommendationCovers = $state<Partial<Record<DiscoveryPlaylistKey, string>>>({})

let _detailRequestId = 0, _artistRequestId = 0
const artistFollowRequests = new Map<SongId, object>()
// 详情缓存覆盖一次常见的“浏览资料库 → 进歌单 → 返回 → 再进入”会话，命中先展示缓存再 SWR。
// 单条值可能是一整个翻到底的歌单 tracks（万人群集可达数 MB），所以限条数要小。
const detailCache = createLruCache<DetailCacheValue>({ maxEntries: 8, ttlMs: PLAYLIST_CACHE_TTL_MS })
const playlistRequests = new Map<number, PlaylistRequestEntry>()
const playlistPageRequests = new WeakMap<PlaylistDetail, Promise<PlaylistDetailResult>>()
let playlistFillRequestId = 0, activePlaylistFillId: number | null = null
const playlistPrefetchQueue: number[] = [], playlistPrefetchQueued = new Set<number>()
let playlistPrefetchActive = 0

// ── 工具 ──
function currentRoute(): RouteEntry { return { view: _activeView, id: _selectedId } }
function pushRoute(): void { _routeStack = [..._routeStack, currentRoute()] }
function invalidateDetailRequests(): void { _detailRequestId++; _artistRequestId++ }

/**
 * 同一歌单只保留一个进行中的详情请求。
 * 预取先发起、随后用户真正进入时，会把页面 progress listener 挂到同一条 Promise 上，
 * 因此请求去重不会牺牲渐进首屏。
 */
function requestPlaylistDetail(
  id: number,
  onProgress?: (partial: PlaylistDetailResult) => void,
  refresh = false,
): Promise<PlaylistResult> {
  const existing = playlistRequests.get(id)
  if (existing && (!refresh || existing.refresh)) {
    if (onProgress) existing.progressListeners.add(onProgress)
    return existing.promise
  }

  const progressListeners = new Set<(partial: PlaylistDetailResult) => void>()
  if (onProgress) progressListeners.add(onProgress)
  const notifyProgress = (partial: PlaylistDetailResult) => {
    for (const listener of progressListeners) {
      try { listener(partial) } catch { /* one stale view must not break shared prefetch */ }
    }
  }
  const entry = { progressListeners, refresh } as PlaylistRequestEntry
  const promise = (loadPlaylistDetail(extractColor, id, notifyProgress, refresh ? { refresh: true } : undefined) as unknown as Promise<PlaylistResult>)
    .finally(() => { if (playlistRequests.get(id) === entry) playlistRequests.delete(id) })
  entry.promise = promise; playlistRequests.set(id, entry)
  return promise
}
function refreshPlaylistInBackground(id: number, rid: number, refresh: boolean): void {
  void requestPlaylistDetail(id, undefined, refresh).then((fresh) => {
    if (fresh.detail) detailCache.set('playlist:' + id, fresh)
    if (rid !== _detailRequestId || _activeView !== 'playlist' || _selectedId !== id) return
    _playlistDetail = fresh.detail; _heroColor = fresh.heroColor
  }).catch(() => {})
}
function refreshCurrentLiked(): void {
  const detail = _playlistDetail
  if (_activeView !== 'playlist' || !detail || Number(detail.specialType) !== 5) return
  const id = Number(detail.id); if (id > 0) refreshPlaylistInBackground(id, _detailRequestId, true)
}
function removeQueuedPlaylistPrefetch(id: number): void {
  if (!playlistPrefetchQueued.delete(id)) return
  const index = playlistPrefetchQueue.indexOf(id)
  if (index >= 0) playlistPrefetchQueue.splice(index, 1)
}

function drainPlaylistPrefetchQueue(): void {
  while (playlistPrefetchActive < PLAYLIST_PREFETCH_CONCURRENCY && playlistPrefetchQueue.length) {
    const id = playlistPrefetchQueue.shift()!
    playlistPrefetchQueued.delete(id)
    const cacheKey = 'playlist:' + id
    if (detailCache.age(cacheKey) !== null || playlistRequests.has(id)) continue

    playlistPrefetchActive++
    void requestPlaylistDetail(id)
      .then((data) => { if (data.detail) detailCache.set(cacheKey, data) })
      .catch(() => {})
      .finally(() => {
        playlistPrefetchActive--
        drainPlaylistPrefetchQueue()
      })
  }
}

/**
 * 卡片 hover / focus / pointer-down 触发预热。
 * 后台最多并发两张歌单，避免鼠标扫过卡片时瞬间把首屏详情接口打满。
 */
function prefetchPlaylist(id: SongId | null | undefined): void {
  const numericId = Number(id)
  if (!Number.isFinite(numericId) || numericId <= 0) return
  const cacheKey = 'playlist:' + numericId
  if (detailCache.age(cacheKey) !== null || playlistRequests.has(numericId) || playlistPrefetchQueued.has(numericId)) return
  playlistPrefetchQueued.add(numericId)
  playlistPrefetchQueue.push(numericId)
  drainPlaylistPrefetchQueue()
}

/** 搜索/资料库等批量出现卡片时，只预热最靠前的一小批，避免“预加载”变成全量下载。 */
function prefetchPlaylists(ids: Array<SongId | null | undefined>, limit = PLAYLIST_PREFETCH_BURST): void {
  const unique = [...new Set(ids.map(Number).filter(id => Number.isFinite(id) && id > 0))]
  for (const id of unique.slice(0, Math.max(0, limit))) prefetchPlaylist(id)
}

/** 歌单被改名 / 改描述 / 删除后调用：丢掉详情缓存。
 *  不丢的话缓存窗口内再进详情页看到的还是旧名字。 */
function invalidatePlaylist(id: SongId): void {
  const numericId = Number(id)
  detailCache.clear('playlist:' + id)
  if (Number.isFinite(numericId)) removeQueuedPlaylistPrefetch(numericId)
  if (_playlistDetail && String(_playlistDetail.id) === String(id)) _playlistDetail = null
}

function setPlaylistSubscribed(id: SongId, subscribed: boolean): void {
  detailCache.clear('playlist:' + id)
  if (_activeView === 'playlist' && _playlistDetail && String(_playlistDetail.id) === String(id)) {
    _playlistDetail = { ..._playlistDetail, subscribed }
  }
  window.dispatchEvent(new CustomEvent(PLAYLIST_CHANGE, { detail: { id } }))
}

function createPlaylistPreview(p: PlaylistPreviewInput | null, id: number): PlaylistDetail | null {
  if (!p) return null
  return {
    id: p.id || id,
    name: p.name || '加载中',
    coverImgUrl: p.coverImgUrl || p.picUrl || p.cover || '',
    picUrl: p.picUrl || p.coverImgUrl || p.cover || '',
    specialType: p.specialType,
    coverTiles: p.coverTiles,
    creator: typeof p.creator === 'string' ? { nickname: p.creator } : p.creator,
    trackCount: p.trackCount || p.size || 0,
    description: p.description || p.copywriter || p.updateFrequency || '',
    tracks: [],
  }
}

// ══════════════════════════════════════════════════
// 页面导航
// ══════════════════════════════════════════════════

async function goPlaylist(id: number | null, shouldPushRoute = true, preview: PlaylistPreviewInput | null = null): Promise<void> {
  if (!id || id <= 0) return
  _biliFolder = null
  if (shouldPushRoute) pushRoute(); const rid = ++_detailRequestId; _routeTransition = shouldPushRoute ? 'forward' : 'back'; _previousView = _activeView
  _activeView = 'playlist'; _selectedId = id; _heroColor = '#141414'; _playlistDetail = createPlaylistPreview(preview, id)
  _playlistDetailError = ''; _playlistDetailLoading = true; _playlistLoadingMore = false

  // 用户真的点进来时，不能在后台预取队列里排队；直接加入/发起共享请求。
  removeQueuedPlaylistPrefetch(id)

  const cacheKey = 'playlist:' + id
  const cachedAge = detailCache.age(cacheKey)
  const cached = detailCache.get(cacheKey) as PlaylistResult | null
  const forceRefresh = Number(preview?.specialType) === 5 || Number(cached?.detail?.specialType) === 5
  if (cached) {
    _playlistDetail = cached.detail; _heroColor = cached.heroColor; _playlistDetailLoading = false
    // 喜欢的歌单每次进入都强制回源；其余歌单预热完成后短时间直接用，超时再 SWR。
    if (forceRefresh || (cachedAge !== null && cachedAge >= PLAYLIST_REVALIDATE_AFTER_MS)) {
      refreshPlaylistInBackground(id, rid, forceRefresh)
    }
    return
  }

  let shownProgress = false, data: PlaylistResult
  try {
    data = await requestPlaylistDetail(id, (partial: PlaylistDetailResult) => {
      if (rid !== _detailRequestId) return
      _playlistDetail = partial.detail as PlaylistDetail | null; _heroColor = partial.heroColor
      if (!shownProgress && partial.detail) {
        shownProgress = true
        _playlistDetailLoading = false
      }
    }, forceRefresh)
  } catch (e) {
    if (rid !== _detailRequestId) return
    data = { detail: shownProgress ? _playlistDetail : null, heroColor: _heroColor }; _playlistDetailError = pickErrorMessage(e, '加载失败')
  }
  if (rid !== _detailRequestId) return
  _playlistDetail = data.detail; _heroColor = data.heroColor; _playlistDetailLoading = false; _playlistLoadingMore = false
  if (data.detail) detailCache.set(cacheKey, data)
  if (data.detail && Number(data.detail.specialType) === 5 && !forceRefresh) refreshPlaylistInBackground(id, rid, true)
}

/**
 * B 站收藏夹进同一个歌单详情页：数据结构对齐 PlaylistDetail，列表/hero/返回动画都不用再写一套。
 */
async function goBiliFolder(folder: BiliFolder, shouldPushRoute = true): Promise<void> {
  if (!folder?.id) return
  if (shouldPushRoute) pushRoute()
  const rid = ++_detailRequestId
  _routeTransition = shouldPushRoute ? 'forward' : 'back'; _previousView = _activeView
  const cover = biliCover(folder.cover)
  _activeView = 'playlist'; _selectedId = folder.id; _heroColor = '#141414'
  _playlistDetail = { id: folder.id, name: folder.title, coverImgUrl: cover, picUrl: cover, creator: 'B 站收藏夹', trackCount: folder.count, description: '', tracks: [], biliFolder: true }
  _playlistDetailError = ''; _playlistDetailLoading = true; _playlistLoadingMore = false
  _biliFolder = { folder, page: 0, hasMore: true }
  if (cover) void extractColor(coverUrl(cover, 100)).then((color) => { if (rid === _detailRequestId && _activeView === 'playlist' && String(_selectedId) === String(folder.id)) _heroColor = color || '#141414' }).catch(() => {})
  await loadBiliPage(rid)
}
async function loadBiliPage(rid: number): Promise<void> {
  const state = _biliFolder
  const detail = _playlistDetail
  if (!state || !detail) return
  const next = state.page + 1
  const result = await loadBiliFolderItems(state.folder.id, next)
  if (rid !== _detailRequestId || _biliFolder !== state) return
  if (result.status !== 'ok') {
    _playlistDetailError = result.status === 'loggedOut' ? 'B 站登录已失效，请到设置里重新登录' : result.message
    _playlistDetailLoading = false; _playlistLoadingMore = false
    return
  }
  const tracks = result.value.items.map(item => biliTrack(item)).filter((track): track is DetailTrack => !!track)
  const folder = { ...state.folder, title: result.value.title ?? state.folder.title, count: result.value.count ?? state.folder.count }
  _playlistDetail = { ...detail, name: folder.title, description: result.value.intro ?? detail.description, trackCount: folder.count, tracks: [...detail.tracks, ...tracks] }
  _biliFolder = { ...state, folder, page: next, hasMore: result.value.hasMore }
  _playlistDetailLoading = false; _playlistLoadingMore = false
}

function clearRecommendationAccount(): void {
  const owner = auth.isLoggedIn && auth.cookieOk ? auth.user : null
  if (owner === recommendationCacheOwner) return
  recommendationCacheOwner = owner
  recommendationCache.clear()
  recommendationRequests.clear()
  _recommendationCovers = {}
}

function requestRecommendation(key: DiscoveryPlaylistKey): Promise<RecommendationResult> {
  clearRecommendationAccount()
  const owner = auth.user
  if (!owner || !auth.isLoggedIn || !auth.cookieOk) return Promise.reject(new Error('请登录后查看专属歌单'))
  const seedId = key === 'heart' ? player.id : undefined
  const cached = recommendationCache.get(key)
  if (cached?.owner === owner && Date.now() - cached.at < 5 * 60 * 1000
    && (key !== 'heart' || cached.seedId === seedId || discoveryPlayback.kind === 'heart')) return Promise.resolve(cached)
  const existing = recommendationRequests.get(key)
  if (existing?.owner === owner && existing.seedId === seedId) return existing.promise
  const entry = discoveryPlaylists.find(item => item.key === key)!
  const token = {}
  const isCurrentRequest = () => owner === auth.user && auth.isLoggedIn && auth.cookieOk && recommendationRequests.get(key)?.token === token
  function showCover(cover: string): void {
    if (!cover || !isCurrentRequest()) return
    if (_recommendationCovers[key] !== cover) {
      _recommendationCovers[key] = cover
      void preloadCover(cover, 360)
    }
    if (_activeView === 'recommendation' && _selectedId === entry.routeId && recommendationOwner === owner
      && _playlistDetailLoading && _playlistDetail && _playlistDetail.coverImgUrl !== cover) {
      _playlistDetail = { ..._playlistDetail, coverImgUrl: cover, picUrl: cover }
    }
  }
  const promise = (async (): Promise<RecommendationResult> => {
    let tracks: DetailTrack[]
    let next: RecommendationResult['next'] = null
    let cover = ''
    let detail: PlaylistDetail = { id: 'recommendation:' + key, name: entry.name, coverImgUrl: entry.coverImgUrl, picUrl: entry.coverImgUrl,
      creator: '为你推荐', trackCount: 0, description: entry.description, tracks: [] }
    if (key === 'daily') tracks = await loadDailyRecommendations(ncm)
    else if (key === 'heart') {
      const data = await loadHeartMode(ncm, owner.userId, seedId, showCover)
      tracks = data.tracks; next = data.next; cover = data.coverImgUrl
    } else if (key === 'roaming') {
      tracks = await loadRoaming(ncm); next = () => loadRoaming(ncm)
    } else {
      const data = await loadPlaylistDetail(extractColor, PRIVATE_RADAR_ID) as unknown as PlaylistResult
      if (!data.detail) throw new Error('私人雷达暂时不可用，请稍后重试')
      detail = { ...data.detail, name: entry.name, description: entry.description }
      tracks = detail.tracks
      cover = detail.coverImgUrl || detail.picUrl
    }
    const firstTrack = compactTrack(tracks[0])
    cover = normalizeImageUrl(cover || firstTrack?.al.picUrl || firstTrack?.picUrl)
    detail = { ...detail, tracks, trackCount: Math.max(detail.trackCount, tracks.length),
      coverImgUrl: cover || entry.coverImgUrl, picUrl: cover || entry.coverImgUrl }
    const result = { owner, at: Date.now(), seedId, detail, next }
    if (isCurrentRequest()) {
      recommendationCache.set(key, result)
      showCover(cover)
    }
    return result
  })().finally(() => { if (recommendationRequests.get(key)?.token === token) recommendationRequests.delete(key) })
  recommendationRequests.set(key, { owner, seedId, token, promise })
  return promise
}

function prefetchRecommendations(): void {
  clearRecommendationAccount()
  if (!auth.isLoggedIn || !auth.cookieOk) return
  for (const entry of discoveryPlaylists) void requestRecommendation(entry.key).catch(() => {})
}

async function goRecommendation(key: DiscoveryPlaylistKey, shouldPushRoute = true): Promise<void> {
  const entry = discoveryPlaylists.find(item => item.key === key)
  if (!entry || !auth.isLoggedIn || !auth.cookieOk) return
  if (shouldPushRoute) pushRoute()
  const rid = ++_detailRequestId
  const owner = auth.user
  clearRecommendationAccount()
  const cover = _recommendationCovers[key] || entry.coverImgUrl
  recommendationOwner = owner
  recommendationNext = null
  _routeTransition = shouldPushRoute ? 'forward' : 'back'
  _previousView = _activeView
  _activeView = 'recommendation'
  _selectedId = entry.routeId
  _heroColor = '#141414'
  _playlistDetailError = ''
  _playlistLoadingMore = false
  _playlistDetail = { id: 'recommendation:' + key, name: entry.name, coverImgUrl: cover, picUrl: cover,
    creator: '为你推荐', trackCount: 0, description: entry.description, tracks: [] }
  _playlistDetailLoading = true
  try {
    const data = await requestRecommendation(key)
    if (rid !== _detailRequestId || owner !== auth.user || !auth.isLoggedIn || !auth.cookieOk) return
    _playlistDetail = data.detail; recommendationNext = data.next
    syncRecommendationAccount()
  } catch (cause) {
    if (rid === _detailRequestId && owner === auth.user) _playlistDetailError = pickErrorMessage(cause, '加载歌单失败')
  } finally {
    if (rid === _detailRequestId) _playlistDetailLoading = false
  }
}

function syncRecommendationAccount(): void {
  clearRecommendationAccount()
  if (_activeView !== 'recommendation') return
  if (recommendationOwner === auth.user && auth.isLoggedIn && auth.cookieOk) {
    const entry = discoveryPlaylists.find(item => item.routeId === _selectedId)
    if (_playlistDetail && entry?.key === discoveryPlayback.kind) {
      const seen = new Set(_playlistDetail.tracks.map(track => String(track.id)))
      const fresh = player.queue.filter(track => !seen.has(String(track.id)))
      if (fresh.length) {
        _playlistDetail = { ..._playlistDetail, tracks: [..._playlistDetail.tracks, ...fresh], trackCount: _playlistDetail.tracks.length + fresh.length }
        recommendationCache.set(entry.key, { owner: recommendationOwner, at: Date.now(), detail: _playlistDetail, next: recommendationNext })
      }
    }
    return
  }
  _detailRequestId++
  _playlistDetail = null
  _playlistDetailLoading = false
  _playlistDetailError = '请登录后查看专属歌单'
  recommendationNext = null
  recommendationCache.clear()
}

function startRecommendationPlayback(key: DiscoveryPlaylistKey, tracks: DetailTrack[], index: number, next: ((id: SongId) => Promise<CompactTrack[]>) | null, shuffled = false): void {
  queueOrigin.rememberRecommendation(key); if (shuffled) { player.setMode('shuffle'); player.playQueue(tracks, index); return }
  if ((key === 'heart' || key === 'roaming') && next) discoveryPlayback.play(key, tracks, index, next)
  else player.playQueue(tracks, index)
}

function playRecommendation(tracks: DetailTrack[], index: number, shuffled = false): boolean {
  if (_activeView !== 'recommendation') return false
  if (recommendationOwner !== auth.user || !auth.isLoggedIn || !auth.cookieOk) return true
  const entry = discoveryPlaylists.find(item => item.routeId === _selectedId)
  if (!entry) return false
  startRecommendationPlayback(entry.key, tracks, index, recommendationNext, shuffled)
  return true
}

async function playDiscovery(key: DiscoveryPlaylistKey): Promise<boolean> {
  const entry = discoveryPlaylists.find(item => item.key === key)
  if (!entry) return false
  if (!auth.isLoggedIn || !auth.cookieOk) throw new Error('请登录后查看专属歌单')
  const data = await requestRecommendation(key)
  if (data.owner !== auth.user || !auth.isLoggedIn || !auth.cookieOk) return false
  const tracks = data.detail.tracks as DetailTrack[]
  if (!tracks.length) throw new Error('暂时没有可播放的歌曲')
  startRecommendationPlayback(key, tracks, 0, data.next)
  return true
}

async function goAlbum(id: number | null, shouldPushRoute = true): Promise<void> {
  if (!id || id <= 0) return; if (shouldPushRoute) pushRoute(); const rid = ++_detailRequestId
  _routeTransition = shouldPushRoute ? 'forward' : 'back'; _previousView = _activeView; _activeView = 'album'; _selectedId = id
  _heroColor = '#141414'; _playlistDetail = null; _playlistDetailError = ''; _playlistDetailLoading = true

  const cacheKey = 'album:' + id
  const cached = detailCache.get(cacheKey) as PlaylistResult | null
  if (cached) {
    _playlistDetail = cached.detail; _heroColor = cached.heroColor; _playlistDetailLoading = false
    return
  }

  let data: PlaylistResult
  try { data = await loadAlbumDetail(extractColor, id) as unknown as PlaylistResult } catch (e) {
    if (rid !== _detailRequestId) return
    data = { detail: null, heroColor: '#141414' }; _playlistDetailError = pickErrorMessage(e, '加载失败')
  }
  if (rid !== _detailRequestId) return
  _playlistDetail = data.detail; _heroColor = data.heroColor; _playlistDetailLoading = false
  if (data.detail) detailCache.set(cacheKey, data)
}

async function goArtist(id: number | null, shouldPushRoute = true): Promise<void> {
  if (!id || id <= 0) return; if (shouldPushRoute) pushRoute(); const rid = ++_artistRequestId
  _routeTransition = shouldPushRoute ? 'forward' : 'back'; _previousView = _activeView; _activeView = 'artist'; _selectedId = id
  _heroColor = '#141414'; _artistLoading = true; _artistError = ''; _artistDetail = null; _artistSongs = []; _artistAlbums = []

  const cacheKey = 'artist:' + id
  const cached = detailCache.get(cacheKey) as ArtistResult | null
  if (cached) {
    _artistDetail = cached.artist; _artistSongs = cached.songs; _artistAlbums = cached.albums; _artistLoading = false
    return
  }

  let data: ArtistResult
  try { data = await loadArtistDetail(id, partial => {
    if (rid !== _artistRequestId || _activeView !== 'artist' || _selectedId !== id) return
    if (partial.artist) _artistDetail = partial.artist as ArtistInfo
    if (partial.songs) _artistSongs = partial.songs as DetailTrack[]
    if (partial.albums) _artistAlbums = partial.albums
  }) as unknown as ArtistResult } catch (e) {
    if (rid !== _artistRequestId || _activeView !== 'artist' || _selectedId !== id) return
    data = { artist: null, songs: [], albums: [] }; _artistError = pickErrorMessage(e, '加载失败')
  }
  if (rid !== _artistRequestId || _activeView !== 'artist' || _selectedId !== id) return
  const displayedArtist = _artistDetail as ArtistInfo | null
  if (data.artist && displayedArtist?.id === id) data.artist = { ...data.artist, followed: displayedArtist.followed }
  _artistDetail = data.artist; _artistSongs = data.songs; _artistAlbums = data.albums; _artistLoading = false
  if (data.artist) detailCache.set(cacheKey, data)
}

/** 历史日推是二级页但没有共享详情数据（页面自己拉），所以只需要压栈 + 切视图。
 *  走 handleNav 的通用分支会清空 _routeStack，从资料库进去按返回就掉回首页了。 */
function goDailyHistory(): void {
  pushRoute()
  _routeTransition = 'forward'
  _previousView = _activeView
  _activeView = 'dailyHistory'
  _selectedId = null
  _heroColor = '#141414'
}

function handleBannerClick(banner: BannerTarget): void {
  const target = bannerDestination(banner)
  if (!target) { toast.info('该内容暂不支持打开'); return }
  if (target.kind === 'album') { goAlbum(target.id); return }
  if (target.kind === 'playlist') { goPlaylist(target.id); return }
  if (target.kind === 'song') {
    void musicService.getTracks([target.id]).then(tracks => {
      if (tracks[0]) player.playTrack(tracks[0], 0)
      else toast.info('未找到这首歌曲')
    }).catch(() => toast.error('歌曲加载失败'))
    return
  }
  void openExternal(target.url).catch(() => toast.error('无法打开活动链接'))
}

async function toggleArtistFollow(): Promise<void> {
  if (!_artistDetail?.id) return
  const artist = _artistDetail
  const songs = _artistSongs, albums = _artistAlbums
  const rid = _artistRequestId, token = {}
  artistFollowRequests.set(artist.id, token)
  const next = !artist.followed
  _artistDetail = { ...artist, followed: next }
  const target = _artistDetail
  let result = target
  try { await ncm.artistSub(artist.id, next) } catch { result = artist }
  if (artistFollowRequests.get(artist.id) !== token) return
  artistFollowRequests.delete(artist.id)
  if (rid === _artistRequestId && _activeView === 'artist' && _artistDetail?.id === artist.id && _artistDetail.followed === next) _artistDetail = { ..._artistDetail, followed: result.followed }
  const cached = detailCache.get('artist:' + artist.id) as ArtistResult | null
  detailCache.set('artist:' + artist.id, { artist: cached?.artist ? { ...cached.artist, followed: result.followed } : result, songs: cached?.songs ?? songs, albums: cached?.albums ?? albums })
}

// ── 详情视图播放 wrapper（共享数据） ──
function playlistLoadedCount(): number {
  return _playlistDetail?.tracks?.length || 0
}
function playlistCursor(): number {
  return _playlistDetail ? getPlaylistLoadCursor(_playlistDetail as unknown as PlaylistDetailRecord) : 0
}
function canLoadMorePlaylist(): boolean {
  if (_biliFolder) return _biliFolder.hasMore
  const trackIds = _playlistDetail?.trackIds
  return !!trackIds?.length && trackIds.length > playlistCursor()
}

/** 加载下一批歌单曲目（滚动触底 / 播放全部补齐共用） */
function requestPlaylistMore(detail: PlaylistDetail): Promise<PlaylistDetailResult> {
  const existing = playlistPageRequests.get(detail)
  if (existing) return existing
  const promise = loadPlaylistMore(detail as unknown as PlaylistDetailRecord)
    .finally(() => { playlistPageRequests.delete(detail) })
  playlistPageRequests.set(detail, promise)
  return promise
}

async function loadMorePlaylist(): Promise<void> {
  if (_playlistLoadingMore) return
  if (_biliFolder) {
    _playlistLoadingMore = true; _playlistDetailError = ''
    await loadBiliPage(_detailRequestId)
    return
  }
  if (!_playlistDetail || !canLoadMorePlaylist()) return
  const rid = _detailRequestId
  const detail = _playlistDetail
  const view = _activeView, selectedId = _selectedId
  const isCurrent = () => rid === _detailRequestId && _playlistDetail === detail && _activeView === view && _selectedId === selectedId
  if (playlistRequests.has(Number(detail.id))) return
  _playlistLoadingMore = true
  _playlistDetailError = ''
  try {
    await requestPlaylistMore(detail)
  } catch (e) {
    if (isCurrent()) _playlistDetailError = pickErrorMessage(e, '加载更多失败')
  } finally {
    if (isCurrent()) {
      detailCache.set('playlist:' + detail.id, { detail, heroColor: _heroColor })
      _playlistLoadingMore = false
    }
  }
}

function playTrack(id: SongId, visibleTracks?: DetailTrack[] | null): void {
  queueOrigin.rememberCurrent(_activeView, _selectedId, _biliFolder); const tracks = visibleTracks?.length ? visibleTracks : _playlistDetail?.tracks || []
  const i = tracks.findIndex(x => x.id === id); if (i >= 0 && playRecommendation(tracks, i)) return; if (i >= 0) player.playQueue(tracks, i); else player.playTrack(tracks.find(x => x.id === id) || { id }, 0)
}
function playAll(visibleTracks?: DetailTrack[] | null, shuffled = false): void {
  const t = visibleTracks ?? (_playlistDetail?.tracks || [])
  if (!t.length) return; queueOrigin.rememberCurrent(_activeView, _selectedId, _biliFolder)
  const fillId = ++playlistFillRequestId
  activePlaylistFillId = null
  if (_activeView === 'recommendation' && !canLoadMorePlaylist() && playRecommendation(t, 0, shuffled)) return
  const fillRemaining = !_biliFolder && canLoadMorePlaylist() && (!visibleTracks || visibleTracks.length >= playlistLoadedCount())
  const rid = _detailRequestId
  const view = _activeView, selectedId = _selectedId
  let detail = _playlistDetail
  if (shuffled) player.setMode('shuffle')
  player.playQueue(t, 0)
  if (!fillRemaining || !detail || player.queue.length >= LIMITS.MAX_QUEUE) return
  activePlaylistFillId = fillId
  const playbackRevision = player.playbackRevision
  let queueRevision = player.queueRevision
  const isCurrentRoute = () => rid === _detailRequestId && _activeView === view && _selectedId === selectedId
  const isCurrentPlayback = () => fillId === playlistFillRequestId && playbackRevision === player.playbackRevision && queueRevision === player.queueRevision
  const isCurrent = () => isCurrentRoute() && isCurrentPlayback() && _playlistDetail === detail
  const appendLoaded = () => {
    if (!isCurrent() || !detail) return
    const seen = new Set(player.queue.map(track => String(track.id)))
    const fresh = detail.tracks.filter(track => !seen.has(String(track.id))).slice(0, LIMITS.MAX_QUEUE - player.queue.length)
    if (fresh.length) {
      player.appendQueue(fresh)
      queueRevision = player.queueRevision
    }
  }

  void (async () => {
    _playlistLoadingMore = true
    _playlistDetailError = ''
    try {
      const pending = playlistRequests.get(Number(detail.id))?.promise
      if (pending) {
        await pending
        if (!isCurrentRoute() || !isCurrentPlayback() || _playlistDetail?.id !== detail.id) return
        detail = _playlistDetail
      }
      if (!isCurrent()) return
      appendLoaded()
      let guard = 0
      while (isCurrent() && player.queue.length < LIMITS.MAX_QUEUE && getPlaylistLoadCursor(detail as unknown as PlaylistDetailRecord) < (detail.trackIds?.length || 0) && guard++ < 64) {
        const before = getPlaylistLoadCursor(detail as unknown as PlaylistDetailRecord)
        _playlistLoadingMore = true
        await requestPlaylistMore(detail)
        if (!isCurrent()) return
        appendLoaded()
        if (getPlaylistLoadCursor(detail as unknown as PlaylistDetailRecord) <= before) break // 请求游标没推进，避免死循环
      }
    } catch (e) {
      if (isCurrent()) _playlistDetailError = pickErrorMessage(e, '加载歌单失败')
    } finally {
      if (isCurrentRoute() && _playlistDetail === detail && (activePlaylistFillId === fillId || activePlaylistFillId === null)) {
        if (activePlaylistFillId === fillId) activePlaylistFillId = null
        detailCache.set('playlist:' + detail.id, { detail, heroColor: _heroColor })
        _playlistLoadingMore = false
      }
    }
  })()
}
function playArtistTrack(t: DetailTrack | null | undefined): void { if (!t) return; const i = _artistSongs.findIndex(x => x.id === t.id); if (i >= 0) player.playQueue(_artistSongs, i); else player.playTrack(t, 0) }
function playArtistAll(): void { if (_artistSongs.length) player.playQueue(_artistSongs, 0) }
function playExploreSong(t: DetailTrack | null | undefined): void { if (t) player.playTrack(t, 0) }

function handleNav(view: string, extra?: number | null, preserveSource = false): void {
  invalidateDetailRequests()
  if (view === 'home' || view === 'profile') view = 'library'
  if (view === 'playlist' && extra) { goPlaylist(extra); return }
  if (view === 'album' && extra) { goAlbum(extra); return }
  if (view === 'artist' && extra) { goArtist(extra); return }
  if (view === 'dailyHistory') { goDailyHistory(); return }
  if (view.startsWith('settings-')) preserveSource = true
  if (preserveSource && view !== _activeView) pushRoute()
  else if (!preserveSource) _routeStack = []
  _routeTransition = preserveSource ? 'forward' : 'soft'; _previousView = _activeView; _activeView = view; _selectedId = null
  _heroColor = '#141414'; _playlistDetail = null; _artistDetail = null; _artistSongs = []; _artistAlbums = []
  _playlistDetailError = ''; _playlistDetailLoading = false; _artistError = ''; _artistLoading = false
  _biliFolder = null
}

/**
 * 整页失败时重新进入当前详情：复用同一个 go* 入口与缓存策略，
 * 不压栈（不产生新的路由历史），也不改动其它页面的加载状态。
 */
function retryDetail(): void {
  if (_selectedId === null) return
  if (_activeView === 'recommendation') {
    const entry = discoveryPlaylists.find(item => item.routeId === _selectedId)
    if (entry) { void goRecommendation(entry.key, false); return }
  }
  if (_activeView === 'album') { void goAlbum(_selectedId, false); return }
  if (_activeView === 'artist') { void goArtist(_selectedId, false); return }
  if (_activeView === 'playlist') {
    if (_biliFolder) { void goBiliFolder(_biliFolder.folder, false); return }
    void goPlaylist(_selectedId, false); return
  }
}

/** 设置子页统一回到分类首页：清掉中间的分类历史，不产生重复栈帧。 */
function goSettingsHome(): void {
  if (_activeView === 'settings') return
  while (_activeView.startsWith('settings-') && _routeStack.length) goBack()
  if (_activeView !== 'settings') {
    handleNav('settings')
    _routeTransition = 'back'
  }
}

function goBack(): void {
  invalidateDetailRequests(); const prev = _routeStack[_routeStack.length - 1]; _routeStack = _routeStack.slice(0, -1)
  if (!prev) { handleNav(isMobileDevice() ? 'explore' : 'home'); return }
  if (prev.view === 'recommendation') {
    const entry = discoveryPlaylists.find(item => item.routeId === prev.id)
    if (entry) { goRecommendation(entry.key, false); return }
  }
  if (prev.view === 'playlist') {
    if (_biliFolder && _biliFolder.folder.id === prev.id) { void goBiliFolder(_biliFolder.folder, false); return }
    goPlaylist(prev.id, false); return
  }
  if (prev.view === 'album') { goAlbum(prev.id, false); return }
  if (prev.view === 'artist') { goArtist(prev.id, false); return }
  const bv = !prev.view || prev.view === 'home' || prev.view === 'profile' ? 'library' : prev.view; _routeTransition = 'back'; _previousView = _activeView; _activeView = bv
  _selectedId = null; _heroColor = '#141414'; _playlistDetail = null; _artistDetail = null; _artistSongs = []; _artistAlbums = []
}

// ══════════════════════════════════════════════════
/** 歌单元数据变更广播。歌单对象在侧边栏、PC/移动端列表、歌单选择面板里各存了一份，
 *  不广播就会出现「改完名别处还是旧的」 */
export const PLAYLIST_CHANGE = 'playlist-change'
export function notifyPlaylistChange(id: SongId): void {
  invalidatePlaylist(id)
  window.dispatchEvent(new CustomEvent(PLAYLIST_CHANGE, { detail: { id } }))
}

export const router = {
  get activeView() { return _activeView }, set activeView(v: string) { _activeView = v },
  get previousView() { return _previousView }, get selectedId() { return _selectedId },
  get isSecondaryView() { return !TOP_LEVEL_VIEWS.has(_activeView) },
  get routeStack() { return _routeStack }, get routeTransition() { return _routeTransition }, get canReturnToPlaylist() { return queueOrigin.canReturn },
  get refreshKey() { return _refreshKey },
  get recommendationCovers() { return _recommendationCovers },

  // 共享详情
  get heroColor() { return _heroColor },
  get playlistDetail() { return _playlistDetail }, get playlistDetailLoading() { return _playlistDetailLoading },
  get playlistLoadingMore() { return _playlistLoadingMore }, get playlistDetailError() { return _playlistDetailError },
  get playlistHasMore() { return canLoadMorePlaylist() },
  get artistDetail() { return _artistDetail }, get artistSongs() { return _artistSongs },
  get artistAlbums() { return _artistAlbums }, get artistLoading() { return _artistLoading }, get artistError() { return _artistError },

  // 导航
  handleNav, goBack, retryDetail, goSettingsHome, goRecommendation, playDiscovery, syncRecommendationAccount, prefetchRecommendations, goPlaylist, goBiliFolder, goAlbum, goArtist, handleBannerClick, prefetchPlaylist, prefetchPlaylists, invalidatePlaylist, setPlaylistSubscribed, returnToPlaylist, refreshCurrentLiked,

  // 详情播放 wrapper
  playAll, playTrack, playArtistAll, playArtistTrack, playExploreSong, toggleArtistFollow,
  loadMorePlaylist,
}
