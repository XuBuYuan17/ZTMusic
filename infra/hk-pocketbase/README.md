# HK PocketBase 低频同步底座

哲听桌面端的**低频元数据同步**底座：账号、跨音源收藏、歌单、歌词匹配偏好、端侧 AES-GCM 密文凭证。
**不做音频流中转**——音源抓取与播放全部留在端侧（`reqwest` + rustls 直连），这里只存元数据。

目标版本：**PocketBase v0.40.6**（已按官方 `checksums.txt` 校验 SHA-256；见 `deploy/versions.env`）。

## 目录

```
pb_migrations/   迁移：users 扩展字段 + 5 张业务集合（含 owner 规则与索引）
tests/smoke.mjs        24 项冒烟验证（可打本机，加 ZT_SMOKE_ALLOW_REMOTE=1 打远端）
tests/dual-device.mjs  双设备同步收敛演示，同时是协议的可执行定义
tests/seed-demo.mjs    本机演示数据（含镜像歌单与墓碑样例）
pb_hooks/main.pb.js    注册准入钩子：校验并占用邀请码（0.40.6 的 API 形状见 deploy/README）
deploy/          部署与守护：锁版本+SHA256、systemd 单元、装机/发布/备份/回滚/验收脚本、反代模板
                 主机事实、实测的 API 形状与执行顺序都在 deploy/README.md
```

## 数据模型

表结构以 **`1797900003_align_local_wire.js` 的结果为准**（v1 的 `(source, trackId)` 建模已废弃，
因为它与端侧 `track_uid` 单键不同构）。

| 集合 | 作用 | 唯一键（含墓碑过滤） |
| --- | --- | --- |
| `users`（内置 auth 集合扩展） | 同步开关与端信息 | — |
| `favorites` | 跨音源收藏，键是端侧 `trackUid` | `(user, trackUid)` |
| `playlists` | 歌单：`kind=user` 自建 / `kind=mirror` 原平台公开歌单快照 | `(user, name)` 与 `(user, sourceKind, sourcePlaylistId)` 分区 |
| `playlist_tracks` | 歌单曲目，`meta` 存标题/艺人/时长快照 | `(playlist, trackUid)` |
| `lyric_match_prefs` | **逐曲**歌词绑定（`bindingId/offsetMs/isManual`），与端侧同名同义 | `(user, trackUid)` |
| `account_prefs` | 账号级偏好（换源顺序、默认音质、歌词语言等），每人一行 | `(user)` |
| `user_secrets` | 音源凭证的**端侧密文信封** | `(user, sourceKind)` |

`sourceKind` 一律是端侧 `TrackSource::as_str()` 的取值（`ncm/qq/kuwo/bili/local/webdav`），
由传输层从 `trackUid` 前缀派生后落列——**必须落列**，原因见下面坑 5。

每张表带 `created` / `updated`（autodate）与软删除 `deletedAt`；所有规则都是
`@request.auth.id != '' && user = @request.auth.id`。

## 同步协议要点

- **增量游标用 `updated`**：`GET /api/collections/favorites/records?filter=(updated>'<上次游标>')&sort=updated`。
- **删除是软删除**：端侧把 `deletedAt` 置为时间戳当墓碑，其他设备靠它做删除合并；服务端仅超管清理过期墓碑。
- **冲突策略**：last-write-wins by `updated`；端侧 `sync_outbox` 里未上传的变更优先，落库后再拉远端。
- **触发频率**：启动、切回前台、变更防抖 15–30s、手动触发。低频，不做实时。
- **凭证**：`user_secrets.ciphertext` 存的是端侧 AES-256-GCM 密文，主密钥由用户口令派生，服务端不持有明文与密钥。
  刻意**不用** PocketBase 的 `secret`/hash 字段选项——那种字段落库即哈希不可取回，而端侧必须把密文读回来自己解密。

## 在 v0.40.6 上实测确认的六个坑（写规则/迁移前先看这里）

