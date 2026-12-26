#!/usr/bin/env node
// 给本机开发实例灌 v2 结构的演示数据，便于在 PocketBase 后台（http://127.0.0.1:8090/_/）直接看效果。
// 重复执行安全：同名 demo 账号存在时先删（级联带走子记录）再灌。
// 用法：PB_URL=http://127.0.0.1:8090 PB_SUPERUSER_EMAIL=... PB_SUPERUSER_PASS=... node infra/hk-pocketbase/tests/seed-demo.mjs

const PB_URL = (process.env.PB_URL || "http://127.0.0.1:8090").replace(/\/+$/, "")
const SU_EMAIL = process.env.PB_SUPERUSER_EMAIL
const SU_PASS = process.env.PB_SUPERUSER_PASS
const DEMO_EMAIL = process.env.ZT_DEMO_EMAIL || "demo@zt.local"
const DEMO_PASS = process.env.ZT_DEMO_PASS || "Demo-Local-123456"

if (!SU_EMAIL || !SU_PASS) {
  console.error("ABORT: 需要 PB_SUPERUSER_EMAIL / PB_SUPERUSER_PASS")
  process.exit(2)
}

async function api(path, { method = "GET", token, body } = {}) {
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
  if (res.status >= 400) throw new Error(`${method} ${path} -> ${res.status}: ${text.slice(0, 200)}`)
  return json
}

const iso = (d = new Date()) => d.toISOString().replace("T", " ").slice(0, 19)

// filter 一律走 encodeURIComponent：表达式里的 & ' 空格 直接拼进 URL 会改变查询语义
// （实测未编码时服务端只收到表达式的第一段，直接 400）
function fpath(coll, filter, extra = "") {
  return `/api/collections/${coll}/records?${extra}${filter ? `filter=${encodeURIComponent(filter)}` : ""}`
}

const su = (
  await api("/api/collections/_superusers/auth-with-password", {
    method: "POST",
    body: { identity: SU_EMAIL, password: SU_PASS },
  })
).token
const H = { token: su }

// 先清掉上一轮的 demo 用户（外键 CASCADE 会带走五张表的记录）
const existing = await api(fpath('users', `(email='${DEMO_EMAIL}')`), H)
for (const u of existing.items || []) {
  await api(`/api/collections/users/records/${u.id}`, { method: "DELETE", ...H })
}

// 有迁移 005 的实例上，建号必须带一个没用过的邀请码（钩子拦）；
// 集合不存在时 api 会抛/返回 404，此时退回不带该字段的旧行为。
let demoInvite = ""
try {
  const code = `DEMO-${Math.random().toString(36).slice(2, 8)}${Date.now().toString(36)}`.toUpperCase().slice(0, 60)
  const created = await api("/api/collections/invite_codes/records", { method: "POST", ...H, body: { code, note: "local demo" } })
  if (created && created.id) demoInvite = code
} catch {
  demoInvite = ""
}

const user = await api("/api/collections/users/records", {
  method: "POST",
  ...H,
  body: {
    email: DEMO_EMAIL,
    ...(demoInvite ? { inviteCode: demoInvite } : {}),
    password: DEMO_PASS,
    passwordConfirm: DEMO_PASS,
    name: "本地演示账号",
    verified: true,
    syncEnabled: true,
    platform: "windows",
    clientVersion: "1.6.0-dev",
    lastSyncAt: iso(),
  },
})

// 1) 收藏：trackUid 是端侧唯一键，sourceKind 由前缀派生（实测无前缀匹配，只能存列）
const favorites = [
  ["ncm:186016", "ncm", "晴天", "周杰伦", "叶惠美", 269000],
  ["ncm:347230", "ncm", "稻香", "周杰伦", "魔杰座", 223000],
  ["qq:003ah1aS0yU1WT", "qq", "平凡之路", "朴树", "猎", 301000],
  ["qq:002pwrNy1rZLaK", "qq", "起风了", "买辣椒也用券", "起风了", 325000],
  ["bili:BV1GK4y1Y7hS", "bili", "演唱会现场片段", "某 UP 主", "", 180000],
  ["webdav:https://nas.local/music/-demo.mp3", "webdav", "NAS 上的歌", "自己", "本地库", 240000],
]
for (const [trackUid, sourceKind, title, artist, album, durationMs] of favorites) {
  await api("/api/collections/favorites/records", {
    method: "POST",
    ...H,
    body: { user: user.id, trackUid, sourceKind, title, artist, album, durationMs, originAdded: iso() },
  })
}

