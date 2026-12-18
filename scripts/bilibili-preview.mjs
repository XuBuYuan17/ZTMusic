import { randomBytes } from 'node:crypto'
import { execFile } from 'node:child_process'
import { createReadStream, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { Readable } from 'node:stream'
import { pipeline } from 'node:stream/promises'
import { createServer } from 'node:http'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { promisify } from 'node:util'

const prefix = '/__bili_preview'
// 登录态落盘，避免每次重启预览服务都要重新扫码；.local/ 已在 .gitignore 里
const sessionFile = fileURLToPath(new URL('../.local/bilibili-session.json', import.meta.url))
const audioDir = fileURLToPath(new URL('../.local/bili-audio/', import.meta.url))
const run = promisify(execFile)

/**
 * B 站只给 AAC，而 VS Code / Playwright 自带的 Chromium 编译时裁掉了 AAC 解码，
 * 所以在网页预览里统一转成 MP3（浏览器都有）再喂给 audio 元素。
 * 真实浏览器走 Tauri 客户端时不受影响。
 * ponytail: 整首转码后落盘再提供 Range，代价是首次点播多等 1~3 秒。
 * 升级路径：用分流器边转边发，但那要处理 seek，收益不大。
 */
async function mp3For(bvid, cid, source) {
  const file = join(audioDir, `${bvid}-${cid}.mp3`)
  if (existsSync(file) && statSync(file).size > 0) return file
  mkdirSync(audioDir, { recursive: true })
  await run('ffmpeg', ['-v', 'error', '-y', '-user_agent', 'Mozilla/5.0', '-headers', 'Referer: https://www.bilibili.com/\r\n', '-i', source, '-vn', '-c:a', 'libmp3lame', '-b:a', '192k', file], { timeout: 120000 })
  // 只留最近 30 个，别把 .local 撑爆
  const files = readdirSync(audioDir).map(name => ({ name, at: statSync(join(audioDir, name)).mtimeMs })).sort((a, b) => b.at - a.at)
  for (const old of files.slice(30)) rmSync(join(audioDir, old.name), { force: true })
  return file
}

function serveFile(req, res, file) {
  const size = statSync(file).size
  const match = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || '')
  res.setHeader('Content-Type', 'audio/mpeg')
  res.setHeader('Accept-Ranges', 'bytes')
  res.setHeader('Cache-Control', 'no-store')
  if (!match) { res.setHeader('Content-Length', String(size)); return createReadStream(file).pipe(res) }
  const start = match[1] ? Number(match[1]) : 0
  const end = match[2] ? Math.min(Number(match[2]), size - 1) : size - 1
  if (start >= size || start > end) { res.statusCode = 416; res.setHeader('Content-Range', `bytes */${size}`); return res.end() }
  res.statusCode = 206
  res.setHeader('Content-Range', `bytes ${start}-${end}/${size}`)
  res.setHeader('Content-Length', String(end - start + 1))
  createReadStream(file, { start, end }).pipe(res)
}

function readSession() {
  try {
    const value = JSON.parse(readFileSync(sessionFile, 'utf8'))
    const ok = typeof value?.cookie === 'string' && value.cookie.split(';').some(part => part.trim().startsWith('SESSDATA='))
      && Number.isSafeInteger(value?.mid) && value.mid > 0 && typeof value?.name === 'string' && value.name
    return ok ? { cookie: value.cookie, mid: value.mid, name: value.name } : null
  } catch { return null }
}

function writeSession(value) {
  try {
    if (!value) { rmSync(sessionFile, { force: true }); return }
    mkdirSync(new URL('../.local/', import.meta.url), { recursive: true })
    writeFileSync(sessionFile, JSON.stringify(value), { mode: 0o600 })
  } catch (error) { console.warn('[bili] 登录态保存失败', error instanceof Error ? error.message : error) }
}

/** B 站写接口的 csrf 就是登录 cookie 里的 bili_jct */
export function csrfOf(cookie) {
  const match = /(?:^|;\s*)bili_jct=([0-9a-zA-Z]{1,64})(?:;|$)/.exec(cookie || '')
  return match ? match[1] : ''
}