1. **filter 里的字符串字面量必须用单引号**。`@request.auth.id != ""` 会被解析成空标识符，
   实测匿名请求 `GET /api/collections/favorites/records` 返回 **200**，owner 隔离直接失效。正确写法：`!= ''`。
2. **date 字段空值落库是空串 `''`，不是 NULL**。所以部分唯一索引的谓词必须写
   `WHERE (\`deletedAt\` IS NULL OR \`deletedAt\` = '')`；只写 `IS NULL` 时索引整条落空，重复记录照插（实测返回 200）。
   另注：索引校验器从 0.40.3 起才允许 WHERE 里带括号表达式。
3. **没有专门的注册端点，但自助注册是开箱就开着的**。二进制里搜不到 `auth-up` / `register` 这类路由，
   注册走的是通用记录接口：`POST /api/collections/users/records`。实测 `users.createRule` 出厂默认就是 `""`，
   所以**匿名带 `email` + `password` + `passwordConfirm` 直接 200 建号**（早期版本这里记的是"建号只能由超管"，
   那是被漏传 `passwordConfirm` 的 400 误导了——缺它确实报 `Cannot be blank`，但不是权限问题）。
   配套实测：密码 <8 位 400、重复邮箱 400、新号 `verified:false` 且 `authRule=""` 时**照样能登录**。
   要真正拦住灌水见 `deploy/README.md` 的「自助注册」一节：把 `authRule` 改成 `verified = true` 后
   未验证账号登录返回 403（实测），而这件事依赖 SMTP。开关已由 `1797900004` 显式钉死，不再依赖默认值。
4. **登录字段名是 `identity`**（不是 `identify`）；**DELETE 成功返回 204**，不是 200。
5. **没有可用的前缀匹配**：`~startsWith(field,'x')` 与 `contains(field,'x')` 都返回 400，而 `field~'x'` 是
   **包含**匹配（实测 `source~'etea'` 命中了 `netease`）。所以"按音源过滤"不能靠 `trackUid` 前缀表达式，
   必须显式存 `sourceKind` 列并单独建索引。
6. **迁移的两个结构性坑**（`1797900003` 的分阶段写法就是为绕开它们）：
   - `app.importCollections(defs, false)` 对已存在的集合**只增不减字段**，不会删掉 defs 里没有的旧列。
     不显式 `fields.removeByName()` 的话，v1 的 `source`/`trackId`（required）会一直挂着，新模型根本写不进去。
   - 在**有数据的表**上"加 required 列 + 建唯一索引"会失败：旧行新列全是空串，建索引时撞
     `UNIQUE constraint failed`。必须先加列 → 回填 → 再建索引，所以 003 分三阶段。
   - 附带一条：字段 **id 由「类型+名称」派生**，同名改类型（`url`→`text`）会被当成新增同名列，
     报 `duplicate column name`。要么保持类型不变（playlists.coverUrl 就因此仍是 `url`），要么先摘掉旧字段。

## 同步协议不变式（`tests/dual-device.mjs` 18 项已实测）

参考实现在 `tests/dual-device.mjs`：两台设备登录同一账号，各自本地表 + `sync_outbox` + 游标。
将来 Rust 侧 `RemotePocketBaseTransport` 必须让这个脚本全绿——它是协议的可执行定义。

1. **游标用服务端 `updated`**，不用端侧时间。两台设备时钟不同也不会乱序；`originUpdated` 只用于展示。
2. **删除只写墓碑** `deletedAt`，永不硬删。对端拉到的墓碑要把本地记录标删，而不是"远端没有就删掉"
   —— 后者会让离线设备的数据被误清。
3. **墓碑复活而不是新插**：远端只剩墓碑、本地要重新收藏时，必须 `PATCH deletedAt=""`。
   部分唯一索引允许同一 `trackUid` 同时存在墓碑行与活行，一旦新插，pull 侧就无法判断哪条是当前状态
   （实测服务端始终只有 1 行）。与端侧 `ON CONFLICT DO UPDATE` 清回 `deleted_at=NULL` 的行为一致。
