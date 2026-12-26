/// <reference path="../../../tmp/pb-local/pb_data/types.d.ts" />

// 邀请码准入：注册必须带一个**未被使用过**的码。
//
// 为什么不用 createRule 做：规则只能看见 @request.data 里的值，判断不了"这个码存在且没被用过"，
// 那是查库 + 占用的事，只能放钩子（pb_hooks/main.pb.js）。
//
// 为什么把唯一索引建在 **users.inviteCode** 而不是 invite_codes.usedBy：
// 每个码只有一行，"同一个码被两个人用"表现为两行 users 带着同一个 inviteCode。
// 钩子里"先查 usedBy 再写"在并发下会双花（两个请求都读到未使用），
// 而 users 上的部分唯一索引是数据库层的约束，第二个事务必然失败 —— 这才是真正的闸门。
// invite_codes.usedBy 只是可追溯的记账，不承担并发正确性。
//
// 索引一律写在集合定义的 indexes 里（与 003 同法）：0.40.6 的 JSVM 没有 app.db().exec，
// 实测报 `Object has no member 'exec'`，裸 SQL 这条路在这个版本上不通。
migrate((app) => {
  const alive = "`usedBy` IS NULL OR `usedBy` = ''"

  const invites = new Collection({
    id: "pbc_zt_invite_codes",
    name: "invite_codes",
    type: "base",
    // 全部规则留空：普通用户既看不到也列不出码，只有超管能管理
    fields: [
      {
        type: "text",
        name: "code",
        max: 64,
        pattern: "^[A-Za-z0-9-]{6,64}$",
        presentable: true,
      },
      {
        type: "relation",
        name: "usedBy",
        collectionId: "_pb_users_auth_",
        cascadeDelete: false,
        maxSelect: 1,
        presentable: false,
      },
      { type: "date", name: "usedAt", presentable: false },
      { type: "text", name: "note", max: 200, presentable: false },
    ],
    indexes: [
      "CREATE UNIQUE INDEX `idx_zt_invite_code` ON `invite_codes` (`code`)",
      // 一个码最多挂一个使用者（真正的并发闸门在 users 那边，这条是兜底）
      `CREATE UNIQUE INDEX \`idx_zt_invite_consumer\` ON \`invite_codes\` (\`usedBy\`) WHERE NOT (${alive})`,
    ],
  })
  app.save(invites)

  const users = app.findCollectionByNameOrId("users")
  users.fields.add(
    new Field({
      type: "text",
      name: "inviteCode",
      max: 64,
      presentable: false,
      system: false,
    }),
  )
  users.indexes.push(
    // 这条是真正的准入约束：一个码只能出现在一个账号上
    "CREATE UNIQUE INDEX `idx_zt_users_invite` ON `users` (`inviteCode`) WHERE `inviteCode` IS NOT NULL AND `inviteCode` != ''",
  )
  app.save(users)
}, (app) => {
  const users = app.findCollectionByNameOrId("users")
  users.indexes = users.indexes.filter((sql) => !String(sql).includes("idx_zt_users_invite"))
  try {
    users.fields.removeByName("inviteCode")
  } catch (e) {
    // 字段已不存在
  }
  app.save(users)

  try {
    app.delete(app.findCollectionByNameOrId("invite_codes"))
  } catch (e) {
    // 集合已不存在
  }
})
