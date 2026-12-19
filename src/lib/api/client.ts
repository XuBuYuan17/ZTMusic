import { clearApiCache, getApiCacheStats } from './cache-policy.ts'
import { apiSession, DEFAULT_API_BASE } from './session.ts'
import { fetchWithTimeout, request } from './transport.ts'
import type { ApiRequestOptions, RequestParams } from '../types/api.ts'
import type { SongId } from '../types/music.ts'

export { DEFAULT_API_BASE, fetchWithTimeout }

export const ncm = {
  setBase(url: string) { apiSession.setBase(url) },
  getBase() { return apiSession.getBase() },
  setCookie(c: string) { apiSession.setCookie(c) },
  clearCookie() { apiSession.clearCookie() },
  clearCache() { return clearApiCache() },
  getCacheStats() { return getApiCacheStats() },
  searchSongs(keywords: string, limit = 30, offset = 0) {
    return request('/search', { keywords, limit, offset, type: 1 })
  },
  searchArtists(keywords: string, limit = 20, offset = 0) {
    return request('/search', { keywords, limit, offset, type: 100 })
  },
  searchPlaylists(keywords: string, limit = 20, offset = 0) {
    return request('/search', { keywords, limit, offset, type: 1000 })
  },
  cloudsearch(keywords: string, limit = 30, offset = 0) {
    return request('/cloudsearch', { keywords, limit, offset })
  },
  /** 网易云云盘（自己的上传）；返回 data 列表，条目里可能带 simpleSong，也可能只有 songName/artist */
  userCloud(limit = 200, offset = 0, signal?: AbortSignal) {
    return request('/user/cloud', { limit, offset, timestamp: Date.now() }, 'GET', null, { signal })
  },
  searchHot() {
    return request('/search/hot')
  },

  songUrl(id: SongId, level = 'lossless', unblock = false, signal?: AbortSignal) {
    return request('/song/url/v1', { id, level, unblock: unblock ? 'true' : 'false' }, 'GET', null, { signal })
  },
  /** 老版 /song/url — 用 br 码率，作 fallback 兜底 */
  songUrlOld(id: SongId, br = 320000, signal?: AbortSignal) {
    return request('/song/url', { id, br }, 'GET', null, { signal })
  },
  /** 直接获取灰色歌曲链接（UnblockNeteaseMusic） */
  songUrlMatch(id: SongId, signal?: AbortSignal) {
    return request('/song/url/match', { id }, 'GET', null, { signal })
  },
  vipInfo() {
    return request('/vip/info')
  },
  vipInfoV2() {
    return request('/vip/info/v2')
  },
  lyric(id: SongId) {
    return request('/lyric', { id })
  },
  lyricNew(id: SongId) {
    return request('/lyric/new', { id })
  },
  songDetail(id: SongId | SongId[]) {
    const ids = Array.isArray(id) ? id.join(',') : id
    return request('/song/detail', { ids })
  },

  playlistDetail(id: SongId, { refresh = false }: { refresh?: boolean } = {}) {
    return request('/playlist/detail', { id }, 'GET', null, refresh ? { refresh: true } : undefined)
  },
  playlistTracks(id: SongId, limit = 100, offset = 0, options: ApiRequestOptions = {}) {
    return request('/playlist/track/all', { id, limit, offset }, 'GET', null, options)
  },
  playlistAddTrack(id: SongId, tracks: SongId | SongId[]) {
    const trackIds = Array.isArray(tracks) ? tracks.join(',') : tracks
    return request('/playlist/tracks', { op: 'add', pid: id, tracks: trackIds, timestamp: Date.now() })
  },
  playlistRemoveTrack(id: SongId, tracks: SongId | SongId[]) {
    const trackIds = Array.isArray(tracks) ? tracks.join(',') : tracks
    return request('/playlist/tracks', { op: 'del', pid: id, tracks: trackIds, timestamp: Date.now() })
  },
  playlistCreate(name: string, privacy = false) {
    // privacy='10' 是隐私歌单。不传就是公开——这是服务端的默认值，漏了会静默建出公开歌单
    return request('/playlist/create', { name, timestamp: Date.now(), ...(privacy ? { privacy: '10' } : {}) }, 'GET', null, { cache: false, refresh: true, allowErrorBody: true })
  },
  // 改名与改描述用各自的端点，不用 /playlist/update：后者要求 name/desc/tags 三个全传，
  // 只改一项时得先取回另两项回填，多一次请求且容易把没动过的字段清空
  playlistRename(id: SongId, name: string) {
    return request('/playlist/name/update', { id, name, timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true, allowErrorBody: true })
  },
  playlistUpdateDesc(id: SongId, desc: string) {
    return request('/playlist/desc/update', { id, desc, timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true, allowErrorBody: true })
  },
  playlistDelete(id: SongId) {
    return request('/playlist/delete', { id, timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true, allowErrorBody: true })
  },
  playlistSubscribe(id: SongId, subscribe = true) {
    return request('/playlist/subscribe', { id, t: subscribe ? 1 : 2, timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true, allowErrorBody: true })
  },
  userPlaylist(uid: SongId, options: ApiRequestOptions & { limit?: number; offset?: number } = {}) {
    const { limit, offset, ...requestOptions } = options
    return request('/user/playlist', { uid, limit, offset }, 'GET', null, requestOptions)
  },
  userDetail(uid: SongId, { refresh = false }: { refresh?: boolean } = {}) {
    const params = refresh ? { uid, timestamp: Date.now() } : { uid }
    return request('/user/detail', params, 'GET', null, { cache: !refresh })
  },
  userLevel() {
    return request('/user/level')
  },
  userAccount() {
    // timestamp 放 params（进 URL）：文档说 POST 时 URL 带时间戳才不会命中服务端 2 分钟缓存。
    // body 传 {} 而非 null——浏览器路径只在有 body 时才把 cookie 放进表单。
    return request('/user/account', { timestamp: Date.now() }, 'POST', {})
  },
  userRecord(uid: SongId, type = 1) {
    return request('/user/record', { uid, type })
  },
  userRecordWeek(uid: SongId) {
    return request('/user/record', { uid, type: 1 })
  },
  recentPlayedSongs(limit = 100) {
    return request('/record/recent/song', { limit, timestamp: Date.now() }, 'GET', null, { cache: false })
  },
  userSubcount() {
    return request('/user/subcount')
  },
  userFollows(uid: SongId, limit = 30, offset = 0) {
    return request('/user/follows', { uid, limit, offset })
  },
  userFolloweds(uid: SongId, limit = 30, offset = 0) {
    return request('/user/followeds', { uid, limit, offset })
  },
  userFollow(id: SongId, follow = true) {
    return request('/follow', { id, t: follow ? 1 : 0, timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true, allowErrorBody: true })
  },

  personalized(limit = 10) {
    return request('/personalized', { limit })
  },
  recommendResource() {
    return request('/recommend/resource')
  },
  banner() {
    return request('/banner')
  },
  recommendSongs(limit = 10, options: ApiRequestOptions = {}) {
    return request('/recommend/songs', { limit }, 'GET', null, options)
  },
  personalFm() {
    return request('/personal_fm', { timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true })
  },
  intelligenceList(id: SongId, pid: SongId, sid: SongId = id) {
    return request('/playmode/intelligence/list', { id, pid, sid, count: 20, timestamp: Date.now() }, 'GET', null, { cache: false, refresh: true })
  },
  personalizedNewSong(limit = 12) {
    return request('/personalized/newsong', { limit })
  },
  homepageBlockPage(refresh = false, cursor?: string | number) {
    return request('/homepage/block/page', { refresh, cursor })
  },
  historyRecommendSongs() {
    return request('/history/recommend/songs')
  },
  historyRecommendSongsDetail(date?: string | number) {
    return request('/history/recommend/songs/detail', { date })
  },
  simiSong(id: SongId) {
    return request('/simi/song', { id })
  },
  simiPlaylist(id: SongId) {
    return request('/simi/playlist', { id })
  },
  commentMusic(id: SongId, limit = 20, offset = 0, before?: string | number) {
    return request('/comment/music', { id, limit, offset, before })
  },
  /** 发表评论（type: 0 歌曲 / 2 歌单 / 3 专辑）。删除与回复本批没做 */
  commentAdd(id: SongId, content: string, type = 0) {
    return request('/comment', { timestamp: Date.now() }, 'POST', { t: 1, type, id, content })
  },
  topAlbum(area = 'ALL', limit = 20, offset = 0, type = 'new', year?: string | number, month?: string | number) {
    return request('/top/album', { area, limit, offset, type, year, month })
  },
  albumNewest() {
    return request('/album/newest')
  },
  albumNew(area = 'ALL', limit = 20, offset = 0) {
    return request('/album/new', { area, limit, offset })
  },

  artistDetail(id: SongId) {
    return request('/artist/detail', { id })
  },
  artistSongs(id: SongId, limit = 50, offset = 0) {
    return request('/artist/songs', { id, limit, offset })
  },
  artistAlbums(id: SongId, limit = 50, offset = 0) {
    return request('/artist/album', { id, limit, offset })
  },
  artistSub(id: SongId, subscribe = true) {
    return request('/artist/sub', { id, t: subscribe ? 1 : 0 })
  },
  album(id: SongId) {
    return request('/album', { id })
  },

  toplist() {
    return request('/toplist')
  },
  toplistDetail(id: SongId, limit = 50) {
    return request('/top/list', { id, limit })
  },

  topPlaylist(cat = '全部', limit = 20, offset = 0) {
    return request('/top/playlist', { cat, limit, offset })
  },
  topSongs(type = 0) {
    return request('/top/song', { type })
  },

  loginQrKey() {
    return request('/login/qr/key', { timestamp: Date.now(), noCookie: true }, 'GET', null, { randomCNIP: false, noCookie: true, saveCookie: false, browserCredentials: 'omit' })
  },
  loginQrCreate(key: string, qrimg = true) {
    // 不传 platform=web，避免后端基于空 cookie 生成无效 chainId 污染 qrurl
    return request('/login/qr/create', { key, qrimg, timestamp: Date.now(), noCookie: true }, 'GET', null, { randomCNIP: false, noCookie: true, saveCookie: false, browserCredentials: 'omit' })
  },
  loginQrCheck(key: string) {
    return request('/login/qr/check', { key, timestamp: Date.now(), noCookie: true }, 'GET', null, { noCookie: true, allowErrorBody: true, randomCNIP: false, saveCookie: false, browserCredentials: 'omit' })
  },
  loginCellphone(phone: string, password: string) {
    return request('/login/cellphone', {}, 'POST', { phone, password }, { randomCNIP: false })
  },
  loginEmail(email: string, password: string) {
    return request('/login', {}, 'POST', { email, password }, { randomCNIP: false })
  },
  logout() {
    // body 不能为 null：浏览器路径只在有 body 时才把 cookie 放进表单，传 null 会导致
    // dev 环境登出请求根本没带 cookie。timestamp 同样放 params（见 userAccount）。
    return request('/logout', { timestamp: Date.now() }, 'POST', {}, { randomCNIP: false })
  },
  loginStatus(cookie?: string) {
    return request('/login/status', { timestamp: Date.now(), ua: 'pc' }, 'POST', cookie ? { cookie } : {}, { randomCNIP: false })
  },

  verifyPairedCookie(cookie: string, signal?: AbortSignal) {
    return request('/login/status', { timestamp: Date.now(), ua: 'pc' }, 'POST', { cookie }, {
      signal, noCookie: true, saveCookie: false, browserCredentials: 'omit', randomCNIP: false, cache: false,
    })
  },

  like(id: SongId, like = true, uid?: SongId) {
    const timestamp = Date.now()
    if (uid) return request('/song/like', { id, uid, like, timestamp })
    return request('/like', { id, like, timestamp })
  },
  likelist(uid: SongId) {
    return request('/likelist', { uid })
  },
  songLikeCheck(ids: SongId | SongId[]) {
    const list = Array.isArray(ids) ? ids : [ids]
    return request('/song/like/check', { ids: JSON.stringify(list), timestamp: Date.now() }, 'GET', null, { cache: false })
  },
  /** v1 允许上报没有歌单或专辑来源的有效播放。 */
  async scrobble(id: SongId, time: number, extra: { total?: number; name?: string; artist?: string; level?: string } = {}): Promise<void> {
    const body: RequestParams = { id, time: Math.round(time) }
    for (const [key, value] of Object.entries(extra)) {
      if (value !== undefined) body[key] = value
    }
    const result = await request('/scrobble/v1', { timestamp: Date.now() }, 'POST', body, { randomCNIP: false, saveCookie: false }) as { code?: unknown; data?: unknown } | null
    if (Number(result?.code) !== 200 || typeof result?.data !== 'string') throw new Error('网易云未确认听歌记录上报')
  },

  // ===== 私信 & 通知 =====
  /** 获取私信列表 */
  msgPrivate(limit = 30, offset = 0) {
    return request('/msg/private', { limit, offset }, 'GET', null, { allowErrorBody: true })
  },
  /** 获取最近联系人 */
  msgRecentContact() {
    return request('/msg/recentcontact', {}, 'GET', null, { allowErrorBody: true })
  },
  /** 获取私信详情 */
  msgPrivateHistory(uid: SongId, limit = 30, before?: string | number) {
    return request('/msg/private/history', { uid, limit, before })
  },
  /** 发送文字私信 */
  sendText(userIds: SongId | SongId[], msg?: string) {
    return request('/send/text', { timestamp: Date.now() }, 'POST', { user_ids: Array.isArray(userIds) ? userIds.join(',') : userIds, msg })
  },
  /** 发送歌曲私信 */
  sendSong(userIds: SongId | SongId[], id: SongId, msg?: string) {
    return request('/send/song', { timestamp: Date.now() }, 'POST', { user_ids: Array.isArray(userIds) ? userIds.join(',') : userIds, id, msg })
  },
  /** 发送专辑私信 */
  sendAlbum(userIds: SongId | SongId[], id: SongId, msg?: string) {
    return request('/send/album', { timestamp: Date.now() }, 'POST', { user_ids: Array.isArray(userIds) ? userIds.join(',') : userIds, id, msg })
  },
  /** 发送歌单私信 */
  sendPlaylist(userIds: SongId | SongId[], playlist: SongId, msg?: string) {
    return request('/send/playlist', { timestamp: Date.now() }, 'POST', { user_ids: Array.isArray(userIds) ? userIds.join(',') : userIds, playlist, msg })
  },
  /** 获取评论通知 */
  msgComments(uid: SongId, limit = 30, before?: string | number) {
    return request('/msg/comments', { uid, limit, before })
  },
  /** 获取@我通知 */
  msgForwards(limit = 30, offset = 0) {
    return request('/msg/forwards', { limit, offset }, 'GET', null, { allowErrorBody: true })
  },
  /** 获取系统通知 */
  msgNotices(limit = 30, lasttime = -1) {
    return request('/msg/notices', { limit, lasttime }, 'GET', null, { allowErrorBody: true })
  },
}