4. **手动绑定压过自动命中**：`lyric_match_prefs.isManual` 在 push 与 pull 两侧都要让位规则成立——
   本地自动命中遇到远端手动绑定时**不推送，反过来采纳远端**（对应端侧
   `remember_auto_pref … WHERE is_manual = 0`）。只在 pull 侧设防是不够的，实测会收敛不到一起。
5. **pull 不得覆盖 outbox 里未发送的键**：离线期间的本地变更优先，重连后由 push 补发（实测离线 3 条不丢、
   重连后全部发出，且再次同步为 0 变更 = 幂等）。
6. **filter 不能裸拼 URL**：`(a='x' && b='y')` 未编码时服务端只收到表达式的第一段并报 400，
   且错误信息不带任何线索。三个脚本现在统一走 `fpath()/listPath()` 做 `encodeURIComponent`。
7. **镜像歌单（`kind=mirror`）只存元数据**：`sourceKind/sourcePlaylistId/ownerUid/visibility/trackCount/
   mirroredAt/sourceMeta` + 曲目 `meta` 快照。实测对端在**没有任何源登录**的情况下能列出镜像歌单与曲目；
   记录里不含播放地址与 Cookie，音频仍由端侧直连源解析。

## 本地验证（无需 docker，不需要 C 编译器）

```bash
# 1) 取二进制（Linux 用 pocketbase_0.40.6_linux_amd64.zip）
curl -sLO https://github.com/pocketbase/pocketbase/releases/download/v0.40.6/pocketbase_0.40.6_windows_amd64.zip
sha256sum -c <(grep windows_amd64 checksums.txt)

# 2) 应用迁移 + 建一次性超管（口令只在本机，tmp/ 已 gitignore）
./pocketbase.exe migrate --dir=tmp/pb-verify/pb_data --migrationsDir=infra/hk-pocketbase/pb_migrations up
./pocketbase.exe superuser --dir=tmp/pb-verify/pb_data create admin@example.invalid '至少12位的一次性口令'

# 3) 起服务并跑冒烟
./pocketbase.exe serve --dir=tmp/pb-verify/pb_data --http=127.0.0.1:8092 \
  --migrationsDir=infra/hk-pocketbase/pb_migrations &
PB_URL=http://127.0.0.1:8092 PB_SUPERUSER_EMAIL=... PB_SUPERUSER_PASS=... \
  node infra/hk-pocketbase/tests/smoke.mjs        # 期望 24/24
  node infra/hk-pocketbase/tests/dual-device.mjs  # 期望 18/18（同一账号两台设备的收敛）
```

打远端实例需显式加 `ZT_SMOKE_ALLOW_REMOTE=1`；脚本只创建 `__zt_smoke_*` 前缀的临时账号与数据并在结尾删除，
不删集合、不动既有业务数据。

## 安全默认值

- 监听 `127.0.0.1`，公网只经 openresty 反代 + HTTPS 暴露，**不裸奔**；后台 `/_/` 默认 `return 404`。
- 自助注册走**邮箱 + 密码**，但必须由 `deploy/issue-invites.sh` 发放的**一次性邀请码**才能建号
  （`1797900004` 开启注册、`1797900005` + `pb_hooks/main.pb.js` 加邀请码闸门）。
  按用户决定**不做邮箱验证**，所以邀请码就是唯一准入；配套限流与真实 IP 见 `deploy/harden.sh`。
  并发双花由 `users(inviteCode)` 的部分唯一索引挡住（实测 8 路并发抢同一个码只有 1 个成功）。
- 客户端每次 create 必须**显式带 `user` 字段**：实测漏了是 `400 Failed to create record`，
  冒用别人的 `user` 同样 400 —— PocketBase 不会自动把 owner 填成当前身份。
- 快照落在 `pb_data` **之外**（`/var/backups/pocketbase/`），回滚才不会把回滚点一起换掉。
- 仓库内任何脚本/文档都不出现真实口令、Token、私钥；部署参数一律走环境变量。
