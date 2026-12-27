/// <reference path="../../pb_data/types.d.ts" />

// 哲听同步底座：给内置 users 鉴权集合追加同步元数据字段。
// 用 fetch + push 而不是 importCollections，避免把 users 的系统字段整份抄进仓库（跨版本易漂移）。
migrate((app) => {
  const users = app.findCollectionByNameOrId("users")

  users.fields.add(
    new Field({
      type: "bool",
      name: "syncEnabled",
      presentable: false,
      system: false,
    }),
  )

  users.fields.add(
    new Field({
      type: "select",
      name: "platform",
      maxSelect: 1,
      values: ["windows", "android", "linux", "macos", "other"],
      presentable: false,
      system: false,
    }),
  )

  users.fields.add(
    new Field({
      type: "text",
      name: "clientVersion",
      max: 32,
      pattern: "^[A-Za-z0-9._+-]*$",
      presentable: false,
      system: false,
    }),
  )

  users.fields.add(
    new Field({
      type: "date",
      name: "lastSyncAt",
      presentable: false,
      system: false,
    }),
  )

  return app.save(users)
}, (app) => {
  const users = app.findCollectionByNameOrId("users")

  for (const name of ["syncEnabled", "platform", "clientVersion", "lastSyncAt"]) {
    try {
      users.fields.removeByName(name)
    } catch (e) {
      // 字段已不存在，视为已回滚
    }
  }

  return app.save(users)
})
