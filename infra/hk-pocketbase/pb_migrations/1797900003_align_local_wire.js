/// <reference path="../../pb_data/types.d.ts" />

// 哲听同步底座：把远端模型对齐到端侧真实线上契约（取代 1797900002 的表结构）。
//
// 为什么要有这一版（每条都是读端侧代码或实测出来的，不是风格偏好）：
//  1. 端侧跨音源唯一键是单字段 `track_uid = "{source}:{source_id}"`（src-tauri/src/db/track_uid.rs），
//     只按第一个冒号切分，webdav 的 id 本身可能含冒号。v1 拆成 (source, trackId) 两列是错的：
//     唯一性与端侧 UNIQUE(user_id, track_uid) 不同构，且含冒号的 id 重拼会有歧义。
//  2. 端侧 `lyric_match_prefs` 是**逐曲绑定**（track_uid/source_kind/binding_id/offset_ms/is_manual），
//     v1 误做成"按音源的全局策略"，语义完全不同。
//  3. 端侧时长是 `duration_ms`（db::FavoriteMeta，camelCase 线上契约），v1 写成了秒 `duration`。
//  4. 实测 PocketBase 0.40.6 里 `~` 是**包含**匹配（`source~'etea'` 命中 netease），`~startsWith(...)` 直接 400
//     —— 没有可用的前缀匹配，所以按音源过滤必须显式存 `sourceKind` 列，由传输层保证与 trackUid 前缀一致。
//  5. 新增 `account_prefs`（账号级、非逐曲偏好）与 playlists 的**镜像快照**字段，用来支持
//     "源账号未登录时仍能浏览原平台公开歌单/收藏"——只存元数据快照，不含播放地址与 Cookie。
//  6. LWW 时钟统一用服务端 `updated`；`originUpdated` 只是端侧展示用的原修改时间，不参与决胜。
//
// 本文件对"空库"和"已有数据的库"都要成立，所以分三阶段。踩过的两个坑写在阶段注释里。
migrate((app) => {
  const owner = "@request.auth.id != '' && user = @request.auth.id"
  const alive = "(`deletedAt` IS NULL OR `deletedAt` = '')"

  const trackUid = () => ({
    type: "text",
    name: "trackUid",
    min: 3,
    max: 300,
    pattern: "^[a-z][a-z0-9_-]{1,15}:.{1,260}$", // 源前缀 + 冒号 + 原样 id（id 里允许再出现冒号）
    required: true,
    presentable: true,
  })
  const sourceKind = (required) => ({
    type: "text",
    name: "sourceKind",
    min: 1,
    max: 16,
    pattern: "^[a-z][a-z0-9_-]{0,15}$",
    required: !!required,
    presentable: true,
  })
  const userRel = () => ({
    type: "relation",
    name: "user",
    collectionId: "_pb_users_auth_",
    cascadeDelete: true,
    minSelect: 1,
    maxSelect: 1,
    required: true,
  })

  // ---- 阶段 1：只加新列，不删旧列、不建唯一索引 ------------------------------------
  // 直接在带数据的表上"加 required 列 + 建唯一索引"会失败：旧行的新列全是空串，
  // 建索引时立刻撞 UNIQUE（实测报 "UNIQUE constraint failed: favorites.user, favorites.trackUid"）。
  // 也不在这里动 playlists.coverUrl——v1 它是 url 类型，字段 id 由「类型+名称」派生，
  // 同名换类型会被当成新增同名列，报 duplicate column name。
  const phase1 = {
    favorites: [trackUid(), sourceKind(true), { type: "number", name: "durationMs", onlyInteger: true, min: 0 }, { type: "text", name: "coverUrl", max: 1000 }, { type: "date", name: "originAdded" }, { type: "date", name: "originUpdated" }],
    playlists: [sourceKind(false), { type: "text", name: "sourcePlaylistId", max: 200 }, { type: "text", name: "ownerUid", max: 200 }, { type: "text", name: "ownerName", max: 200 }, { type: "select", name: "visibility", maxSelect: 1, values: ["public", "private", "unknown"] }, { type: "number", name: "trackCount", onlyInteger: true, min: 0 }, { type: "date", name: "mirroredAt" }, { type: "json", name: "sourceMeta" }, { type: "text", name: "note", max: 1000 }, { type: "date", name: "originUpdated" }],
    playlist_tracks: [trackUid(), sourceKind(true), { type: "json", name: "meta" }, { type: "date", name: "originAdded" }, { type: "date", name: "originUpdated" }],
    lyric_match_prefs: [trackUid(), { type: "text", name: "bindingId", max: 200 }, { type: "number", name: "offsetMs", min: -600000, max: 600000 }, { type: "bool", name: "isManual" }, { type: "date", name: "originUpdated" }, sourceKind(false)],
    user_secrets: [sourceKind(true)],
  }

  for (const [name, defs] of Object.entries(phase1)) {
    try {
      const collection = app.findCollectionByNameOrId(name)
      for (const def of defs) {
        try {
          collection.fields.add(new Field(def))
        } catch (e) {
          // 已存在
        }
      }
      app.save(collection)
    } catch (e) {
      // 集合不存在（没跑过 002）→ 阶段 3 会建全量
    }
  }

  // ---- 阶段 2：把 v1 的值搬到 v2 列上 -------------------------------------------
  // 音源前缀必须统一到端侧的 TrackSource::as_str()（ncm/qq/kuwo/bili/local/webdav），
  // 因为端侧 track_uid 就是按这个拼的；v1 的 seed 用的是 netease/bilibili 这类全名。
  const SRC = { netease: "ncm", ncm: "ncm", qq: "qq", kuwo: "kuwo", bilibili: "bili", bili: "bili", local: "local", webdav: "webdav" }
  const norm = (s) => SRC[String(s || "").toLowerCase()] || String(s || "").toLowerCase()

  for (const r of app.findRecordsByFilter("favorites", "", "-created", 0, 0)) {
    if (!r || r.get("trackUid")) continue
    const kind = norm(r.get("source"))
    r.set("trackUid", `${kind}:${r.get("trackId")}`)
    r.set("sourceKind", kind)
    const secs = Number(r.get("duration") || 0)
    if (secs > 0) r.set("durationMs", Math.round(secs * 1000))
    app.save(r)
  }

  for (const r of app.findRecordsByFilter("playlist_tracks", "", "-created", 0, 0)) {
    if (!r || r.get("trackUid")) continue
    const kind = norm(r.get("source"))
    r.set("trackUid", `${kind}:${r.get("trackId")}`)
    r.set("sourceKind", kind)
    r.set("meta", { title: r.get("title") || "", artist: r.get("artist") || "" })
    app.save(r)
  }

  for (const r of app.findRecordsByFilter("playlists", "", "-created", 0, 0)) {
    if (!r) continue
    if (!r.get("note") && r.get("description")) r.set("note", r.get("description"))
    // v1 的 kind 选项是 user/system，v2 是 user/mirror；旧值 system 归到 user
    if (String(r.get("kind")) === "system") r.set("kind", "user")
    app.save(r)
  }

  // v1 的 lyric_match_prefs 存的是"按音源的全局策略"，与 v2 的逐曲绑定没有对应关系，
  // 无法映射，只能丢弃（新模型里账号级偏好改由 account_prefs 承载）。
  for (const r of app.findRecordsByFilter("lyric_match_prefs", "", "-created", 0, 0)) {
    if (!r || r.get("trackUid")) continue
    try {
      app.delete(r)
    } catch (e) {
      // 已删除
    }
  }

  for (const r of app.findRecordsByFilter("user_secrets", "", "-created", 0, 0)) {
    if (!r || r.get("sourceKind")) continue
    r.set("sourceKind", norm(r.get("source")))
    app.save(r)
  }

  // ---- 阶段 3：落最终定义，并显式摘除 v1 残留字段 ---------------------------------
  // 实测坑：`app.importCollections(defs, false)` 对已存在的集合**只增不减字段**，
  // 不会删掉 defs 里没有的旧字段。所以 legacy 列表必须手动 removeByName。
  const legacy = {
    favorites: ["source", "trackId", "duration", "payload"],
    playlists: ["description", "sortOrder", "payload"],
    playlist_tracks: ["source", "trackId", "title", "artist", "payload"],
    lyric_match_prefs: ["source", "strategy", "flags"],
    user_secrets: ["source"],
  }

  for (const [name, fields] of Object.entries(legacy)) {
    try {
      const collection = app.findCollectionByNameOrId(name)
      for (const field of fields) {
        try {
          collection.fields.removeByName(field)
        } catch (e) {
          // 字段本就不存在
        }
      }
      app.save(collection)
    } catch (e) {
      // 集合尚未创建
    }
  }

  const snapshot = [
    {
      id: "pbc_zt_favorites",
      name: "favorites",
      type: "base",
      createRule: owner,
      listRule: owner,
      viewRule: owner,
      updateRule: owner,
      deleteRule: owner,
      fields: [
        userRel(),
        trackUid(),
        sourceKind(true),
        { type: "text", name: "title", max: 500, required: true, presentable: true },
        { type: "text", name: "artist", max: 500, presentable: true },
        { type: "text", name: "album", max: 500, presentable: true },
        { type: "number", name: "durationMs", onlyInteger: true, min: 0, presentable: true },
        { type: "text", name: "coverUrl", max: 1000, presentable: false },
        { type: "date", name: "originAdded", presentable: false },
        { type: "date", name: "originUpdated", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        `CREATE UNIQUE INDEX \`idx_zt_favorites_uid\` ON \`favorites\` (user, trackUid) WHERE ${alive}`,
        "CREATE INDEX `idx_zt_favorites_user_source` ON `favorites` (user, sourceKind)",
        "CREATE INDEX `idx_zt_favorites_user_updated` ON `favorites` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_playlists",
      name: "playlists",
      type: "base",
      createRule: owner,
      listRule: owner,
      viewRule: owner,
      updateRule: owner,
      deleteRule: owner,
      fields: [
        userRel(),
        { type: "text", name: "name", min: 1, max: 200, required: true, presentable: true },
        { type: "select", name: "kind", maxSelect: 1, values: ["user", "mirror"], required: true, presentable: true },
        { type: "text", name: "note", max: 1000, presentable: false },
        // 与 v1 保持 url 类型：原地升级改类型会撞 duplicate column，且歌单封面来自源站 http(s)
        { type: "url", name: "coverUrl", presentable: false },
        sourceKind(false),
        { type: "text", name: "sourcePlaylistId", max: 200, presentable: false },
        { type: "text", name: "ownerUid", max: 200, presentable: false },
        { type: "text", name: "ownerName", max: 200, presentable: false },
        { type: "select", name: "visibility", maxSelect: 1, values: ["public", "private", "unknown"], presentable: false },
        { type: "number", name: "trackCount", onlyInteger: true, min: 0, presentable: true },
        { type: "date", name: "mirroredAt", presentable: false },
        { type: "json", name: "sourceMeta", presentable: false },
        { type: "date", name: "originUpdated", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        `CREATE UNIQUE INDEX \`idx_zt_playlists_name\` ON \`playlists\` (user, name) WHERE ${alive} AND \`kind\` = 'user'`,
        `CREATE UNIQUE INDEX \`idx_zt_playlists_mirror\` ON \`playlists\` (user, sourceKind, sourcePlaylistId) WHERE ${alive} AND \`kind\` = 'mirror'`,
        "CREATE INDEX `idx_zt_playlists_user_updated` ON `playlists` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_playlist_tracks",
      name: "playlist_tracks",
      type: "base",
      createRule: owner,
      listRule: owner,
      viewRule: owner,
      updateRule: owner,
      deleteRule: owner,
      fields: [
        userRel(),
        { type: "relation", name: "playlist", collectionId: "pbc_zt_playlists", cascadeDelete: true, minSelect: 1, maxSelect: 1, required: true },
        trackUid(),
        sourceKind(true),
        { type: "number", name: "position", onlyInteger: true, min: 0, presentable: true },
        { type: "json", name: "meta", presentable: false },
        { type: "date", name: "originAdded", presentable: false },
        { type: "date", name: "originUpdated", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        `CREATE UNIQUE INDEX \`idx_zt_pltracks_unique\` ON \`playlist_tracks\` (playlist, trackUid) WHERE ${alive}`,
        "CREATE INDEX `idx_zt_pltracks_order` ON `playlist_tracks` (playlist, `position`)",
        "CREATE INDEX `idx_zt_pltracks_user_updated` ON `playlist_tracks` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_lyric_match_prefs",
      name: "lyric_match_prefs",
      type: "base",
      createRule: owner,
      listRule: owner,
      viewRule: owner,
      updateRule: owner,
      deleteRule: owner,
      fields: [
        userRel(),
        trackUid(),
        sourceKind(false),
        { type: "text", name: "bindingId", max: 200, presentable: true },
        { type: "number", name: "offsetMs", min: -600000, max: 600000, presentable: true },
        { type: "bool", name: "isManual", presentable: true },
        { type: "date", name: "originUpdated", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        `CREATE UNIQUE INDEX \`idx_zt_lyricprefs_uid\` ON \`lyric_match_prefs\` (user, trackUid) WHERE ${alive}`,
        "CREATE INDEX `idx_zt_lyricprefs_user_updated` ON `lyric_match_prefs` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_user_secrets",
      name: "user_secrets",
      type: "base",
      createRule: owner,
      listRule: owner,
      viewRule: owner,
      updateRule: owner,
      deleteRule: owner,
      fields: [
        userRel(),
        sourceKind(true),
        { type: "text", name: "alg", max: 64, pattern: "^AES-256-GCM$", presentable: false },
        { type: "text", name: "kdf", max: 64, pattern: "^(argon2id|pbkdf2-sha256)$", presentable: false },
        { type: "text", name: "salt", max: 128, presentable: false },
        { type: "text", name: "nonce", max: 64, presentable: false },
        // 端侧 AES-256-GCM 密文原样存取。刻意不用 PB 的 secret/hash 字段选项：
        // 那种字段落库即不可取回，而端侧必须把密文读回来自己解密。
        { type: "text", name: "ciphertext", max: 262144, required: true, presentable: false },
        { type: "number", name: "envelopeVersion", onlyInteger: true, min: 1, presentable: false },
        { type: "json", name: "meta", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        `CREATE UNIQUE INDEX \`idx_zt_secrets_source\` ON \`user_secrets\` (user, sourceKind) WHERE ${alive}`,
        "CREATE INDEX `idx_zt_secrets_user_updated` ON `user_secrets` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_account_prefs",
      name: "account_prefs",
      type: "base",
      createRule: owner,
      listRule: owner,
      viewRule: owner,
      updateRule: owner,
      deleteRule: owner,
      fields: [
        userRel(),
        // 账号级（非逐曲）偏好：换源优先级、默认音质、是否允许自动换源、歌词语言/翻译开关等
        { type: "json", name: "payload", presentable: true },
        { type: "number", name: "schemaVersion", onlyInteger: true, min: 1, presentable: true },
        { type: "date", name: "originUpdated", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: ["CREATE UNIQUE INDEX `idx_zt_accprefs_user` ON `account_prefs` (user)"],
    },
  ]

  return app.importCollections(snapshot, false)
}, (app) => {
  throw new Error(
    "1797900003 含字段改名与语义变更（v1 的按源策略记录会被丢弃），不提供自动回滚。" +
      "需要退回 v1：先从备份恢复 pb_data，再删除本文件并执行 migrate history-sync。",
  )
})
