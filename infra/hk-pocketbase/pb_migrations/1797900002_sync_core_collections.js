/// <reference path="../../pb_data/types.d.ts" />

// 哲听同步底座：5 张低频同步表。
// 约定（与端侧 sync_outbox 对齐）：
// - 每张表都有 created / updated 自动字段，端侧用 updated 做增量游标。
// - 软删除用 deletedAt（空 = 未删除），硬删除只在超管清理 tombstone 时发生；
//   实测：PocketBase 0.40.6 的 date 字段空值落库是空串 '' 而不是 NULL，所以部分唯一索引的谓词必须
//   同时写 (`deletedAt` IS NULL OR `deletedAt` = '')；只写 IS NULL 会让索引整条落空、重复记录全部放行。
//   0.40.3 起集合索引校验器才允许 WHERE 里带括号表达式。
// - 所有业务规则都是 owner 隔离：@request.auth.id != '' && user = @request.auth.id
//   （注意：PB filter 里双引号是标识符不是字符串字面量，实测会让匿名请求过掉规则）
// - 音频流/音源抓取一律不经 HK，这里只存元数据与端侧密文。
migrate((app) => {
  const snapshot = [
    {
      id: "pbc_zt_favorites",
      name: "favorites",
      type: "base",
      system: false,
      createRule: "@request.auth.id != '' && user = @request.auth.id",
      listRule: "@request.auth.id != '' && user = @request.auth.id",
      viewRule: "@request.auth.id != '' && user = @request.auth.id",
      updateRule: "@request.auth.id != '' && user = @request.auth.id",
      deleteRule: "@request.auth.id != '' && user = @request.auth.id",
      fields: [
        {
          type: "relation",
          name: "user",
          collectionId: "_pb_users_auth_",
          cascadeDelete: true,
          minSelect: 1,
          maxSelect: 1,
          required: true,
          presentable: false,
        },
        {
          type: "text",
          name: "source",
          min: 1,
          max: 32,
          pattern: "^[a-z0-9_-]{1,32}$",
          required: true,
          presentable: true,
        },
        {
          type: "text",
          name: "trackId",
          min: 1,
          max: 200,
          required: true,
          presentable: true,
        },
        { type: "text", name: "title", max: 500, required: true, presentable: true },
        { type: "text", name: "artist", max: 500, presentable: true },
        { type: "text", name: "album", max: 500, presentable: true },
        { type: "number", name: "duration", onlyInteger: true, min: 0, presentable: true },
        { type: "json", name: "payload", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        "CREATE UNIQUE INDEX `idx_zt_favorites_unique` ON `favorites` (user, source, trackId) WHERE (`deletedAt` IS NULL OR `deletedAt` = '')",
        "CREATE INDEX `idx_zt_favorites_user_updated` ON `favorites` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_playlists",
      name: "playlists",
      type: "base",
      system: false,
      createRule: "@request.auth.id != '' && user = @request.auth.id",
      listRule: "@request.auth.id != '' && user = @request.auth.id",
      viewRule: "@request.auth.id != '' && user = @request.auth.id",
      updateRule: "@request.auth.id != '' && user = @request.auth.id",
      deleteRule: "@request.auth.id != '' && user = @request.auth.id",
      fields: [
        {
          type: "relation",
          name: "user",
          collectionId: "_pb_users_auth_",
          cascadeDelete: true,
          minSelect: 1,
          maxSelect: 1,
          required: true,
          presentable: false,
        },
        { type: "text", name: "name", min: 1, max: 200, required: true, presentable: true },
        {
          type: "select",
          name: "kind",
          maxSelect: 1,
          values: ["user", "system"],
          required: true,
          presentable: true,
        },
        { type: "text", name: "description", max: 1000, presentable: false },
        { type: "url", name: "coverUrl", presentable: false },
        { type: "number", name: "sortOrder", onlyInteger: true, presentable: true },
        { type: "json", name: "payload", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        "CREATE UNIQUE INDEX `idx_zt_playlists_unique` ON `playlists` (user, name) WHERE (`deletedAt` IS NULL OR `deletedAt` = '')",
        "CREATE INDEX `idx_zt_playlists_user_updated` ON `playlists` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_playlist_tracks",
      name: "playlist_tracks",
      type: "base",
      system: false,
      createRule: "@request.auth.id != '' && user = @request.auth.id",
      listRule: "@request.auth.id != '' && user = @request.auth.id",
      viewRule: "@request.auth.id != '' && user = @request.auth.id",
      updateRule: "@request.auth.id != '' && user = @request.auth.id",
      deleteRule: "@request.auth.id != '' && user = @request.auth.id",
      fields: [
        {
          type: "relation",
          name: "user",
          collectionId: "_pb_users_auth_",
          cascadeDelete: true,
          minSelect: 1,
          maxSelect: 1,
          required: true,
          presentable: false,
        },
        {
          type: "relation",
          name: "playlist",
          collectionId: "pbc_zt_playlists",
          cascadeDelete: true,
          minSelect: 1,
          maxSelect: 1,
          required: true,
          presentable: false,
        },
        {
          type: "text",
          name: "source",
          min: 1,
          max: 32,
          pattern: "^[a-z0-9_-]{1,32}$",
          required: true,
          presentable: true,
        },
        { type: "text", name: "trackId", min: 1, max: 200, required: true, presentable: true },
        { type: "text", name: "title", max: 500, required: true, presentable: true },
        { type: "text", name: "artist", max: 500, presentable: true },
        { type: "number", name: "position", onlyInteger: true, min: 0, presentable: true },
        { type: "json", name: "payload", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        "CREATE UNIQUE INDEX `idx_zt_pltracks_unique` ON `playlist_tracks` (playlist, source, trackId) WHERE (`deletedAt` IS NULL OR `deletedAt` = '')",
        "CREATE INDEX `idx_zt_pltracks_playlist_position` ON `playlist_tracks` (playlist, `position`)",
        "CREATE INDEX `idx_zt_pltracks_user_updated` ON `playlist_tracks` (user, `updated`)",
      ],
    },
    {
      id: "pbc_zt_lyric_match_prefs",
      name: "lyric_match_prefs",
      type: "base",
      system: false,
      createRule: "@request.auth.id != '' && user = @request.auth.id",
      listRule: "@request.auth.id != '' && user = @request.auth.id",
      viewRule: "@request.auth.id != '' && user = @request.auth.id",
      updateRule: "@request.auth.id != '' && user = @request.auth.id",
      deleteRule: "@request.auth.id != '' && user = @request.auth.id",
      fields: [
        {
          type: "relation",
          name: "user",
          collectionId: "_pb_users_auth_",
          cascadeDelete: true,
          minSelect: 1,
          maxSelect: 1,
          required: true,
          presentable: false,
        },
        {
          // 空串 = 全局默认；否则是该音源(^[a-z0-9_-]{1,32}$)的覆盖配置
          type: "text",
          name: "source",
          max: 32,
          pattern: "^([a-z0-9_-]{1,32})?$",
          presentable: true,
        },
        { type: "json", name: "strategy", presentable: true },
        { type: "json", name: "flags", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        "CREATE UNIQUE INDEX `idx_zt_lyricprefs_user_source` ON `lyric_match_prefs` (user, source) WHERE (`deletedAt` IS NULL OR `deletedAt` = '')",
      ],
    },
    {
      id: "pbc_zt_user_secrets",
      name: "user_secrets",
      type: "base",
      system: false,
      createRule: "@request.auth.id != '' && user = @request.auth.id",
      listRule: "@request.auth.id != '' && user = @request.auth.id",
      viewRule: "@request.auth.id != '' && user = @request.auth.id",
      updateRule: "@request.auth.id != '' && user = @request.auth.id",
      deleteRule: "@request.auth.id != '' && user = @request.auth.id",
      fields: [
        {
          type: "relation",
          name: "user",
          collectionId: "_pb_users_auth_",
          cascadeDelete: true,
          minSelect: 1,
          maxSelect: 1,
          required: true,
          presentable: false,
        },
        {
          type: "text",
          name: "source",
          min: 1,
          max: 32,
          pattern: "^[a-z0-9_-]{1,32}$",
          required: true,
          presentable: true,
        },
        {
          type: "text",
          name: "alg",
          max: 64,
          pattern: "^AES-256-GCM$",
          presentable: false,
        },
        {
          // 端侧 KDF 参数；主密钥由用户口令派生，服务端只见密文
          type: "text",
          name: "kdf",
          max: 64,
          pattern: "^(argon2id|pbkdf2-sha256)$",
          presentable: false,
        },
        { type: "text", name: "salt", max: 128, presentable: false },
        { type: "text", name: "nonce", max: 64, presentable: false },
        {
          // 说明：这里刻意不用 PocketBase 的 secret/hash 字段选项——
          // 那种字段落库即哈希、不可取回，而端侧必须能把密文读回来自己解密。
          // 保密性由 (1) 端侧 AES-256-GCM 加密 (2) owner 隔离规则 (3) 全站 HTTPS 提供。
          type: "text",
          name: "ciphertext",
          max: 262144,
          required: true,
          presentable: false,
        },
        { type: "number", name: "envelopeVersion", onlyInteger: true, min: 1, presentable: false },
        { type: "json", name: "meta", presentable: false },
        { type: "date", name: "deletedAt", presentable: false },
        { type: "autodate", name: "created", onCreate: true, onUpdate: false },
        { type: "autodate", name: "updated", onCreate: true, onUpdate: true },
      ],
      indexes: [
        "CREATE UNIQUE INDEX `idx_zt_secrets_user_source` ON `user_secrets` (user, source) WHERE (`deletedAt` IS NULL OR `deletedAt` = '')",
        "CREATE INDEX `idx_zt_secrets_user_updated` ON `user_secrets` (user, `updated`)",
      ],
    },
  ]

  return app.importCollections(snapshot, false)
}, (app) => {
  for (const name of ["user_secrets", "lyric_match_prefs", "playlist_tracks", "playlists", "favorites"]) {
    try {
      app.delete(app.findCollectionByNameOrId(name))
    } catch (e) {
      // 集合已不存在，视为已回滚
    }
  }
})