/** 收藏夹 id 列表：去重、只留正整数，并限制单次操作量 */
export function folderIds(value) {
  const list = Array.isArray(value) ? value : value == null ? [] : [value]
  const ids = [...new Set(list.map(Number).filter(id => Number.isSafeInteger(id) && id > 0))]
  if (ids.length > 20) throw new Error('收藏夹数量过多')
  return ids
}

/** 只接受 B 站音频 CDN 的直链 */
function biliAudioUrl(value) {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' && !url.username && !url.password
      && (!url.port || (url.port === '4483' && url.hostname.endsWith('.mcdn.bilivideo.cn')))
      && /(^|\.)(bilivideo\.com|bilivideo\.cn)$/.test(url.hostname) ? url : null
  } catch { return null }
}

/**
 * CDN 会 302 到 akamai / mcdn 等别的域名和端口，所以重定向后只挡内网，不再要求 B 站域名。
 * ponytail: 不解析 DNS，只拒 IP 字面量与 localhost；够挡住直连内网，挡不住 DNS rebinding。
 * 升级路径：解析后再按地址段判定。
 */
function isPublicAudioUrl(value) {
  try {
    const url = new URL(value)
    const host = url.hostname
    return url.protocol === 'https:' && !url.username && !url.password
      && host && host !== 'localhost' && !host.endsWith('.localhost') && !host.endsWith('.local')
      && !host.includes(':') && !/^\d+\.\d+\.\d+\.\d+$/.test(host)
  } catch { return false }
}

/** 字幕地址只放行 B 站自家 CDN，`//` 开头要补协议 */
function subtitleUrl(value) {
  if (typeof value !== 'string' || !value) return ''
  const raw = value.startsWith('//') ? `https:${value}` : value.replace(/^http:/, 'https:')
  try {
    const url = new URL(raw)
    return url.protocol === 'https:' && /(^|\.)hdslb\.com$/.test(url.hostname) && !url.username && !url.password ? url : null
  } catch { return null }
}

/** BGM 标签长这样：tag_type=bgm, tag_name=发现《晴天》 */
function bgmFromTags(tags) {
  if (!Array.isArray(tags)) return ''
  const tag = tags.find(item => item && item.tag_type === 'bgm' && typeof item.tag_name === 'string')
  if (!tag) return ''
  const quoted = /《(.+?)》/.exec(tag.tag_name)
  return (quoted?.[1] || tag.tag_name.replace(/^发现/, '').trim()).slice(0, 120)
}

async function subtitleCues(url, bvid) {
  const response = await fetch(url, {
    headers: { 'User-Agent': 'Mozilla/5.0', Referer: `https://www.bilibili.com/video/${bvid}` },
    signal: AbortSignal.timeout(10000), redirect: 'error',
  })
  if (!response.ok) throw new Error(`字幕读取失败：HTTP ${response.status}`)
  const text = await response.text()
  if (text.length > 2 * 1024 * 1024) throw new Error('字幕过大')
  const body = JSON.parse(text)?.body
  if (!Array.isArray(body)) return []
  return body
    .filter(cue => cue && typeof cue.content === 'string' && Number.isFinite(cue.from) && Number.isFinite(cue.to))
    .map(cue => ({ from: Number(cue.from), to: Number(cue.to), content: cue.content.slice(0, 200) }))
    .slice(0, 2000)
}

