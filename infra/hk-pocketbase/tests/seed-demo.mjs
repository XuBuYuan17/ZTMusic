#!/usr/bin/env node
// 给本机开发实例灌演示数据，便于在 PocketBase 后台（http://127.0.0.1:8090/_/）直接看到表结构与规则效果。
// 重复执行安全：同一 demo 账号存在时先删旧数据再灌。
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
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: token } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(20000),
  })
  const text = await res.text()
  let json = null
  try {
    json = JSON.parse(text)
  } catch {}
  if (res.status >= 400) {
    throw new Error(`${method} ${path} -> ${res.status}: ${text.slice(0, 200)}`)
  }
  return json
}

const su = (await api("/api/collections/_superusers/auth-with-password", {
  method: "POST",
  body: { identity: SU_EMAIL, password: SU_PASS },
})).token

// 先清掉上一轮的 demo 用户（级联带走所有子记录）
const existing = await api(`/api/collections/users/records?filter=(email='${DEMO_EMAIL}')`, { token: su })
for (const u of existing.items || []) {
  await api(`/api/collections/users/records/${u.id}`, { method: "DELETE", token: su })
}

const user = await api("/api/collections/users/records", {
  method: "POST",
  token: su,
  body: {
    email: DEMO_EMAIL,
    password: DEMO_PASS,
    passwordConfirm: DEMO_PASS,
    name: "本地演示账号",
    verified: true,
    syncEnabled: true,
    platform: "windows",
    clientVersion: "1.6.0-dev",
    lastSyncAt: new Date().toISOString().replace("T", " ").slice(0, 19),
  },
})

const H = { token: su }
const now = () => new Date().toISOString().replace("T", " ").slice(0, 19)

const favorites = [
  { source: "netease", trackId: "186016", title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 269 },
  { source: "netease", trackId: "347230", title: "稻香", artist: "周杰伦", album: "魔杰座", duration: 223 },
  { source: "qq", trackId: "003ah1aS0yU1WT", title: "平凡之路", artist: "朴树", album: "猎", duration: 301 },
  { source: "qq", trackId: "002pwrNy1rZLaK", title: "起风了", artist: "买辣椒也用券", album: "起风了", duration: 325 },
  { source: "bilibili", trackId: "BV1GK4y1Y7hS", title: "演唱会现场片段", artist: "UP主", duration: 180 },
]
for (const [i, f] of favorites.entries()) {
  await api("/api/collections/favorites/records", {
    method: "POST",
    ...H,
    body: {
      user: user.id,
      ...f,
      payload: { quality: i % 2 ? "exhigh" : "lossless", addedFrom: "local-seed" },
    },
  })
}

const pl1 = await api("/api/collections/playlists/records", {
  method: "POST",
  ...H,
  body: { user: user.id, name: "通勤", kind: "user", sortOrder: 1, description: "本地演示歌单 A" },
})
const pl2 = await api("/api/collections/playlists/records", {
  method: "POST",
  ...H,
  body: { user: user.id, name: "深夜", kind: "user", sortOrder: 2, coverUrl: "https://example.invalid/cover.jpg" },
})

const tracks = [
  [pl1.id, "netease", "186016", "晴天", "周杰伦"],
  [pl1.id, "qq", "003ah1aS0yU1WT", "平凡之路", "朴树"],
  [pl1.id, "netease", "347230", "稻香", "周杰伦"],
  [pl2.id, "qq", "002pwrNy1rZLaK", "起风了", "买辣椒也用券"],
  [pl2.id, "bilibili", "BV1GK4y1Y7hS", "演唱会现场片段", "UP主"],
]
for (const [playlist, source, trackId, title, artist] of tracks) {
  await api("/api/collections/playlist_tracks/records", {
    method: "POST",
    ...H,
    body: {
      user: user.id,
      playlist,
      source,
      trackId,
      title,
      artist,
      position: tracks.findIndex((t) => t[0] === playlist && t[2] === trackId),
    },
  })
}

await api("/api/collections/lyric_match_prefs/records", {
  method: "POST",
  ...H,
  body: {
    user: user.id,
    source: "",
    strategy: ["exact", "duration_close", "artist_title", "fuzzy"],
    flags: { preferExact: true, allowTranslation: true, allowKaraoke: true, maxDurationDiffSec: 15 },
  },
})
await api("/api/collections/lyric_match_prefs/records", {
  method: "POST",
  ...H,
  body: {
    user: user.id,
    source: "qq",
    strategy: ["exact", "artist_title"],
    flags: { preferExact: true, allowTranslation: false, allowKaraoke: false },
  },
})

await api("/api/collections/user_secrets/records", {
  method: "POST",
  ...H,
  body: {
    user: user.id,
    source: "netease",
    alg: "AES-256-GCM",
    kdf: "argon2id",
    salt: "c2VlZC1zYWx0LW5ldmVyLXVzZWQtcmVhbA==",
    nonce: "bG9jYWwtb25seQ==",
    ciphertext: Buffer.from("这是演示用的假密文，端侧才会放真的 AES-GCM 结果").toString("base64"),
    envelopeVersion: 1,
    meta: { note: "服务端只见这一串，拿不到明文与主密钥" },
  },
})

// 一条墓碑，用来直观看「软删除 + 部分唯一索引」的效果
const tomb = await api("/api/collections/favorites/records", {
  method: "POST",
  ...H,
  body: { user: user.id, source: "netease", trackId: "999999", title: "已取消收藏（墓碑示例）", duration: 200 },
})
await api(`/api/collections/favorites/records/${tomb.id}`, {
  method: "PATCH",
  ...H,
  body: { deletedAt: now() },
})

console.log(`demo user   : ${user.id}  ${DEMO_EMAIL} / ${DEMO_PASS}`)
console.log(`favorites   : ${favorites.length} + 1 墓碑`)
console.log(`playlists   : 2（${pl1.id}, ${pl2.id}）  playlist_tracks: ${tracks.length}`)
console.log(`lyric prefs : 2（全局 + qq 覆盖）`)
console.log(`user_secrets: 1`)
console.log(`后台地址     : ${PB_URL}/_/`)
