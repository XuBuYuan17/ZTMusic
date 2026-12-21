#!/usr/bin/env node
// 哲听 HK 同步底座冒烟验证。
// 用法：
//   PB_URL=http://127.0.0.1:8090 PB_SUPERUSER_EMAIL=... PB_SUPERUSER_PASS=... node infra/hk-pocketbase/tests/smoke.mjs
// 安全约束：
//   - 凭据只从环境变量读，脚本里不出现任何真实口令。
//   - 非 localhost 的目标必须显式 ZT_SMOKE_ALLOW_REMOTE=1，避免误把测试数据写进生产库。
//   - 只创建带 __zt_smoke_ 前缀的临时账号与数据，并在结尾删除这些记录（不删集合、不动已有业务数据）。

const PB_URL = (process.env.PB_URL || "http://127.0.0.1:8090").replace(/\/+$/, "")
const SU_EMAIL = process.env.PB_SUPERUSER_EMAIL
const SU_PASS = process.env.PB_SUPERUSER_PASS
const ALLOW_REMOTE = process.env.ZT_SMOKE_ALLOW_REMOTE === "1"

const host = new URL(PB_URL).hostname
const isLocal = host === "127.0.0.1" || host === "localhost" || host === "::1"
if (!isLocal && !ALLOW_REMOTE) {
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
  const headers = { "Content-Type": "application/json" }
  if (token) headers.Authorization = token
  const res = await fetch(`${PB_URL}${path}`, {
    method,
    headers,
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

function rand(n = 6) {
  return Math.random().toString(36).slice(2, 2 + n)
}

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
  const { status, json } = await api("/api/health", { expect: 200 })
  record("01 健康检查 /api/health", status === 200 && json?.message === "API is healthy.", json?.message)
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

await step("03 集合齐全（5 张业务表 + users 扩展字段）", async () => {
  const { json } = await api("/api/collections?perPage=200", { token: suToken, expect: 200 })
  const names = new Set((json.items || []).map((c) => c.name))
  const need = ["favorites", "playlists", "playlist_tracks", "lyric_match_prefs", "user_secrets"]
  const missing = need.filter((n) => !names.has(n))
  const users = (json.items || []).find((c) => c.name === "users")
  const uFields = new Set((users?.fields || []).map((f) => f.name))
  const needU = ["syncEnabled", "platform", "clientVersion", "lastSyncAt"]
  const missingU = needU.filter((n) => !uFields.has(n))
  record(
    "03 集合齐全（5 张业务表 + users 扩展字段）",
    missing.length === 0 && missingU.length === 0,
    `缺集合=[${missing}] 缺users字段=[${missingU}]`,
  )
})

await step("04 超管建两个测试账号（v0.40 无自助注册路由）", async () => {
  for (const [email, pass] of [
    [emailA, passA],
    [emailB, passB],
  ]) {
    // v0.40 的 auth 集合即使有超管 token 也强制 passwordConfirm
    const { json } = await api("/api/collections/users/records", {
      method: "POST",
      token: suToken,
      body: {
        email,
        password: pass,
        passwordConfirm: pass,
        name: `smoke-${suffix}`,
        verified: true,
        syncEnabled: true,
      },
      expect: 200,
    })
    cleanup.push({ kind: "user", id: json.id })
    if (email === emailA) userA = json.id
    else userB = json.id
  }
  record("04 超管建两个测试账号（v0.40 无自助注册路由）", !!userA && !!userB, `A=${userA} B=${userB}`)
})

await step("05 用户 A/B 各自登录取 token", async () => {
  // 注意字段名是 identity（v0.40），不是 identify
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

let favId = null
await step("06 A 新增收藏", async () => {
  const { json } = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: userA,
      source: "netease",
      trackId: `nc-${suffix}`,
      title: "冒烟曲目",
      artist: "冒烟歌手",
      duration: 213,
      payload: { quality: "exhigh" },
    },
    expect: 200,
  })
  favId = json.id
  record("06 A 新增收藏", !!favId, `id=${favId}`)
})

await step("07 owner 隔离：B 看不到 A 的收藏", async () => {
  const { json } = await api("/api/collections/favorites/records", { token: tokenB, expect: 200 })
  record("07 owner 隔离：B 看不到 A 的收藏", json.totalItems === 0, `B 可见条数=${json.totalItems}`)
})

await step("08 匿名读不到任何数据（list 走规则过滤，故断言条数与直取）", async () => {
  const list = await api("/api/collections/favorites/records", { expect: undefined })
  const anonTotal = list.status === 200 ? list.json?.totalItems : -1
  const direct = await api(`/api/collections/favorites/records/${favId}`, { expect: undefined })
  const denied = [400, 401, 403, 404].includes(direct.status)
  record(
    "08 匿名读不到任何数据（list 走规则过滤，故断言条数与直取）",
    list.status === 200 && anonTotal === 0 && denied,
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
  record(
    "09 跨 owner 改/删被拒",
    blocked.includes(upd.status) && blocked.includes(del.status),
    `PATCH=${upd.status} DELETE=${del.status}`,
  )
})

await step("10 同一 (user,source,trackId) 重复收藏被唯一索引拦下", async () => {
  const res = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: { user: cleanup[0].id, source: "netease", trackId: `nc-${suffix}`, title: "dup" },
    expect: undefined,
  })
  record("10 同一 (user,source,trackId) 重复收藏被唯一索引拦下", res.status === 400, `HTTP ${res.status}`)
})

await step("11 软删除墓碑后可重新收藏同一 key", async () => {
  await api(`/api/collections/favorites/records/${favId}`, {
    method: "PATCH",
    token: tokenA,
    body: { deletedAt: new Date().toISOString().replace("T", " ").slice(0, 19) },
    expect: 200,
  })
  const again = await api("/api/collections/favorites/records", {
    method: "POST",
    token: tokenA,
    body: { user: cleanup[0].id, source: "netease", trackId: `nc-${suffix}`, title: "re-add" },
    expect: undefined,
  })
  if (again.status === 200) cleanup.push({ kind: "favorites", id: again.json.id })
  record("11 软删除墓碑后可重新收藏同一 key", again.status === 200, `HTTP ${again.status}`)
})

let cursor = null
await step("12 增量拉取（updated 游标 + filter）", async () => {
  cursor = (await api("/api/collections/favorites/records?perPage=1&sort=-updated", { token: tokenA, expect: 200 }))
    .json.items[0].updated
  const t0 = "2000-01-01 00:00:00.000Z"
  const all = await api(
    `/api/collections/favorites/records?filter=(updated>'${t0}')`,
    { token: tokenA, expect: 200 },
  )
  const future = await api(
    `/api/collections/favorites/records?filter=(updated>'${cursor}')`,
    { token: tokenA, expect: 200 },
  )
  record(
    "12 增量拉取（updated 游标 + filter）",
    all.json.totalItems > 0 && future.json.totalItems === 0,
    `全量=${all.json.totalItems} 游标后=${future.json.totalItems}`,
  )
})

await step("13 歌单 -> 曲目 级联删除", async () => {
  const pl = await api("/api/collections/playlists/records", {
    method: "POST",
    token: tokenA,
    body: { user: cleanup[0].id, name: `smoke-pl-${suffix}`, kind: "user", sortOrder: 1 },
    expect: 200,
  })
  cleanup.push({ kind: "playlists", id: pl.json.id })
  const tr = await api("/api/collections/playlist_tracks/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: cleanup[0].id,
      playlist: pl.json.id,
      source: "netease",
      trackId: `nc-pl-${suffix}`,
      title: "pl item",
      position: 0,
    },
    expect: 200,
  })
  cleanup.push({ kind: "playlist_tracks", id: tr.json.id })
  await api(`/api/collections/playlists/records/${pl.json.id}`, { method: "DELETE", token: tokenA, expect: [200, 204, 404] })
  const left = await api(
    `/api/collections/playlist_tracks/records?filter=(playlist='${pl.json.id}')`,
    { token: tokenA, expect: 200 },
  )
  record("13 歌单 -> 曲目 级联删除", left.json.totalItems === 0, `残留=${left.json.totalItems}`)
})

