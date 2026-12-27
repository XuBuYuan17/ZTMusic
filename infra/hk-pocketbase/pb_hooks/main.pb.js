/// <reference path="../../../tmp/pb-local/pb_data/types.d.ts" />

// 注册准入：只接受**未被使用过**的邀请码。
//
// 0.40.6 实测（见 deploy/README「邀请码」一节）：
//   - DAO 事件的 e.record 可用（record.get/getString 都能读到已定义字段的提交值）；
//   - e.data / e.collection / e.authRecord / e.rejectBadRequest 这些在这个版本上都是 undefined，
//     别照旧文档抄；中止方式是 throw new ApiError(status, message)。
//   - 未定义在集合上的字段会在进钩子前就被丢掉，所以 inviteCode 必须是真字段（迁移 005 建的）。
onRecordCreate((e) => {
  const code = (e.record.getString("inviteCode") || "").trim()

  if (!code) {
    throw new ApiError(400, "缺少邀请码")
  }

  let invite = null
  try {
    invite = $app.findFirstRecordByData("invite_codes", "code", code)
  } catch (err) {
    throw new ApiError(400, "邀请码无效")
  }

  if ((invite.getString("usedBy") || "") !== "") {
    throw new ApiError(400, "邀请码已被使用")
  }

  // 校验必须发生在插入之前，否则会被拒的请求也先留下占用记录
  e.next()

  // 占用记账放在 next() 之后：usedBy 是关系字段，被引用的 users 行此刻才真正存在
  // （在 next() 之前写会报 validation_missing_rel_records，实测过）。
  // 并发正确性不靠这段——它靠 users(inviteCode) 的部分唯一索引；这里失败也不能让注册整体变 500。
  try {
    invite.set("usedBy", e.record.id)
    invite.set("usedAt", new Date().toISOString())
    $app.save(invite)
  } catch (err) {
    console.error("invite 占用记账失败（用户已注册成功）: " + err)
  }
}, "users")
