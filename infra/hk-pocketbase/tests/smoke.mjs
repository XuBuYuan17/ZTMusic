#!/usr/bin/env node
// 哲听同步底座冒烟验证（对齐端侧线上契约后的 v2 模型，见 pb_migrations/1797900003）。
//
// 用法：
//   PB_URL=http://127.0.0.1:8090 PB_SUPERUSER_EMAIL=... PB_SUPERUSER_PASS=... node infra/hk-pocketbase/tests/smoke.mjs
// 安全约束：
//   - 凭据只从环境变量读，脚本里不出现任何真实口令。
//   - 非 localhost 的目标必须显式 ZT_SMOKE_ALLOW_REMOTE=1，避免误把测试数据写进生产库。
//   - 只创建 __zt_smoke_ 前缀的临时账号与数据，结尾清理；不删集合、不动既有业务数据。
//
// 已实测的 PocketBase 0.40.6 行为，写断言时别再踩：
//   - 登录字段是 identity（不是 identify）；建 auth 记录必须带 passwordConfirm
//   - DELETE 成功返回 204；list 受规则约束时是「按规则过滤」返回 200 + 0 条，不是 403
//   - filter 字符串字面量必须单引号；`~` 是包含匹配，没有可用的前缀匹配函数

const PB_URL = (process.env.PB_URL || "http://127.0.0.1:8090").replace(/\/+$/, "")
const SU_EMAIL = process.env.PB_SUPERUSER_EMAIL
const SU_PASS = process.env.PB_SUPERUSER_PASS

const host = new URL(PB_URL).hostname
const isLocal = host === "127.0.0.1" || host === "localhost" || host === "::1"
if (!isLocal && process.env.ZT_SMOKE_ALLOW_REMOTE !== "1") {
  console.error(`ABORT: PB_URL=${PB_URL} 不是本机地址。确认要跑远端请加 ZT_SMOKE_ALLOW_REMOTE=1`)
  process.exit(2)
}
if (!SU_EMAIL || !SU_PASS) {
  console.error("ABORT: 需要 PB_SUPERUSER_EMAIL / PB_SUPERUSER_PASS 环境变量")
  process.exit(2)
}

const results = []
let failed = 0

