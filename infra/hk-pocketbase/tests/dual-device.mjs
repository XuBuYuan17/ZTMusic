#!/usr/bin/env node
// 双设备同步收敛演示（传输协议的参考实现 + 一致性回归）。
//
// 这里用 JS 模拟两台设备，是因为本机跑不了 Rust（无 MSVC/C 编译器，见记忆 [[zheting-rust-verification]]）。
// 它的作用就是"协议的可执行定义"：将来 src-tauri 的 RemotePocketBaseTransport 必须让本文件全绿。
//
// 端侧模型按真实代码来：
//   - 本地行有 track_uid 单键、deleted_at 软删、updated_at(ms)
//   - 每次改动往 sync_outbox 追加一条 {entity, entityKey, op, payload, created_at, sent_at}
//   - 未发送的本地变更优先于远端（pull 不得覆盖 outbox 里还没上传的键）
//   - 歌词绑定 isManual=true 是用户意图，不能被另一台设备的自动命中冲掉
//
// 用法：PB_URL=http://127.0.0.1:8090 PB_SUPERUSER_EMAIL=... PB_SUPERUSER_PASS=... node infra/hk-pocketbase/tests/dual-device.mjs

import fs from "node:fs"

const PB_URL = (process.env.PB_URL || "http://127.0.0.1:8090").replace(/\/+$/, "")
let SU_EMAIL = process.env.PB_SUPERUSER_EMAIL
let SU_PASS = process.env.PB_SUPERUSER_PASS
if ((!SU_EMAIL || !SU_PASS) && fs.existsSync("tmp/pb-local/ADMIN-CREDENTIALS.txt")) {
  const [a, b] = fs.readFileSync("tmp/pb-local/ADMIN-CREDENTIALS.txt", "utf8").trim().split("\n")
  SU_EMAIL = SU_EMAIL || a.split("=")[1]
  SU_PASS = SU_PASS || b.split("=")[1]
}
if (!SU_EMAIL || !SU_PASS) {
  console.error("ABORT: 需要 PB_SUPERUSER_EMAIL / PB_SUPERUSER_PASS")
  process.exit(2)
}

const checks = []
let failed = 0
function ok(name, cond, detail = "") {
  checks.push({ name, cond })
  if (!cond) failed++
  console.log(`${cond ? "  PASS" : "  FAIL"}  ${name}${detail ? `  — ${detail}` : ""}`)
}
function scene(title) {
  console.log(`\n── ${title}`)
}

