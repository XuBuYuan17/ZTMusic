/// <reference path="../../pb_data/types.d.ts" />

// 把「自助注册（邮箱 + 密码）」显式固定下来，不依赖 PocketBase 的出厂默认。
//
// 实测（v0.40.6，2026-12-22）：users 集合开箱就是 createRule="" / authRule=""，
// 也就是说**开放注册是默认状态**，匿名 POST /api/collections/users/records 直接 200。
// 依赖默认值有两个坏处：一是小版本升级随时可能改掉默认，二是读代码的人无法从仓库里
// 看出这台服务器到底能不能被陌生人建号。所以在这里写死，并让 diff 可审。
//
// 注册能开的前提是限流与真实 IP：那两条属于 app settings，不在集合迁移里，
// 见 deploy/harden.sh（字段名和阈值都在本机实测过）。
migrate((app) => {
  const users = app.findCollectionByNameOrId("users")

  users.createRule = "" // 允许匿名建号（必须带 passwordConfirm，缺了是 400 validation_required）
  users.authRule = "" // 允许 email + password 登录；实测 verified=false 也能拿到 token

  // 账号信息本身仍然是最小可见：只能读改删自己那一条
  users.listRule = "id = @request.auth.id"
  users.viewRule = "id = @request.auth.id"
  users.updateRule = "id = @request.auth.id"
  users.deleteRule = "id = @request.auth.id"

  return app.save(users)
}, (app) => {
  // down 的语义是「关掉自助注册，只留超管建号」，不是还原到某个历史值——
  // 因为 up 写的是显式常量，没有可回退的前值。规则字段不涉及数据，回滚无损耗。
  const users = app.findCollectionByNameOrId("users")

  users.createRule = null
  users.authRule = null

  return app.save(users)
})