function record(name, ok, detail = "") {
  results.push({ name, ok, detail })
  if (!ok) failed++
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}${detail ? `  — ${detail}` : ""}`)
}

async function api(path, { method = "GET", token, body, expect } = {}) {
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
  const wanted = Array.isArray(expect) ? expect : [expect]
  if (expect !== undefined && !wanted.includes(res.status)) {
    const err = new Error(`期望 HTTP ${wanted.join("/")}，实际 ${res.status}: ${text.slice(0, 240)}`)
    err.status = res.status
    err.body = json
    throw err
  }
  return { status: res.status, json, text }
}

// filter 一律 encodeURIComponent：表达式里的 & / 空格 / 引号 直接拼进 URL 会改变查询语义
function fpath(coll, filter, extra = "") {
  return `/api/collections/${coll}/records?${extra}${filter ? `filter=${encodeURIComponent(filter)}` : ""}`
}

const rand = (n = 6) => Math.random().toString(36).slice(2, 2 + n)
const iso = (d = new Date()) => d.toISOString().replace("T", " ").slice(0, 19)

async function step(name, fn) {
  try {
    await fn()
  } catch (e) {
    record(name, false, String(e && e.message ? e.message : e).slice(0, 300))
  }
}

const suffix = rand()
const emailA = `__zt_smoke_a_${suffix}@example.invalid`
const emailB = `__zt_smoke_b_${suffix}@example.invalid`
const passA = `Sm0ke!${suffix}${rand(10)}`
const passB = `Sm0ke@${suffix}${rand(10)}`

let suToken = null
let tokenA = null
let tokenB = null
let userA = null
let userB = null
const cleanup = []

await step("01 健康检查 /api/health", async () => {
  const { json } = await api("/api/health", { expect: 200 })
  record("01 健康检查 /api/health", json?.message === "API is healthy.", json?.message)
})

await step("02 超管登录", async () => {
  const { json } = await api("/api/collections/_superusers/auth-with-password", {
    method: "POST",
    body: { identity: SU_EMAIL, password: SU_PASS },
    expect: 200,
  })
  suToken = json.token
  record("02 超管登录", !!suToken)
})

await step("03 集合与字段符合 v2 契约（且 v1 残留字段已摘净）", async () => {
  const { json } = await api("/api/collections?perPage=200", { token: suToken, expect: 200 })
  const byName = Object.fromEntries((json.items || []).map((c) => [c.name, c]))
  const wantFields = {
    favorites: ["trackUid", "sourceKind", "title", "durationMs", "coverUrl", "deletedAt"],
    playlists: ["kind", "note", "coverUrl", "sourcePlaylistId", "ownerUid", "visibility", "trackCount", "mirroredAt"],
    playlist_tracks: ["playlist", "trackUid", "sourceKind", "position", "meta"],
    lyric_match_prefs: ["trackUid", "sourceKind", "bindingId", "offsetMs", "isManual"],
    user_secrets: ["sourceKind", "ciphertext", "envelopeVersion"],
    account_prefs: ["payload", "schemaVersion"],
  }
  const legacy = {
    favorites: ["source", "trackId", "duration", "payload"],
    playlists: ["description", "sortOrder"],
    playlist_tracks: ["source", "trackId", "title", "artist", "payload"],
    lyric_match_prefs: ["source", "strategy", "flags"],
    user_secrets: ["source"],
  }
  const missingColl = Object.keys(wantFields).filter((n) => !byName[n])
  const missingField = []
  for (const [coll, fields] of Object.entries(wantFields)) {
    const have = new Set((byName[coll]?.fields || []).map((f) => f.name))
    for (const f of fields) if (!have.has(f)) missingField.push(`${coll}.${f}`)
  }
  const leftover = []
  for (const [coll, fields] of Object.entries(legacy)) {
    const have = new Set((byName[coll]?.fields || []).map((f) => f.name))
    for (const f of fields) if (have.has(f)) leftover.push(`${coll}.${f}`)
  }
  // 五条 owner 规则缺一即越权面
  const ruleGaps = []
  for (const coll of Object.keys(wantFields)) {
    const c = byName[coll]
    if (!c) continue
    for (const r of ["createRule", "listRule", "viewRule", "updateRule", "deleteRule"]) {
      if (!c[r] || !c[r].includes("@request.auth.id")) ruleGaps.push(`${coll}.${r}=${JSON.stringify(c[r])}`)
    }
  }
  record(
    "03 集合与字段符合 v2 契约（且 v1 残留字段已摘净）",
    missingColl.length === 0 && missingField.length === 0 && leftover.length === 0 && ruleGaps.length === 0,
    `缺集合=[${missingColl}] 缺字段=[${missingField}] 残留=[${leftover}] 规则缺口=[${ruleGaps}]`,
  )
})

// 迁移 005 之后，创建 users 必须带一个**未用过**的邀请码（pb_hooks/main.pb.js 在 onRecordCreate 里拦）。
// 目标实例若还没有 005（比如本机老库），建码会 404 —— 这时返回空串、不带该字段，行为退回旧版。
async function mintInvite(note) {
  const code = `SMK-${Math.random().toString(36).slice(2, 8)}${Date.now().toString(36)}`.toUpperCase().slice(0, 60)
  const { status } = await api("/api/collections/invite_codes/records", {
    method: "POST",
    token: suToken,
    body: { code, note },
    expect: [200, 204, 404],
  })
  return status === 404 ? "" : code
}

await step("04 超管建两个测试账号（带邀请码；无自助注册端点，注册走通用记录接口）", async () => {
  for (const [email, pass] of [
    [emailA, passA],
    [emailB, passB],
  ]) {
    const invite = await mintInvite("smoke")
    const { json } = await api("/api/collections/users/records", {
      method: "POST",
      token: suToken,
      body: {
        email,
        ...(invite ? { inviteCode: invite } : {}),
        password: pass,
        passwordConfirm: pass,
        name: `smoke-${suffix}`,
        verified: true,
        syncEnabled: true,
        platform: "windows",
        clientVersion: "1.6.0-smoke",
      },
      expect: 200,
    })
    cleanup.push({ coll: "users", id: json.id, token: suToken })
    if (email === emailA) userA = json.id
    else userB = json.id
  }
  record("04 超管建两个测试账号（v0.40 无自助注册路由）", !!userA && !!userB, `A=${userA} B=${userB}`)
})

await step("05 用户 A/B 各自登录取 token", async () => {
  const a = await api("/api/collections/users/auth-with-password", {
    method: "POST",
    body: { identity: emailA, password: passA },
    expect: 200,
  })
  const b = await api("/api/collections/users/auth-with-password", {
    method: "POST",
    body: { identity: emailB, password: passB },
    expect: 200,
  })
  tokenA = a.json.token
  tokenB = b.json.token
  record("05 用户 A/B 各自登录取 token", !!tokenA && !!tokenB)
})

const uid = (tag) => `ncm:smoke-${suffix}-${tag}`
let favId = null

await step("06 A 按 trackUid 新增收藏（含 durationMs 毫秒时长）", async () => {
  const { json } = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      trackUid: uid("a1"),
      sourceKind: "ncm",
      title: "冒烟曲目",
      artist: "冒烟歌手",
      album: "冒烟专辑",
      durationMs: 213456,
      coverUrl: "https://example.invalid/cover.jpg",
      originAdded: iso(),
    },
    expect: 200,
  })
  favId = json.id
  record("06 A 按 trackUid 新增收藏（含 durationMs 毫秒时长）", !!favId && json.durationMs === 213456, `id=${favId}`)
})

await step("07 owner 隔离：B 看不到 A 的收藏", async () => {
  const { json } = await api("/api/collections/favorites/records", { token: tokenB, expect: 200 })
  record("07 owner 隔离：B 看不到 A 的收藏", json.totalItems === 0, `B 可见条数=${json.totalItems}`)
})

await step("08 匿名读不到任何数据（list 走规则过滤，故断言条数与直取）", async () => {
  const list = await api("/api/collections/favorites/records", { expect: undefined })
  const anonTotal = list.status === 200 ? list.json?.totalItems : -1
  const direct = await api(`/api/collections/favorites/records/${favId}`, { expect: undefined })
  record(
    "08 匿名读不到任何数据（list 走规则过滤，故断言条数与直取）",
    list.status === 200 && anonTotal === 0 && [400, 401, 403, 404].includes(direct.status),
    `list=${list.status}/可见${anonTotal} 条, 按 id 直取=${direct.status}`,
  )
})

await step("09 跨 owner 改/删被拒", async () => {
  const upd = await api(`/api/collections/favorites/records/${favId}`, {
    method: "PATCH",
    token: tokenB,
    body: { title: "hijack" },
    expect: undefined,
  })
  const del = await api(`/api/collections/favorites/records/${favId}`, {
    method: "DELETE",
    token: tokenB,
    expect: undefined,
  })
  const blocked = [400, 401, 403, 404]
  record("09 跨 owner 改/删被拒", blocked.includes(upd.status) && blocked.includes(del.status), `PATCH=${upd.status} DELETE=${del.status}`)
})

await step("10 同一 (user, trackUid) 重复收藏被唯一索引拦下", async () => {
  const res = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, trackUid: uid("a1"), sourceKind: "ncm", title: "dup" },
    expect: undefined,
  })
  record("10 同一 (user, trackUid) 重复收藏被唯一索引拦下", res.status === 400, `HTTP ${res.status}`)
})

await step("11 软删除墓碑后可重新收藏同一 trackUid", async () => {
  await api(`/api/collections/favorites/records/${favId}`, {
    method: "PATCH",
    token: tokenA,
    body: { deletedAt: iso() },
    expect: 200,
  })
  const again = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, trackUid: uid("a1"), sourceKind: "ncm", title: "re-add" },
    expect: undefined,
  })
  if (again.status === 200) cleanup.push({ coll: "favorites", id: again.json.id, token: tokenA })
  record("11 软删除墓碑后可重新收藏同一 trackUid", again.status === 200, `HTTP ${again.status}`)
})

await step("12 增量拉取（服务端 updated 游标 + filter）", async () => {
  const latest = await api("/api/collections/favorites/records?perPage=1&sort=-updated", { token: tokenA, expect: 200 })
  const cursor = latest.json.items[0].updated
  const all = await api(fpath('favorites', "(updated>'2000-01-01 00:00:00.000Z')"), {
    token: tokenA,
    expect: 200,
  })
  const future = await api(fpath('favorites', `(updated>'${cursor}')`), {
    token: tokenA,
    expect: 200,
  })
  record(
    "12 增量拉取（服务端 updated 游标 + filter）",
    all.json.totalItems > 0 && future.json.totalItems === 0,
    `全量=${all.json.totalItems} 游标后=${future.json.totalItems}`,
  )
})

await step("13 按 sourceKind 过滤可用（实测无前缀匹配函数，故必须留这一列）", async () => {
  const bFav = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, trackUid: `bili:smoke-${suffix}-b1`, sourceKind: "bili", title: "B 站冒烟" },
    expect: 200,
  })
  cleanup.push({ coll: "favorites", id: bFav.json.id, token: tokenA })
  const onlyNcm = await api(fpath('favorites', "(sourceKind='ncm')"), { token: tokenA, expect: 200 })
  const onlyBili = await api(fpath('favorites', "(sourceKind='bili')"), { token: tokenA, expect: 200 })
  record(
    "13 按 sourceKind 过滤可用（实测无前缀匹配函数，故必须留这一列）",
    onlyNcm.json.totalItems >= 1 && onlyBili.json.totalItems === 1 && onlyBili.json.items[0].sourceKind === "bili",
    `ncm=${onlyNcm.json.totalItems} bili=${onlyBili.json.totalItems}`,
  )
})

let mirrorId = null
await step("14 镜像歌单（kind=mirror）可落库，与同名自建歌单不冲突", async () => {
  const userPl = await api("/api/collections/playlists/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, name: "通勤", kind: "user", note: "端侧自建" },
    expect: 200,
  })
  cleanup.push({ coll: "playlists", id: userPl.json.id, token: tokenA })
  const mirror = await api("/api/collections/playlists/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      name: "通勤", // 与自建同名，靠 kind 分区，不该撞唯一键
      kind: "mirror",
      sourceKind: "ncm",
      sourcePlaylistId: "912345678",
      ownerUid: "uid-demo",
      ownerName: "某歌手",
      visibility: "public",
      trackCount: 2,
      mirroredAt: iso(),
      sourceMeta: { fetchedFrom: "public-api", note: "源账号未登录时也能浏览" },
    },
    expect: 200,
  })
  cleanup.push({ coll: "playlists", id: mirror.json.id, token: tokenA })
  mirrorId = mirror.json.id
  record("14 镜像歌单（kind=mirror）可落库，与同名自建歌单不冲突", !!mirrorId && userPl.json.id !== mirrorId)
})

await step("15 镜像歌单按 (user, sourceKind, sourcePlaylistId) 去重", async () => {
  const dup = await api("/api/collections/playlists/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      name: "通勤镜像副本",
      kind: "mirror",
      sourceKind: "ncm",
      sourcePlaylistId: "912345678",
      visibility: "public",
    },
    expect: undefined,
  })
  if (dup.status === 200) cleanup.push({ coll: "playlists", id: dup.json.id, token: tokenA })
  record("15 镜像歌单按 (user, sourceKind, sourcePlaylistId) 去重", dup.status === 400, `HTTP ${dup.status}`)
})

await step("16 歌单 -> 曲目 级联删除（曲目用 trackUid + meta 快照）", async () => {
  const pl = await api("/api/collections/playlists/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, name: `级联-${suffix}`, kind: "user" },
    expect: 200,
  })
  cleanup.push({ coll: "playlists", id: pl.json.id, token: tokenA })
  const tr = await api("/api/collections/playlist_tracks/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      playlist: pl.json.id,
      trackUid: uid("pl1"),
      sourceKind: "ncm",
      position: 0,
      meta: { title: "歌单曲目", artist: "歌手", album: "专辑", durationMs: 180000, coverUrl: "" },
    },
    expect: 200,
  })
  cleanup.push({ coll: "playlist_tracks", id: tr.json.id, token: tokenA })
  await api(`/api/collections/playlists/records/${pl.json.id}`, { method: "DELETE", token: tokenA, expect: [200, 204] })
  const left = await api(fpath('playlist_tracks', `(playlist='${pl.json.id}')`), {
    token: tokenA,
    expect: 200,
  })
  record("16 歌单 -> 曲目 级联删除（曲目用 trackUid + meta 快照）", left.json.totalItems === 0, `残留=${left.json.totalItems}`)
})

await step("17 lyric_match_prefs 是逐曲绑定，同 trackUid 第二条被拦", async () => {
  const first = await api("/api/collections/lyric_match_prefs/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, trackUid: uid("a1"), sourceKind: "ncm", bindingId: "lr-1", offsetMs: -1200, isManual: true },
    expect: 200,
  })
  cleanup.push({ coll: "lyric_match_prefs", id: first.json.id, token: tokenA })
  const dup = await api("/api/collections/lyric_match_prefs/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, trackUid: uid("a1"), sourceKind: "qq", bindingId: "lr-2", offsetMs: 0, isManual: false },
    expect: undefined,
  })
  if (dup.status === 200) cleanup.push({ coll: "lyric_match_prefs", id: dup.json.id, token: tokenA })
  const back = await api(`/api/collections/lyric_match_prefs/records/${first.json.id}`, { token: tokenA, expect: 200 })
  record(
    "17 lyric_match_prefs 是逐曲绑定，同 trackUid 第二条被拦",
    dup.status === 400 && back.json.offsetMs === -1200 && back.json.isManual === true,
    `dup=${dup.status} offsetMs=${back.json.offsetMs} isManual=${back.json.isManual}`,
  )
})

await step("18 offsetMs 越界被字段规则拒绝（端侧只允许 ±10 分钟）", async () => {
  const r = await api("/api/collections/lyric_match_prefs/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, trackUid: uid("off"), sourceKind: "ncm", offsetMs: 700000, isManual: true },
    expect: undefined,
  })
  if (r.status === 200) cleanup.push({ coll: "lyric_match_prefs", id: r.json.id, token: tokenA })
  record("18 offsetMs 越界被字段规则拒绝（端侧只允许 ±10 分钟）", r.status === 400, `HTTP ${r.status}`)
})

await step("19 account_prefs 每用户只能有一行", async () => {
  const p1 = await api("/api/collections/account_prefs/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      schemaVersion: 1,
      payload: { switchOrder: ["ncm", "qq", "kuwo"], defaultQuality: "exhigh", allowAutoSwitch: true, lyricLang: ["zh", "en"] },
    },
    expect: 200,
  })
  cleanup.push({ coll: "account_prefs", id: p1.json.id, token: tokenA })
  const p2 = await api("/api/collections/account_prefs/records", {
    method: "POST",
    token: tokenA,
    body: { user: userA, schemaVersion: 1, payload: {} },
    expect: undefined,
  })
  if (p2.status === 200) cleanup.push({ coll: "account_prefs", id: p2.json.id, token: tokenA })
  record("19 account_prefs 每用户只能有一行", p2.status === 400, `第二条 HTTP ${p2.status}`)
})

await step("20 user_secrets 密文原样回读（未被服务端哈希），且 B 读不到", async () => {
  const envelope = Buffer.from(`aes256gcm:fake:${suffix}`).toString("base64")
  const sec = await api("/api/collections/user_secrets/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      sourceKind: "ncm",
      alg: "AES-256-GCM",
      kdf: "argon2id",
      salt: "c21va2Ut",
      nonce: "bm9uY2UxMg==",
      ciphertext: envelope,
      envelopeVersion: 1,
    },
    expect: 200,
  })
  cleanup.push({ coll: "user_secrets", id: sec.json.id, token: tokenA })
  const back = await api(`/api/collections/user_secrets/records/${sec.json.id}`, { token: tokenA, expect: 200 })
  const other = await api("/api/collections/user_secrets/records", { token: tokenB, expect: 200 })
  record(
    "20 user_secrets 密文原样回读（未被服务端哈希），且 B 读不到",
    back.json.ciphertext === envelope && other.json.totalItems === 0,
    `回读一致=${back.json.ciphertext === envelope} B可见=${other.json.totalItems}`,
  )
})

await step("21 非法 trackUid / 缺 sourceKind / 负时长被拒", async () => {
  const cases = [
    { user: userA, trackUid: "186016", sourceKind: "ncm", title: "没有冒号" },
    { user: userA, trackUid: uid("nosrc"), title: "缺 sourceKind" },
    { user: userA, trackUid: uid("neg"), sourceKind: "ncm", title: "负时长", durationMs: -5 },
  ]
  const codes = []
  for (const body of cases) {
    const r = await api("/api/collections/favorites/records", { method: "POST", token: tokenA, body, expect: undefined })
    if (r.status === 200) cleanup.push({ coll: "favorites", id: r.json.id, token: tokenA })
    codes.push(r.status)
  }
  record("21 非法 trackUid / 缺 sourceKind / 负时长被拒", codes.every((c) => c === 400), `codes=[${codes}]`)
})

await step("22 webdav 这类含冒号的源 id 能原样存（端侧只按第一个冒号切分）", async () => {
  const r = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      trackUid: "webdav:https://example.invalid/d/歌曲.mp3",
      sourceKind: "webdav",
      title: "NAS 上的歌",
    },
    expect: 200,
  })
  cleanup.push({ coll: "favorites", id: r.json.id, token: tokenA })
  record("22 webdav 这类含冒号的源 id 能原样存（端侧只按第一个冒号切分）", r.json.trackUid === "webdav:https://example.invalid/d/歌曲.mp3", `存回=${r.json.trackUid}`)
})

await step("23 auth-refresh 续期可用（断线重连侧前提）", async () => {
  const { json } = await api("/api/collections/users/auth-refresh", {
    method: "POST",
    token: tokenA,
    body: {},
    expect: 200,
  })
  if (json.token) tokenA = json.token
  record("23 auth-refresh 续期可用（断线重连侧前提）", !!json.token)
})

await step("99 清理本次测试数据", async () => {
  const errs = []
  for (const item of cleanup.reverse()) {
    try {
      await api(`/api/collections/${item.coll}/records/${item.id}`, {
        method: "DELETE",
        token: item.token,
        expect: [200, 204, 404],
      })
    } catch (e) {
      errs.push(`${item.coll}/${item.id}: ${e.message}`)
    }
  }
  record("99 清理本次测试数据", errs.length === 0, errs.join(" | ").slice(0, 300))
})

console.log(`\n目标: ${PB_URL}`)
console.log(`结果: ${results.length - failed}/${results.length} 通过`)
process.exit(failed === 0 ? 0 : 1)