await step("14 user_secrets 密文回读一致（证明未被服务端哈希）", async () => {
  const envelope = Buffer.from(`aes256gcm:fake-ciphertext:${suffix}`).toString("base64")
  const sec = await api("/api/collections/user_secrets/records", {
    method: "POST",
    token: tokenA,
    body: {
      user: cleanup[0].id,
      source: "netease",
      alg: "AES-256-GCM",
      kdf: "argon2id",
      salt: "c21va2Ut",
      nonce: "bm9uY2UxMg==",
      ciphertext: envelope,
      envelopeVersion: 1,
      meta: { note: "端侧密文，服务端不持有明文与主密钥" },
    },
    expect: 200,
  })
  cleanup.push({ kind: "user_secrets", id: sec.json.id })
  const back = await api(`/api/collections/user_secrets/records/${sec.json.id}`, { token: tokenA, expect: 200 })
  const other = await api("/api/collections/user_secrets/records", { token: tokenB, expect: 200 })
  record(
    "14 user_secrets 密文回读一致（证明未被服务端哈希）",
    back.json.ciphertext === envelope && other.json.totalItems === 0,
    `回读=${back.json.ciphertext === envelope} B可见=${other.json.totalItems}`,
  )
})

await step("15 非法输入被字段规则拒绝", async () => {
  const bad = [
    { user: cleanup[0].id, source: "NETEASE!", trackId: "x", title: "t" },
    { user: cleanup[0].id, source: "netease", trackId: "x", title: "t", duration: -5 },
    { user: userA, source: "netease", trackId: "x", title: "T".repeat(600) },
  ]
  const codes = []
  for (const body of bad) {
    const r = await api("/api/collections/favorites/records", { method: "POST", token: tokenA, body, expect: undefined })
    codes.push(r.status)
  }
  record("15 非法输入被字段规则拒绝", codes.every((c) => c === 400), `codes=[${codes}]`)
})

await step("16 auth-refresh 续期可用（断线重连侧前提）", async () => {
  const { json } = await api("/api/collections/users/auth-refresh", {
    method: "POST",
    token: tokenA,
    body: {},
    expect: 200,
  })
  if (json.token) tokenA = json.token
  record("16 auth-refresh 续期可用（断线重连侧前提）", !!json.token)
})

await step("99 清理本次测试数据", async () => {
  const errs = []
  for (const item of cleanup.reverse()) {
    try {
      const coll = item.kind === "user" ? "users" : item.kind
      const token = item.kind === "user" ? suToken : tokenA
      await api(`/api/collections/${coll}/records/${item.id}`, { method: "DELETE", token, expect: [200, 204, 404] })
    } catch (e) {
      errs.push(`${item.kind}/${item.id}: ${e.message}`)
    }
  }
  record("99 清理本次测试数据", errs.length === 0, errs.join(" | ").slice(0, 300))
})

console.log(`\n目标: ${PB_URL}`)
console.log(`结果: ${results.length - failed}/${results.length} 通过`)
process.exit(failed === 0 ? 0 : 1)