// 2) 自建歌单 + 曲目（曲目带 meta 快照，源不可达时也能渲染列表）
const pl = await api("/api/collections/playlists/records", {
  method: "POST",
  ...H,
  body: { user: user.id, name: "通勤", kind: "user", note: "端侧自建歌单" },
})
const plTracks = [
  ["ncm:186016", "ncm", { title: "晴天", artist: "周杰伦", album: "叶惠美", durationMs: 269000 }],
  ["qq:003ah1aS0yU1WT", "qq", { title: "平凡之路", artist: "朴树", album: "猎", durationMs: 301000 }],
  ["ncm:347230", "ncm", { title: "稻香", artist: "周杰伦", album: "魔杰座", durationMs: 223000 }],
]
for (const [i, [trackUid, sourceKind, meta]] of plTracks.entries()) {
  await api("/api/collections/playlist_tracks/records", {
    method: "POST",
    ...H,
    body: { user: user.id, playlist: pl.id, trackUid, sourceKind, position: i, meta, originAdded: iso() },
  })
}

// 3) 镜像歌单：原平台公开歌单的快照，源账号未登录也能浏览（只存元数据，无播放地址/Cookie）
const mirror = await api("/api/collections/playlists/records", {
  method: "POST",
  ...H,
  body: {
    user: user.id,
    name: "云音乐公有云独立音乐选",
    kind: "mirror",
    sourceKind: "ncm",
    sourcePlaylistId: "912345678",
    ownerUid: "demo-owner",
    ownerName: "某歌手",
    visibility: "public",
    trackCount: 3,
    mirroredAt: iso(),
    sourceMeta: { fetchedFrom: "public playlist api", hasCookie: false, note: "演示：未登录源账号也可浏览" },
  },
})
const mirrorTracks = [
  ["ncm:553583209", "ncm", { title: "梦中的婚礼", artist: "理查德·克莱德曼", album: "梦中的婚礼", durationMs: 168000 }],
  ["ncm:186016", "ncm", { title: "晴天", artist: "周杰伦", album: "叶惠美", durationMs: 269000 }],
  ["qq:003ah1aS0yU1WT", "qq", { title: "平凡之路", artist: "朴树", album: "猎", durationMs: 301000 }],
]
for (const [i, [trackUid, sourceKind, meta]] of mirrorTracks.entries()) {
  await api("/api/collections/playlist_tracks/records", {
    method: "POST",
    ...H,
    body: { user: user.id, playlist: mirror.id, trackUid, sourceKind, position: i, meta },
  })
}

// 4) 歌词偏好：逐曲绑定，isManual=true 表示用户手工绑的，同步不得覆盖
await api("/api/collections/lyric_match_prefs/records", {
  method: "POST",
  ...H,
  body: { user: user.id, trackUid: "ncm:186016", sourceKind: "ncm", bindingId: "lr-186016-manual", offsetMs: -1200, isManual: true },
})
await api("/api/collections/lyric_match_prefs/records", {
  method: "POST",
  ...H,
  body: { user: user.id, trackUid: "qq:003ah1aS0yU1WT", sourceKind: "qq", bindingId: "lr-003ah-auto", offsetMs: 0, isManual: false },
})

// 5) 账号级偏好（换源顺序 / 默认音质 / 歌词语言），每用户一行
await api("/api/collections/account_prefs/records", {
  method: "POST",
  ...H,
  body: {
    user: user.id,
    schemaVersion: 1,
    payload: {
      switchOrder: ["ncm", "qq", "kuwo", "bili"],
      defaultQuality: "exhigh",
      allowAutoSwitch: true,
      lyricLang: ["zh", "en"],
      allowTranslation: true,
    },
  },
})

// 6) 端侧密文信封（服务端只见这一串）
await api("/api/collections/user_secrets/records", {
  method: "POST",
  ...H,
  body: {
    user: user.id,
    sourceKind: "ncm",
    alg: "AES-256-GCM",
    kdf: "argon2id",
    salt: "c2VlZC1zYWx0LW5ldmVyLXVzZWQtcmVhbA==",
    nonce: "bG9jYWwtb25seQ==",
    ciphertext: Buffer.from("这是演示用的假密文，端侧才会放真的 AES-GCM 结果").toString("base64"),
    envelopeVersion: 1,
  },
})

// 7) 一条墓碑，直观看「软删除 + 部分唯一索引」：删过的歌可以重新收藏而不撞键
const tomb = await api("/api/collections/favorites/records", {
  method: "POST",
  ...H,
  body: { user: user.id, trackUid: "ncm:999999", sourceKind: "ncm", title: "已取消收藏（墓碑示例）", durationMs: 200000 },
})
await api(`/api/collections/favorites/records/${tomb.id}`, { method: "PATCH", ...H, body: { deletedAt: iso() } })

console.log(`demo 账号   : ${user.id}  ${DEMO_EMAIL} / ${DEMO_PASS}`)
console.log(`收藏        : ${favorites.length} 条 + 1 条墓碑（含 ncm/qq/bili/webdav 四种源）`)
console.log(`自建歌单    : ${pl.id}（含 ${plTracks.length} 首）`)
console.log(`镜像歌单    : ${mirror.id}（ncm 公开歌单 912345678，${mirrorTracks.length} 首，未登录源也能看）`)
console.log(`歌词偏好    : 2 条逐曲绑定（1 手动 + 1 自动）`)
console.log(`账号偏好    : 1 行  密文信封: 1 条`)
console.log(`后台         : ${PB_URL}/_/`)