async function pb(path, { method = "GET", token, body } = {}) {
  const res = await fetch(`${PB_URL}${path}`, {
    method,
    headers: { "Content-Type": "application/json", ...(token ? { Authorization: token } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(20000),
  })
  const text = await res.text()
  let json = null
  try {
    json = JSON.parse(text)
  } catch {}
  if (res.status >= 400 && res.status !== 404) {
    const e = new Error(`${method} ${path} -> ${res.status}: ${text.slice(0, 200)}`)
    e.status = res.status
    throw e
  }
  return { status: res.status, json }
}

const nowMs = () => Date.now()
// PocketBase 的 date 字段吃 "YYYY-MM-DD HH:mm:ss(.mmm)"，UTC 无偏移
const pbDate = (ms = nowMs()) => new Date(ms).toISOString().replace("T", " ").slice(0, 23)
const q = (s) => String(s).replace(/'/g, "\\'")

// 实测坑：filter 绝不能直接拼进 URL——`(a='x'&&b='y')` 里的 `&` 会把查询串截断，
// 服务端拿到残缺表达式，返回 400 "Something went wrong"（不带任何有用信息）。
// 必须整段 encodeURIComponent。将来 Rust 侧同理：用 reqwest 的 query(&[("filter", f)])。
function listPath(entity, filter, extra = "") {
  return `/api/collections/${entity}/records?${extra}${filter ? `filter=${encodeURIComponent(filter)}` : ""}`
}

/** 一台设备的本地状态 + 出站队列 + 同步游标 */
class Device {
  constructor(name, token, userId) {
    this.name = name
    this.token = token
    this.userId = userId
    this.favorites = new Map() // trackUid -> {trackUid, sourceKind, meta, deletedAt, updatedAt}
    this.playlists = new Map() // key -> {...}
    this.tracks = new Map() // `${playlistId}|${trackUid}` -> {...}
    this.prefs = new Map() // trackUid -> {bindingId, offsetMs, isManual, updatedAt}
    this.accountPrefs = null
    this.outbox = [] // {entity, key, op, payload, createdAt, sentAt}
    this.cursor = "1970-01-01 00:00:00.000Z"
    this.online = true // false = 断网，push 会失败
    this.pullCount = 0
  }

  enqueue(entity, key, op, payload) {
    this.outbox.push({ entity, key, op, payload, createdAt: nowMs(), sentAt: null })
  }

  // ---- 端侧操作（对应 commands.rs 的埋点）----
  favAdd(meta) {
    const cur = this.favorites.get(meta.trackUid)
    this.favorites.set(meta.trackUid, { ...meta, deletedAt: null, updatedAt: nowMs() })
    this.enqueue("favorites", meta.trackUid, "upsert", meta)
    if (cur?.deletedAt) console.log(`     [${this.name}] 重新收藏（本地墓碑复位）${meta.trackUid}`)
  }
  favRemove(trackUid) {
    const cur = this.favorites.get(trackUid)
    if (!cur) return
    this.favorites.set(trackUid, { ...cur, deletedAt: nowMs(), updatedAt: nowMs() })
    this.enqueue("favorites", trackUid, "delete", { trackUid })
    console.log(`     [${this.name}] 取消收藏 ${trackUid}（写墓碑）`)
  }
  lyricBind(trackUid, { sourceKind, bindingId, offsetMs, isManual }) {
    this.prefs.set(trackUid, { trackUid, sourceKind, bindingId, offsetMs, isManual, updatedAt: nowMs() })
    this.enqueue("lyric_match_prefs", trackUid, "upsert", { trackUid, sourceKind, bindingId, offsetMs, isManual })
    console.log(`     [${this.name}] 歌词绑定 ${trackUid} offset=${offsetMs} manual=${isManual}`)
  }
  mirrorPlaylist(snapshot) {
    this.playlists.set(`mirror:${snapshot.sourceKind}:${snapshot.sourcePlaylistId}`, {
      ...snapshot,
      kind: "mirror",
      updatedAt: nowMs(),
    })
    this.enqueue("playlists", snapshot.id || snapshot.sourcePlaylistId, "upsert", snapshot)
  }

  pendingKeys(entity) {
    return new Set(this.outbox.filter((e) => e.entity === entity && !e.sentAt).map((e) => e.key))
  }

  // ---- push：把 outbox 排空到服务端 ----
  async push() {
    if (!this.online) throw new Error(`${this.name} 离线，push 中止`)
    const pending = this.outbox.filter((e) => !e.sentAt)
    for (const e of pending) {
      if (e.entity === "favorites") await this.pushFavorite(e)
      else if (e.entity === "lyric_match_prefs") await this.pushPref(e)
      else if (e.entity === "playlists") await this.pushPlaylist(e)
      e.sentAt = nowMs()
    }
    return pending.length
  }

  async findFavorite(trackUid) {
    const { json } = await pb(listPath("favorites", `(trackUid='${q(trackUid)}')`, "perPage=20&"), { token: this.token })
    const items = json?.items || []
    return { alive: items.find((r) => !r.deletedAt), tomb: items.find((r) => r.deletedAt) }
  }

  async pushFavorite(e) {
    const local = this.favorites.get(e.key)
    const { alive, tomb } = await this.findFavorite(e.key)
    const body = {
      user: this.userId,
      trackUid: local.trackUid,
      sourceKind: local.sourceKind,
      title: local.title,
      artist: local.artist || "",
      album: local.album || "",
      durationMs: local.durationMs || 0,
      originUpdated: pbDate(local.updatedAt),
      // 删除走软删：本地有墓碑就把 deletedAt 推上去，没有则显式清空（复活也走同一条路径）
      deletedAt: local.deletedAt ? pbDate(local.deletedAt) : "",
    }
    if (alive) {
      await pb(`/api/collections/favorites/records/${alive.id}`, { method: "PATCH", token: this.token, body })
      return
    }
    // 关键协议规则：远端只有墓碑时**复活那一行**（把 deletedAt 清空），
    // 而不是新插一条。否则同一 trackUid 会同时留着墓碑与活行，pull 侧无法判断哪个是当前状态。
    if (tomb) {
      await pb(`/api/collections/favorites/records/${tomb.id}`, {
        method: "PATCH",
        token: this.token,
        body: { ...body, deletedAt: "" },
      })
      console.log(`     [${this.name}] 复活远端墓碑 ${e.key}（不新插）`)
      return
    }
    await pb("/api/collections/favorites/records", { method: "POST", token: this.token, body })
  }

  async pushPref(e) {
    const p = this.prefs.get(e.key)
    const { json } = await pb(listPath("lyric_match_prefs", `(trackUid='${q(e.key)}')`), { token: this.token })
    const hit = (json?.items || []).find((r) => !r.deletedAt)
    // 与端侧 `remember_auto_pref … WHERE is_manual = 0` 同一条规则：
    // 自动命中永远不得覆盖另一台设备上的用户手动绑定——反过来，本地这条自动让位并采纳远端。
    if (hit && hit.isManual && !p.isManual) {
      this.prefs.set(e.key, {
        trackUid: e.key,
        sourceKind: hit.sourceKind,
        bindingId: hit.bindingId,
        offsetMs: hit.offsetMs,
        isManual: true,
        updatedAt: hit.updated,
      })
      console.log(`     [${this.name}] 远端已是手动绑定，本地自动命中让位（不推送）`)
      return
    }
    const body = {
      user: this.userId,
      trackUid: e.key,
      sourceKind: p.sourceKind || "",
      bindingId: p.bindingId || "",
      offsetMs: p.offsetMs || 0,
      isManual: !!p.isManual,
      originUpdated: pbDate(p.updatedAt),
    }
    if (hit) await pb(`/api/collections/lyric_match_prefs/records/${hit.id}`, { method: "PATCH", token: this.token, body })
    else await pb("/api/collections/lyric_match_prefs/records", { method: "POST", token: this.token, body })
  }

  async pushPlaylist(e) {
    const s = e.payload
    const body = {
      user: this.userId,
      name: s.name,
      kind: "mirror",
      sourceKind: s.sourceKind,
      sourcePlaylistId: s.sourcePlaylistId,
      ownerUid: s.ownerUid || "",
      ownerName: s.ownerName || "",
      visibility: s.visibility || "public",
      trackCount: s.trackCount || 0,
      mirroredAt: pbDate(s.mirroredAt || nowMs()),
      sourceMeta: s.sourceMeta || {},
    }
    const { json } = await pb(listPath("playlists", `(sourcePlaylistId='${q(s.sourcePlaylistId)}' && kind='mirror')`), { token: this.token })
    const hit = (json?.items || [])[0]
    if (hit) await pb(`/api/collections/playlists/records/${hit.id}`, { method: "PATCH", token: this.token, body })
    else await pb("/api/collections/playlists/records", { method: "POST", token: this.token, body })
    // 镜像曲目一并推（端侧同一套 upsert 语义，这里为演示简化为直推）
    for (const [i, t] of (s.tracks || []).entries()) {
      const { json: tj } = await pb(listPath("playlist_tracks", `(trackUid='${q(t.trackUid)}')`), { token: this.token })
      const tBody = {
        user: this.userId,
        playlist: hit ? hit.id : (await pb(listPath("playlists", `(sourcePlaylistId='${q(s.sourcePlaylistId)}')`), { token: this.token })).json.items[0].id,
        trackUid: t.trackUid,
        sourceKind: t.sourceKind,
        position: i,
        meta: t.meta,
      }
      const tHit = (tj?.items || [])[0]
      if (tHit) await pb(`/api/collections/playlist_tracks/records/${tHit.id}`, { method: "PATCH", token: this.token, body: tBody })
      else await pb("/api/collections/playlist_tracks/records", { method: "POST", token: this.token, body: tBody })
    }
  }

  // ---- pull：按服务端 updated 游标增量拉，并合并进本地 ----
  async pull() {
    let changed = 0
    for (const entity of ["favorites", "playlists", "playlist_tracks", "lyric_match_prefs", "account_prefs"]) {
      const { json } = await pb(
        listPath(entity, `(updated>'${this.cursor}')`, "perPage=200&sort=updated&"),
        { token: this.token },
      )
      const items = json?.items || []
      changed += items.length
      for (const r of items) {
        this.cursor = r.updated > this.cursor ? r.updated : this.cursor
        if (entity === "favorites") {
          // 未上传的本地变更优先，不能被远端盖掉
          if (this.pendingKeys("favorites").has(r.trackUid)) continue
          this.favorites.set(r.trackUid, {
            trackUid: r.trackUid,
            sourceKind: r.sourceKind,
            title: r.title,
            artist: r.artist,
            album: r.album,
            durationMs: r.durationMs,
            deletedAt: r.deletedAt || null,
            updatedAt: r.updated,
          })
        } else if (entity === "lyric_match_prefs") {
          if (this.pendingKeys("lyric_match_prefs").has(r.trackUid)) continue
          const local = this.prefs.get(r.trackUid)
          // 用户手动绑定不被另一台设备的自动命中覆盖（端侧 remember_auto_pref 的同一条规则）
          if (local?.isManual && !r.isManual) continue
          this.prefs.set(r.trackUid, {
            trackUid: r.trackUid,
            sourceKind: r.sourceKind,
            bindingId: r.bindingId,
            offsetMs: r.offsetMs,
            isManual: !!r.isManual,
            updatedAt: r.updated,
          })
        } else if (entity === "playlists") {
          const key = r.kind === "mirror" ? `mirror:${r.sourceKind}:${r.sourcePlaylistId}` : `local:${r.id}`
          this.playlists.set(key, { ...r, deletedAt: r.deletedAt || null })
        } else if (entity === "playlist_tracks") {
          this.tracks.set(`${r.playlist}|${r.trackUid}`, { ...r })
        } else if (entity === "account_prefs") {
          this.accountPrefs = r.payload
        }
      }
      this.pullCount++
    }
    return changed
  }

  async sync() {
    let pushed = 0
    let pushError = null
    if (!this.online) pushError = "离线跳过"
    else {
      try {
        pushed = await this.push()
      } catch (e) {
        // 不吞错：把原因带回去由场景断言判定，否则失败会被静默成"没同步到"
        pushError = e.message
      }
    }
    const pulled = await this.pull()
    return { pushed, pulled, pushError }
  }

  // 归一化视图，用来断言两台设备最终一致
  view() {
    return JSON.stringify(
      {
        fav: [...this.favorites.entries()]
          .sort(([a], [b]) => a.localeCompare(b))
          .map(([k, v]) => `${k}=${v.deletedAt ? "gone" : "alive"}`),
        lyric: [...this.prefs.values()]
          .sort((a, b) => a.trackUid.localeCompare(b.trackUid))
          .map((p) => `${p.trackUid}@${p.offsetMs}${p.isManual ? "M" : "A"}`),
        playlists: [...this.playlists.keys()].sort(),
        tracks: [...this.tracks.keys()].sort(),
      },
      null,
      0,
    )
  }
}

// ================= 准备：建一个 ZT 账号，两台设备登录同一个账号 =================
const su = (
  await pb("/api/collections/_superusers/auth-with-password", {
    method: "POST",
    body: { identity: SU_EMAIL, password: SU_PASS },
  })
).json.token
const rnd = Math.random().toString(36).slice(2, 8)
const acctEmail = `__zt_dual_${rnd}@example.invalid`
const acctPass = `Dual!${rnd}${Math.random().toString(36).slice(2, 12)}`
// 有迁移 005 的实例上，建号必须带未用过的邀请码；没有则 404，返回空串按旧版走
async function mintInvite(note) {
  const code = `DUAL-${Math.random().toString(36).slice(2, 8)}${Date.now().toString(36)}`.toUpperCase().slice(0, 60)
  const { status } = await pb("/api/collections/invite_codes/records", { method: "POST", token: su, body: { code, note } })
  return status === 404 ? "" : code
}

const inviteA = await mintInvite("dual-A")
const acct = (
  await pb("/api/collections/users/records", {
    method: "POST",
    token: su,
    body: {
      email: acctEmail, password: acctPass, passwordConfirm: acctPass,
      ...(inviteA ? { inviteCode: inviteA } : {}), name: `双设备-${rnd}`, verified: true, syncEnabled: true,
    },
  })
).json
const tokA = (
  await pb("/api/collections/users/auth-with-password", {
    method: "POST",
    body: { identity: acctEmail, password: acctPass },
  })
).json.token
const tokB = (
  await pb("/api/collections/users/auth-with-password", {
    method: "POST",
    body: { identity: acctEmail, password: acctPass },
  })
).json.token

console.log(`服务端 ${PB_URL}   账号 ${acct.id}（两台设备登录同一个 ZT 账号）`)

const A = new Device("笔记本", tokA, acct.id)
const B = new Device("手机", tokB, acct.id)

// ================= 场景 1：A 收藏，B 拉到 =================
scene("场景 1  A 收藏一首歌 → B 能拉到")
A.favAdd({ trackUid: "ncm:186016", sourceKind: "ncm", title: "晴天", artist: "周杰伦", album: "叶惠美", durationMs: 269000 })
const r1 = await A.sync()
await B.sync()
ok("B 出现了 A 收藏的歌", B.favorites.get("ncm:186016")?.title === "晴天", `A 推送 ${r1.pushed} 条`)
ok("两端视图一致", A.view() === B.view())

// ================= 场景 2：B 取消收藏，A 不复活 =================
scene("场景 2  B 取消收藏 → A 再同步，那首歌不会被复活")
B.favRemove("ncm:186016")
await B.sync()
await A.sync()
ok("A 本地也变成墓碑", !!A.favorites.get("ncm:186016")?.deletedAt, `A.deletedAt=${A.favorites.get("ncm:186016")?.deletedAt}`)
const rows = (await pb(listPath('favorites', `(trackUid='ncm:186016')`), { token: A.token })).json
ok("服务端只剩一行且带墓碑（未新插重复行）", rows.totalItems === 1 && !!rows.items[0].deletedAt, `行数=${rows.totalItems} deletedAt=${rows.items[0]?.deletedAt}`)

// ================= 场景 3：墓碑后重新收藏（复活而不是新插）=================
scene("场景 3  A 重新收藏同一首 → 远端墓碑被复活，不产生第二条记录")
A.favAdd({ trackUid: "ncm:186016", sourceKind: "ncm", title: "晴天", artist: "周杰伦", album: "叶惠美", durationMs: 269000 })
await A.sync()
await B.sync()
const rows2 = (await pb(listPath('favorites', `(trackUid='ncm:186016')`), { token: A.token })).json
ok("服务端仍是 1 行且已复活", rows2.totalItems === 1 && !rows2.items[0].deletedAt, `行数=${rows2.totalItems}`)
ok("B 也恢复成收藏中", !B.favorites.get("ncm:186016").deletedAt)

// ================= 场景 4：歌词偏移双向冲突，手动优先 =================
scene("场景 4  同一首歌两边改歌词偏移：B 手动 -1200，A 稍后自动 0")
B.lyricBind("ncm:186016", { sourceKind: "ncm", bindingId: "lr-manual", offsetMs: -1200, isManual: true })
await B.sync()
A.lyricBind("ncm:186016", { sourceKind: "ncm", bindingId: "lr-auto", offsetMs: 0, isManual: false })
await A.sync()
await B.sync()
await A.sync()
const prefA = A.prefs.get("ncm:186016")
const prefB = B.prefs.get("ncm:186016")
ok("两端歌词绑定收敛到同一条", prefA.offsetMs === prefB.offsetMs && prefA.bindingId === prefB.bindingId, `A=${prefA.offsetMs}/${prefA.isManual ? "M" : "A"} B=${prefB.offsetMs}/${prefB.isManual ? "M" : "A"}`)
ok("手动绑定没被另一台的自动命中冲掉", prefA.isManual === true && prefA.offsetMs === -1200)

// ================= 场景 5：离线写入后重连，收敛且幂等 =================
scene("场景 5  B 断网期间收藏 3 首，重连后补齐；再同步一次应为 0 变更")
B.online = false
for (const [uid2, title] of [
  ["qq:003ah1aS0yU1WT", "平凡之路"],
  ["bili:BV1GK4y1Y7hS", "演唱会现场片段"],
  ["webdav:https://nas.local/a.mp3", "NAS 上的歌"],
]) {
  B.favAdd({ trackUid: uid2, sourceKind: uid2.split(":")[0], title, artist: "", album: "", durationMs: 100000 })
}
const offlinePush = await B.push().catch((e) => e.message)
ok("离线时 push 失败但不丢变更（仍在 outbox）", B.outbox.filter((e) => !e.sentAt).length === 3, String(offlinePush))
B.online = true
const resumed = await B.sync()
await A.sync()
ok("重连后 outbox 全部发出", B.outbox.every((e) => e.sentAt), `本轮推送 ${resumed.pushed} 条`)
ok("A 收到 B 离线期间的 3 条", ["qq:003ah1aS0yU1WT", "bili:BV1GK4y1Y7hS", "webdav:https://nas.local/a.mp3"].every((k) => A.favorites.get(k)?.title))
const idle = await B.sync()
await A.sync()
ok("已收敛时二次同步不产生变更（幂等）", (await B.pull()) === 0 && (await A.pull()) === 0, `B.pull=${idle.pulled}`)

// ================= 场景 6：镜像歌单——源账号未登录也能浏览 =================
scene("场景 6  A 抓了一张原平台公开歌单存成镜像 → B（没登录任何音源）也能列出")
A.mirrorPlaylist({
  name: "云音乐公开选歌",
  sourceKind: "ncm",
  sourcePlaylistId: "770112233",
  ownerUid: "some-uid",
  ownerName: "某歌手",
  visibility: "public",
  trackCount: 2,
  mirroredAt: nowMs(),
  sourceMeta: { fetchedFrom: "public playlist api", hasCookie: false },
  tracks: [
    { trackUid: "ncm:553583209", sourceKind: "ncm", meta: { title: "梦中的婚礼", artist: "理查德·克莱德曼", durationMs: 168000 } },
    { trackUid: "ncm:186016", sourceKind: "ncm", meta: { title: "晴天", artist: "周杰伦", durationMs: 269000 } },
  ],
})
const r6a = await A.sync()
ok("A 推送镜像歌单无错误", !r6a.pushError, r6a.pushError || `推送 ${r6a.pushed} 条`)
await B.sync()
const bMirror = B.playlists.get("mirror:ncm:770112233")
ok("B 能看到镜像歌单（含曲目数）", bMirror?.trackCount === 2, `name=${bMirror?.name} count=${bMirror?.trackCount}`)
const bMirrorTracks = bMirror ? [...B.tracks.entries()].filter(([k]) => k.startsWith(`${bMirror.id}|`)) : []
ok("B 无需源登录即可列出镜像里的曲目", bMirrorTracks.length === 2, `曲目=${bMirrorTracks.map(([, t]) => t.meta?.title).join(" / ")}`)
const mirrorJson = JSON.stringify(bMirror || {})
ok("镜像记录里不含播放地址与 Cookie", !mirrorJson.includes("music.163") && !mirrorJson.toLowerCase().includes("cookie=") && !mirrorJson.includes("url\":\"http://m"), mirrorJson.slice(0, 150))

// ================= 场景 7：另一台设备永远看不到别人的数据 =================
scene("场景 7  另建一个账号 C，确认拿不到上面这个账号的任何数据")
const inviteC = await mintInvite("dual-C")
const acctC = (
  await pb("/api/collections/users/records", {
    method: "POST",
    token: su,
    body: {
      email: `__zt_dual_c_${rnd}@example.invalid`, password: acctPass, passwordConfirm: acctPass,
      ...(inviteC ? { inviteCode: inviteC } : {}), verified: true,
    },
  })
).json
const C = new Device("陌生人", (await pb("/api/collections/users/auth-with-password", { method: "POST", body: { identity: acctC.email, password: acctPass } })).json.token, acctC.id)
await C.pull()
ok("C 拉到 0 条变更", C.pullCount === 5 && C.favorites.size === 0 && C.playlists.size === 0, `fav=${C.favorites.size} pl=${C.playlists.size}`)

// ================= 收敛总断言 =================
scene("最终收敛")
await A.sync()
await B.sync()
ok("两台设备的收藏/歌词/歌单视图完全一致", A.view() === B.view())

// 清理本次演示数据（保留集合与账号体系，只删这次的记录）
const delAll = async (entity, items, token) => {
  for (const r of items) await pb(`/api/collections/${entity}/records/${r.id}`, { method: "DELETE", token }).catch(() => {})
}
for (const entity of ["favorites", "playlists", "playlist_tracks", "lyric_match_prefs", "account_prefs"]) {
  const { json } = await pb(listPath(entity, `(user='${acct.id}')`, "perPage=200&"), { token: su })
  await delAll(entity, json.items || [], su)
}
await pb(`/api/collections/users/records/${acct.id}`, { method: "DELETE", token: su })
await pb(`/api/collections/users/records/${acctC.id}`, { method: "DELETE", token: su })

console.log(`\n结果: ${checks.length - failed}/${checks.length} 通过`)
process.exit(failed === 0 ? 0 : 1)