export function createBilibiliPreview() {
  let generation = 0
  let pending = null
  let session = readSession()
  const streams = new Map()

  // form 传了就发 POST（B 站写接口只认表单 + csrf），否则仍是 GET
  async function upstream(path, params = {}, cookie = '', form = null) {
    const url = new URL(path)
    for (const [key, value] of Object.entries(params)) url.searchParams.set(key, String(value))
    const response = await fetch(url, {
      method: form ? 'POST' : 'GET',
      body: form ? new URLSearchParams(Object.entries(form).map(([key, value]) => [key, String(value)])) : undefined,
      headers: {
        'User-Agent': 'Mozilla/5.0', Referer: 'https://www.bilibili.com/',
        ...(cookie ? { Cookie: cookie } : {}),
        ...(form ? { 'Content-Type': 'application/x-www-form-urlencoded' } : {}),
      },
      signal: AbortSignal.timeout(15000), redirect: 'error',
    })
    if (!response.ok) throw new Error(`B 站请求失败：HTTP ${response.status}`)
    if (Number(response.headers.get('content-length') || 0) > 1048576) throw new Error('B 站响应过大')
    const text = await response.text()
    if (text.length > 1048576) throw new Error('B 站响应过大')
    return { data: JSON.parse(text), cookies: response.headers.getSetCookie?.() || [] }
  }

  return async (req, res, next) => {
    const path = req.url?.split('?', 1)[0] || ''
    if (!path.startsWith(prefix + '/')) return next()
    const send = (status, value) => { res.statusCode = status; res.setHeader('Content-Type', 'application/json'); res.setHeader('Cache-Control', 'no-store'); res.end(JSON.stringify(value)) }
    const host = req.headers.host || ''
    const origin = req.headers.origin || ''
    const peer = req.socket.remoteAddress || ''
    if (!/^(localhost|127\.0\.0\.1|\[::1\]):\d+$/.test(host) || !['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(peer)) return send(403, { error: '预览请求不被允许' })
    if (path.startsWith(prefix + '/stream/')) {
      const token = path.slice((prefix + '/stream/').length)
      const stream = streams.get(token)
      if (req.method !== 'GET' || !stream || stream.generation !== generation || stream.expires < Date.now()) return send(404, { error: '播放地址已失效' })
      if (req.headers.range && !/^bytes=\d*-\d*$/.test(req.headers.range)) return send(416, { error: '播放范围无效' })
      try {
        if (stream.file) return serveFile(req, res, stream.file)
        // CDN 会 302 到同域节点，跟随之后仍要落在白名单 host 上
        const response = await fetch(stream.url, { headers: { Referer: 'https://www.bilibili.com/', 'User-Agent': 'Mozilla/5.0', ...(req.headers.range ? { Range: req.headers.range } : {}) }, redirect: 'follow', signal: AbortSignal.timeout(30000) })
        if (!isPublicAudioUrl(response.url)) { await response.body?.cancel(); return send(502, { error: '音频地址不可用' }) }
        if (![200, 206, 416].includes(response.status)) return send(502, { error: '音频服务不可用' })
        res.statusCode = response.status
        for (const name of ['content-type', 'content-length', 'content-range', 'accept-ranges']) { const value = response.headers.get(name); if (value) res.setHeader(name, value) }
        res.setHeader('Cache-Control', 'no-store')
        if (!response.body) return res.end()
        await pipeline(Readable.fromWeb(response.body), res)
      } catch { if (!res.headersSent) send(502, { error: '音频读取失败' }); else res.destroy() }
      return
    }
    if (origin !== `http://${host}` || req.method !== 'POST' || !/^application\/json\b/i.test(req.headers['content-type'] || '')) return send(403, { error: '预览请求不被允许' })
    try {
      let size = 0
      const chunks = []
      for await (const chunk of req) { size += chunk.length; if (size > 4096) return send(413, { error: '请求过大' }); chunks.push(chunk) }
      const args = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')
      const action = path.slice(prefix.length + 1)
      if (action === 'session') return send(200, { status: session ? 'success' : 'logged_out', name: session?.name || null })
      if (action === 'profile') {
        const empty = { status: 'logged_out', mid: null, name: null, avatar: null, sign: null, level: null, following: null, follower: null }
        if (!session) return send(200, empty)
        try {
          const nav = (await upstream('https://api.bilibili.com/x/web-interface/nav', {}, session.cookie)).data
          if (nav?.code === -101 || nav?.data?.isLogin === false) { generation++; pending = null; session = null; streams.clear(); writeSession(null); return send(200, empty) }
          const d = nav?.data || {}
          const mid = Number.isSafeInteger(Number(d.mid)) && Number(d.mid) > 0 ? Number(d.mid) : session.mid
          let following = null, follower = null
          if (mid) {
            try {
              const stat = (await upstream('https://api.bilibili.com/x/relation/stat', { vmid: mid }, session.cookie)).data
              if (stat?.code === 0) { following = stat.data?.following ?? null; follower = stat.data?.follower ?? null }
            } catch {}
          }
          let avatar = ''
          try {
            const face = new URL(typeof d.face === 'string' ? d.face.replace(/^http:/, 'https:') : '')
            if (face.protocol === 'https:' && !face.port && /(^|\.)(hdslb|bilibili)\.com$/.test(face.hostname)) avatar = face.href
          } catch {}
          const level = Number.isFinite(Number(d?.level_info?.current_level)) ? Number(d.level_info.current_level) : null
          let sign = typeof d.sign === 'string' ? d.sign : ''
          if (!sign && mid) {
            try {
              const card = (await upstream('https://api.bilibili.com/x/web-interface/card', { mid }, session.cookie)).data
              if (card?.code === 0 && typeof card.data?.card?.sign === 'string') sign = card.data.card.sign
            } catch {}
          }
          return send(200, { status: 'success', mid: mid || null, name: d.uname || session.name || null, avatar, sign: sign.slice(0, 120), level, following, follower })
        } catch (error) { return send(400, { error: error instanceof Error ? error.message : '读取 B 站资料失败' }) }
      }
      if (action === 'logout') { generation++; pending = null; session = null; streams.clear(); writeSession(null); return send(200, {}) }
      if (action === 'cancel') { if (args.generation === generation) { generation++; pending = null }; return send(200, {}) }
      if (action === 'start') {
        const current = ++generation; pending = null
        const { data } = await upstream('https://passport.bilibili.com/x/passport-login/web/qrcode/generate')
        if (current !== generation) throw new Error('二维码请求已取消')
        const key = data?.data?.qrcode_key, url = data?.data?.url
        const parsed = new URL(url)
        if (data.code !== 0 || !/^[A-Za-z0-9]{1,256}$/.test(key) || parsed.protocol !== 'https:' || !['passport.bilibili.com', 'account.bilibili.com'].includes(parsed.hostname) || parsed.port || parsed.username || parsed.password) throw new Error('二维码数据无效')
        pending = key; return send(200, { url, generation: current })
      }
      if (action === 'poll') {
        if (args.generation !== generation || !pending) throw new Error('二维码已失效')
        const current = generation, key = pending
        const result = await upstream('https://passport.bilibili.com/x/passport-login/web/qrcode/poll', { qrcode_key: key })
        if (current !== generation || key !== pending) throw new Error('二维码请求已取消')
        const code = result.data?.data?.code
        if (result.data.code !== 0) throw new Error('查询二维码失败')
        if (code !== 0) return send(200, { status: code === 86101 ? 'waiting' : code === 86090 ? 'scanned' : code === 86038 ? 'expired' : 'error', name: null })
        const cookie = result.cookies.map(value => value.split(';')[0]).filter(Boolean).join('; ')
        if (!cookie.split(';').some(part => part.trim().startsWith('SESSDATA='))) throw new Error('登录响应缺少会话信息')
        const nav = (await upstream('https://api.bilibili.com/x/web-interface/nav', {}, cookie)).data
        if (current !== generation || key !== pending) throw new Error('二维码请求已取消')
        if (nav.code !== 0 || !nav.data?.isLogin || !nav.data?.mid || !nav.data?.uname) throw new Error('B 站账号验证失败')
        session = { cookie, mid: nav.data.mid, name: nav.data.uname }; pending = null; writeSession(session)
        return send(200, { status: 'success', name: session.name })
      }
      if (!session) return send(401, { error: '请先登录 B 站' })
      const current = generation, account = session
      let data
      if (action === 'keys') {
        data = (await upstream('https://api.bilibili.com/x/web-interface/nav', {}, account.cookie)).data
        if (data.code !== 0) throw new Error('获取 B 站搜索信息失败')
        data = { image: data.data?.wbi_img?.img_url, sub: data.data?.wbi_img?.sub_url }
      } else if (action === 'search') {
        if (typeof args.query !== 'string' || args.query.length > 2048 || !/^[A-Za-z0-9_.~%=&-]+$/.test(args.query)) throw new Error('搜索参数无效')
        const pairs = new URLSearchParams(args.query)
        if ([...pairs.keys()].length !== 5 || ['keyword','page','search_type','wts','w_rid'].some(key => pairs.getAll(key).length !== 1) || pairs.get('page') !== '1' || pairs.get('search_type') !== 'video') throw new Error('搜索参数无效')
        const result = (await upstream('https://api.bilibili.com/x/web-interface/wbi/search/type', Object.fromEntries(pairs), account.cookie)).data
        if (result.code !== 0 || !Array.isArray(result.data?.result)) throw new Error(`B 站搜索失败：${result.code}`)
        data = result.data.result.slice(0, 20).map(item => ({ bvid: item.bvid, title: item.title, uploader: item.author, duration: item.duration, cover: item.pic }))
      } else if (action === 'resolve') {
        if (typeof args.bvid !== 'string' || !/^BV[0-9A-Za-z]{10}$/.test(args.bvid)) throw new Error('视频标识无效')
        const view = (await upstream('https://api.bilibili.com/x/web-interface/view', { bvid: args.bvid }, account.cookie)).data
        const cid = view.data?.cid
        if (view.code !== 0 || !Number.isSafeInteger(cid) || cid <= 0) throw new Error('无法获取视频信息')
        const result = (await upstream('https://api.bilibili.com/x/player/playurl', { bvid: args.bvid, cid, fnval: 16, fourk: 1 }, account.cookie)).data
        const audio = Array.isArray(result.data?.dash?.audio) ? result.data.dash.audio : []
        // B 站会同时给 FLAC / 杜比 / AAC，浏览器只能解 AAC（mp4a），优先取码率最高的 AAC
        const playable = audio.filter(item => /mp4a/i.test(String(item.codecs || '')) || [30216, 30232, 30280].includes(item.id))
        const ordered = (playable.length ? playable : audio).sort((a, b) => (b.bandwidth || 0) - (a.bandwidth || 0))
        const candidates = ordered.flatMap(item => [item.baseUrl || item.base_url, ...(item.backupUrl || item.backup_url || [])]).filter(value => typeof value === 'string')
        if (result.code !== 0 || !candidates.length) throw new Error('当前视频没有可用音频')
        const target = candidates.map(biliAudioUrl).find(Boolean)
        if (!target) throw new Error('没有符合安全限制的 B 站音频地址')
        // 转 MP3 失败（例如本机没装 ffmpeg）就退回直连原流，至少真实浏览器还能放
        let file = null
        try { file = await mp3For(args.bvid, cid, target.href) } catch (error) { console.warn('[bili] 转码失败，回退原流', error instanceof Error ? error.message : error) }
        const token = randomBytes(24).toString('base64url')
        for (const [key, value] of streams) if (value.expires < Date.now() || value.generation !== generation) streams.delete(key)
        if (streams.size >= 64) streams.delete(streams.keys().next().value)
        streams.set(token, { file, url: target.href, generation, expires: Date.now() + 10 * 60_000 })
        data = { url: `${prefix}/stream/${token}` }
      } else if (action === 'view-detail') {
        if (typeof args.bvid !== 'string' || !/^BV[0-9A-Za-z]{10}$/.test(args.bvid)) throw new Error('视频标识无效')
        const detail = (await upstream('https://api.bilibili.com/x/web-interface/view/detail', { bvid: args.bvid }, account.cookie)).data
        if (detail.code !== 0 || !detail.data?.View) throw new Error(`获取视频信息失败：${detail.code}`)
        const view = detail.data.View
        const pages = Array.isArray(view.pages) ? view.pages : []
        data = {
          cid: Number(view.cid) || 0,
          title: String(view.title || ''),
          part: String(pages[0]?.part || view.title || ''),
          desc: String(view.desc || ''),
          duration: Number(view.duration) || 0,
          pages: Number(view.videos) || pages.length || 1,
          bgm: bgmFromTags(detail.data.Tags),
        }
      } else if (action === 'subtitles') {
        // query 由前端做 WBI 签名（bvid + cid + wts + w_rid），这里只做形状校验
        if (typeof args.query !== 'string' || !args.query || args.query.length > 2048 || !/^[A-Za-z0-9_.~%=&-]+$/.test(args.query)) throw new Error('字幕参数无效')
        const pairs = new URLSearchParams(args.query)
        const names = [...pairs.keys()]
        if (names.length !== 4 || ['bvid', 'cid', 'wts', 'w_rid'].some(key => pairs.getAll(key).length !== 1) || !/^BV[0-9A-Za-z]{10}$/.test(pairs.get('bvid') || '')) throw new Error('字幕参数无效')
        const player = (await upstream('https://api.bilibili.com/x/player/wbi/v2', Object.fromEntries(pairs), account.cookie)).data
        if (player.code !== 0) throw new Error(`获取字幕列表失败：${player.code}`)
        const tracks = Array.isArray(player.data?.subtitle?.subtitles) ? player.data.subtitle.subtitles : []
        data = []
        for (const track of tracks.slice(0, 8)) {
          const url = subtitleUrl(track.subtitle_url)
          if (!url) continue
          let cues = []
          try { cues = await subtitleCues(url, pairs.get('bvid')) } catch { continue }
          if (!cues.length) continue
          data.push({
            lan: String(track.lan || ''),
            lanDoc: String(track.lan_doc || track.lan || ''),
            ai: Number(track.type) === 1 || Number(track.ai_type) === 1 || String(track.lan || '').startsWith('ai-'),
            lines: cues,
          })
        }
      } else if (action === 'favorites') {
        // list-all 不返回封面，created/list 才有；分页拉到够数为止（最多 3 页 / 120 个）
        const list = []
        for (let pn = 1; pn <= 3; pn++) {
          const result = (await upstream('https://api.bilibili.com/x/v3/fav/folder/created/list', { up_mid: account.mid, pn, ps: 40 }, account.cookie)).data
          if (result.code !== 0) throw new Error(`获取收藏夹失败：${result.code}`)
          const page = result.data?.list || []
          list.push(...page)
          if (page.length < 40) break
        }
        data = list.slice(0, 100).map(item => ({ id: item.id, title: item.title, count: item.media_count, cover: item.cover }))
      } else if (action === 'favorite-items') {
        if (!Number.isSafeInteger(args.folder) || args.folder <= 0 || !Number.isInteger(args.page) || args.page < 1 || args.page > 1000) throw new Error('收藏夹参数无效')
        const result = (await upstream('https://api.bilibili.com/x/v3/fav/resource/list', { media_id: args.folder, pn: args.page, ps: 40 }, account.cookie)).data
        if (result.code !== 0) throw new Error(`获取收藏夹内容失败：${result.code}`)
        data = { items: (result.data?.medias || []).slice(0, 40).map(item => ({ bvid: item.bvid, title: item.title, uploader: item.upper?.name, duration: item.duration, cover: item.cover })), hasMore: !!result.data?.has_more, count: result.data?.info?.media_count ?? null, title: result.data?.info?.title ?? null, intro: result.data?.info?.intro ?? null }
      } else if (action === 'fav-create') {
        const title = typeof args.title === 'string' ? args.title.trim() : ''
        if (!title || title.length > 20 || /[\u0000-\u001f]/.test(title)) throw new Error('收藏夹名称需为 1~20 个字')
        const csrf = csrfOf(account.cookie)
        if (!csrf) throw new Error('登录信息缺少操作凭证，请重新登录 B 站')
        const result = (await upstream('https://api.bilibili.com/x/v3/fav/folder/add', {}, account.cookie, { title, intro: '', cover: '', privacy: args.privacy ? 1 : 0, csrf })).data
        if (result.code !== 0) throw new Error(`新建收藏夹失败：${result.code}`)
        data = { id: Number(result.data?.id) || 0, title }
      } else if (action === 'fav-delete') {
        const [folder] = folderIds(args.folder)
        if (!folder) throw new Error('收藏夹参数无效')
        const csrf = csrfOf(account.cookie)
        if (!csrf) throw new Error('登录信息缺少操作凭证，请重新登录 B 站')
        const result = (await upstream('https://api.bilibili.com/x/v3/fav/folder/del', {}, account.cookie, { media_ids: String(folder), csrf })).data
        if (result.code !== 0) throw new Error(`删除收藏夹失败：${result.code}`)
        data = {}
      } else if (action === 'fav-info' || action === 'fav-edit') {
        const [folder] = folderIds(args.folder)
        if (!folder) throw new Error('收藏夹参数无效')
        const result = (await upstream('https://api.bilibili.com/x/v3/fav/folder/info', { media_id: folder }, account.cookie)).data
        if (current !== generation) throw new Error('B 站账号已更改')
        if (result.code !== 0) throw new Error(`读取收藏夹资料失败：${result.code}`)
        const info = result.data
        if (info?.mid !== account.mid || info?.id !== folder) throw new Error('只能编辑自己的收藏夹')
        if (typeof info.title !== 'string' || typeof info.intro !== 'string' || !Number.isInteger(info.attr) || typeof info.cover !== 'string') throw new Error('收藏夹资料不完整，请重试')
        if (action === 'fav-info') data = { id: folder, title: info.title, intro: info.intro, privacy: (info.attr & 1) === 1, cover: info.cover }
        else {
          const title = typeof args.title === 'string' ? args.title.trim() : ''
          const intro = args.intro
          if (!title || [...title].length > 20 || /[\u0000-\u001f]/.test(title)) throw new Error('收藏夹名称需为 1~20 个字')
          if (typeof intro !== 'string' || [...intro].length > 200 || typeof args.privacy !== 'boolean') throw new Error('收藏夹资料无效')
          const csrf = csrfOf(account.cookie)
          if (!csrf) throw new Error('登录信息缺少操作凭证，请重新登录 B 站')
          const edited = (await upstream('https://api.bilibili.com/x/v3/fav/folder/edit', {}, account.cookie, { media_id: folder, title, intro, privacy: args.privacy ? 1 : 0, cover: info.cover, csrf })).data
          if (edited.code !== 0) throw new Error(`编辑收藏夹失败：${edited.code}`)
          data = {}
        }
      } else if (action === 'fav-membership') {
        if (typeof args.bvid !== 'string' || !/^BV[0-9A-Za-z]{10}$/.test(args.bvid)) throw new Error('视频标识无效')
        const view = (await upstream('https://api.bilibili.com/x/web-interface/view', { bvid: args.bvid }, account.cookie)).data
        if (current !== generation) throw new Error('B 站账号已更改')
        const aid = view.data?.aid
        if (view.code !== 0 || !Number.isSafeInteger(aid) || aid <= 0) throw new Error('获取视频信息失败')
        const result = (await upstream('https://api.bilibili.com/x/v3/fav/folder/created/list-all', { up_mid: account.mid, rid: aid, type: 2 }, account.cookie)).data
        if (result.code !== 0) throw new Error(`读取视频收藏状态失败：${result.code}`)
        const list = result.data?.list ?? (result.data?.count === 0 ? [] : null)
        if (!Array.isArray(list) || list.some(item => ![0, 1].includes(item.fav_state))) throw new Error('收藏状态不完整，请重试')
        data = list.map(item => ({ id: item.id, title: item.title, count: item.media_count, selected: item.fav_state === 1 }))
      } else if (action === 'fav-deal') {
        if (typeof args.bvid !== 'string' || !/^BV[0-9A-Za-z]{10}$/.test(args.bvid)) throw new Error('视频标识无效')
        const add = folderIds(args.add), del = folderIds(args.del)
        if (!add.length && !del.length) throw new Error('没有要变更的收藏夹')
        const csrf = csrfOf(account.cookie)
        if (!csrf) throw new Error('登录信息缺少操作凭证，请重新登录 B 站')
        const view = (await upstream('https://api.bilibili.com/x/web-interface/view', { bvid: args.bvid }, account.cookie)).data
        const aid = view.data?.aid
        if (view.code !== 0 || !Number.isSafeInteger(aid) || aid <= 0) throw new Error('无法获取视频信息')
        const form = { rid: String(aid), type: '2', csrf }
        if (add.length) form.add_media_ids = add.join(',')
        if (del.length) form.del_media_ids = del.join(',')
        const result = (await upstream('https://api.bilibili.com/x/v3/fav/resource/deal', {}, account.cookie, form)).data
        if (result.code !== 0) throw new Error(`收藏操作失败：${result.code}`)
        data = {}
      } else return send(404, { error: '未知请求' })
      if (current !== generation || account !== session) throw new Error('B 站账号已更改')
      return send(200, data)
    } catch (error) { return send(400, { error: error instanceof Error ? error.message : 'B 站请求失败' }) }
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const handler = createBilibiliPreview()
  createServer((req, res) => handler(req, res, () => { res.statusCode = 404; res.end() }))
    .listen(5715, '127.0.0.1', () => console.log('Bilibili preview helper listening on 127.0.0.1:5715'))
}
